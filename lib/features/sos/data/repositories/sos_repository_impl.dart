import 'package:cloud_firestore/cloud_firestore.dart';

import '../../domain/entities/sos_alert.dart';
import '../../domain/repositories/sos_repository.dart';
import '../models/sos_alert_model.dart';

final class SosRepositoryImpl implements SosRepository {
  SosRepositoryImpl(this._firestore);

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> get _alerts =>
      _firestore.collection('sos_alerts');

  @override
  Future<String> sendAlert(SosAlert alert) async {
    final existingSnapshot = await _alerts
        .where('elderUserId', isEqualTo: alert.elderUserId)
        .get(const GetOptions(source: Source.server));
    String? ongoingAlertId;
    int? latestTriggeredAt;
    for (final document in existingSnapshot.docs) {
      final data = document.data();
      if (SosAlertModel.statusFromFirestore(data['status']) !=
          SosStatus.active) {
        continue;
      }
      final timestamp = data['triggeredAt'];
      final triggeredAt = timestamp is Timestamp
          ? timestamp.microsecondsSinceEpoch
          : null;
      if (ongoingAlertId == null ||
          (triggeredAt != null &&
              (latestTriggeredAt == null || triggeredAt > latestTriggeredAt))) {
        ongoingAlertId = document.id;
        latestTriggeredAt = triggeredAt;
      }
    }
    if (ongoingAlertId != null) return ongoingAlertId;
    final document = alert.id.isEmpty ? _alerts.doc() : _alerts.doc(alert.id);
    await document.set(SosAlertModel.toFirestore(alert));
    return document.id;
  }

  @override
  Stream<List<SosAlert>> watchActiveAlerts(String elderId) => _alerts
      .where('elderUserId', isEqualTo: elderId)
      .snapshots()
      .map((snapshot) {
        final alerts = snapshot.docs
            .where(
              (document) =>
                  SosAlertModel.statusFromFirestore(
                    document.data()['status'],
                  ) ==
                  SosStatus.active,
            )
            .map(SosAlertModel.fromFirestore)
            .toList();
        alerts.sort((a, b) => b.triggeredAt.compareTo(a.triggeredAt));
        return alerts;
      });

  @override
  Stream<SosAlert?> watchAlert(String alertId) => _alerts
      .doc(alertId)
      .snapshots()
      .map(
        (snapshot) =>
            snapshot.exists ? SosAlertModel.fromFirestore(snapshot) : null,
      );

  @override
  Future<void> acknowledgeAlert({
    required String alertId,
    required String childId,
  }) => _transition(
    alertId: alertId,
    actorId: childId,
    to: SosStatus.acknowledged,
    values: {
      'acknowledgedAt': FieldValue.serverTimestamp(),
      'acknowledgedById': childId,
    },
  );

  @override
  Future<void> updateLocation({
    required String alertId,
    required double latitude,
    required double longitude,
    required double accuracy,
    required DateTime capturedAt,
  }) => _alerts.doc(alertId).update({
    'latitude': latitude,
    'longitude': longitude,
    'locationAccuracy': accuracy,
    'locationCapturedAt': Timestamp.fromDate(capturedAt),
  });

  @override
  Future<void> cancelAlert({
    required String alertId,
    required String userId,
    required String reason,
  }) => _transition(
    alertId: alertId,
    actorId: userId,
    to: SosStatus.cancelled,
    values: {
      'resolvedAt': FieldValue.serverTimestamp(),
      'cancelledById': userId,
      'cancellationReason': reason.trim(),
    },
  );

  Future<void> _transition({
    required String alertId,
    required String actorId,
    required SosStatus to,
    required Map<String, Object?> values,
  }) async {
    final alertRef = _alerts.doc(alertId);
    final updated = await _firestore.runTransaction((transaction) async {
      final snapshot = await transaction.get(alertRef);
      if (!snapshot.exists) throw StateError('Cảnh báo SOS không còn tồn tại.');
      if (SosAlertModel.statusFromFirestore(snapshot.data()?['status']) !=
          SosStatus.active) {
        if (to == SosStatus.cancelled) return false;
        throw StateError('Cảnh báo đã được người khác cập nhật.');
      }
      transaction.update(alertRef, {'status': to.name, ...values});
      return true;
    });
    if (!updated) return;

    // Nhật ký là dữ liệu bổ sung: không được phép làm thất bại thao tác SOS
    // chính khi rules cũ chưa hỗ trợ subcollection `events`.
    try {
      await alertRef.collection('events').add({
        'fromStatus': SosStatus.active.name,
        'toStatus': to.name,
        'actorId': actorId,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } on FirebaseException {
      // Trạng thái SOS đã được cập nhật thành công; có thể ghi nhật ký lại sau.
    }
  }
}
