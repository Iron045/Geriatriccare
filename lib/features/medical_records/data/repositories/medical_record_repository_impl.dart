import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

import '../../../../core/config/server_endpoint.dart';
import '../../../../core/error/app_exception.dart';
import '../../domain/entities/medical_visit.dart';
import '../../domain/medical_record_validation.dart';
import '../../domain/medical_visit_group.dart';
import '../../domain/repositories/medical_record_repository.dart';

final class MedicalRecordRepositoryImpl implements MedicalRecordRepository {
  MedicalRecordRepositoryImpl(this._firestore, this._auth, this._httpClient);

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;
  final http.Client _httpClient;

  CollectionReference<Map<String, dynamic>> get _visits =>
      _firestore.collection('medical_visits');

  @override
  Stream<List<MedicalVisit>> watchVisits(String elderId) => _visits
      .where('elderUserId', isEqualTo: elderId)
      .snapshots()
      .asyncMap((snapshot) async {
        final items = <MedicalVisit>[];
        for (final document in snapshot.docs) {
          final data = document.data();
          final documentSnapshot = await document.reference
              .collection('documents')
              .get();
          final documents = documentSnapshot.docs.map((item) {
            final value = item.data();
            return MedicalDocument(
              id: item.id,
              fileName: value['fileName'] as String? ?? '',
              storagePath: value['storagePath'] as String? ?? '',
              contentType:
                  value['contentType'] as String? ?? 'application/octet-stream',
              uploadedById: value['uploadedById'] as String? ?? '',
              createdAt:
                  (value['createdAt'] as Timestamp?)?.toDate() ??
                  DateTime.now(),
            );
          }).toList();
          items.add(
            MedicalVisit(
              id: document.id,
              elderUserId: data['elderUserId'] as String? ?? '',
              visitDate:
                  (data['visitDate'] as Timestamp?)?.toDate() ?? DateTime.now(),
              hospitalName: data['hospitalName'] as String? ?? '',
              department: data['department'] as String? ?? '',
              doctorName: data['doctorName'] as String? ?? '',
              diagnosis: data['diagnosis'] as String? ?? '',
              conclusion: data['conclusion'] as String? ?? '',
              notes: data['notes'] as String? ?? '',
              followUpDate: (data['followUpDate'] as Timestamp?)?.toDate(),
              createdById: data['createdById'] as String? ?? '',
              visitNumber: data['visitNumber'] as int?,
              documents: documents,
            ),
          );
        }
        items.sort((a, b) => b.visitDate.compareTo(a.visitDate));
        return List.unmodifiable(items);
      });

  @override
  Future<String> createVisit(MedicalVisit visit) async {
    validateMedicalVisit(visit, DateTime.now());
    final diagnosisKey = medicalDiagnosisKey(visit.diagnosis);
    final diseaseId = sha256.convert(utf8.encode(diagnosisKey)).toString();
    final counter = _firestore
        .collection('users')
        .doc(visit.elderUserId)
        .collection('medical_visit_counters')
        .doc(diseaseId);
    var initialCount = 0;
    if (!(await counter.get(const GetOptions(source: Source.server))).exists) {
      final existing = await _visits
          .where('elderUserId', isEqualTo: visit.elderUserId)
          .get(const GetOptions(source: Source.server));
      var highest = 0;
      for (final document in existing.docs) {
        final data = document.data();
        final diagnosis = data['diagnosis'] as String? ?? '';
        if (medicalDiagnosisKey(diagnosis) != diagnosisKey) continue;
        initialCount++;
        final number = data['visitNumber'];
        if (number is int && number > highest) highest = number;
      }
      if (highest > initialCount) initialCount = highest;
    }
    final reference = _visits.doc();
    final fields = {
      'elderUserId': visit.elderUserId,
      'visitDate': Timestamp.fromDate(
        DateTime(
          visit.visitDate.year,
          visit.visitDate.month,
          visit.visitDate.day,
        ),
      ),
      'hospitalName': visit.hospitalName,
      'department': visit.department,
      'doctorName': visit.doctorName,
      'diagnosis': visit.diagnosis,
      'conclusion': visit.conclusion,
      'notes': visit.notes,
      'followUpDate': visit.followUpDate == null
          ? null
          : Timestamp.fromDate(visit.followUpDate!),
      'createdById': visit.createdById,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
      'diseaseId': diseaseId,
    };
    await _firestore.runTransaction((transaction) async {
      final current = await transaction.get(counter);
      final number =
          (current.data()?['lastNumber'] as int? ?? initialCount) + 1;
      transaction.set(counter, {
        'lastNumber': number,
        'lastVisitId': reference.id,
      });
      transaction.set(reference, {...fields, 'visitNumber': number});
    });
    return reference.id;
  }

  @override
  Future<void> attachDocument({
    required String elderId,
    required String visitId,
    required String fileName,
    required String contentType,
    required Uint8List bytes,
    required String uploadedById,
  }) async {
    validateMedicalDocument(fileName, contentType, bytes.length);
    final user = _auth.currentUser;
    if (user == null) throw StateError('Bạn cần đăng nhập để tải tài liệu.');
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) {
      throw StateError('Không thể xác thực với máy chủ tải tài liệu.');
    }
    final response = await _sendDocumentRequest(
      _httpClient.post(
        serverEndpoint('/medical-documents'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'elderId': elderId,
          'visitId': visitId,
          'fileName': fileName,
          'contentType': contentType,
          'data': base64Encode(bytes),
        }),
      ),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      var message = 'Không thể tải tệp lên máy chủ.';
      try {
        final body =
            jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
        message = body['message'] as String? ?? message;
      } catch (_) {
        // Keep the friendly fallback message when the response is not JSON.
      }
      throw StateError(message);
    }
  }

  @override
  Future<Uint8List> readDocument({
    required String visitId,
    required String documentId,
  }) async {
    final user = _auth.currentUser;
    if (user == null) throw StateError('Bạn cần đăng nhập để xem tài liệu.');
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) {
      throw StateError('Không thể xác thực với máy chủ tài liệu.');
    }
    final response = await _sendDocumentRequest(
      _httpClient.get(
        serverEndpoint('/medical-documents/$visitId/$documentId'),
        headers: {'Authorization': 'Bearer $token'},
      ),
    );
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response.bodyBytes;
    }
    var message = 'Không thể tải tài liệu từ máy chủ.';
    try {
      final body =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      message = body['message'] as String? ?? message;
    } catch (_) {
      final responseText = utf8
          .decode(response.bodyBytes, allowMalformed: true)
          .trim();
      if (responseText.isNotEmpty && responseText.length <= 300) {
        message = responseText;
      }
    }
    throw StateError('HTTP ${response.statusCode}: $message');
  }

  @override
  Future<Uri> createDocumentOpenUrl({
    required String visitId,
    required String documentId,
  }) async {
    final user = _auth.currentUser;
    if (user == null) throw StateError('Bạn cần đăng nhập để xem tài liệu.');
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) {
      throw StateError('Không thể xác thực với máy chủ tài liệu.');
    }
    final response = await _sendDocumentRequest(
      _httpClient.post(
        serverEndpoint('/medical-documents/$visitId/$documentId/open'),
        headers: {'Authorization': 'Bearer $token'},
      ),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError(
        'HTTP ${response.statusCode}: Không thể tạo liên kết PDF.',
      );
    }
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    final path = body['path'] as String?;
    if (path == null || path.isEmpty) {
      throw StateError('Máy chủ không trả về liên kết PDF.');
    }
    return serverEndpoint(path);
  }

  Future<http.Response> _sendDocumentRequest(
    Future<http.Response> request,
  ) async {
    try {
      return await request;
    } on http.ClientException catch (error) {
      throw NetworkException(
        'Không thể kết nối máy chủ hồ sơ khám. Hãy kiểm tra kết nối và thử lại.',
        error,
      );
    }
  }
}
