import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geriatriccare/features/medication/data/repositories/medication_repository_impl.dart';
import 'package:geriatriccare/features/medication/domain/entities/medication_intake.dart';
import 'package:geriatriccare/features/medication/domain/entities/pill_schedule.dart';
import 'package:geriatriccare/features/medication/domain/repositories/medication_repository.dart';
import 'package:geriatriccare/features/medication/presentation/pages/elder_medication_reminder_page.dart';
import 'package:geriatriccare/features/medication/presentation/providers/medication_providers.dart';

void main() {
  test(
    'confirms a new dose without reading a missing record and can retry',
    () async {
      final firestore = _Firestore();
      final repository = MedicationRepositoryImpl(firestore);
      final scheduledAt = DateTime(2026, 12, 11, 8);
      Future<void> confirm(DateTime takenAt) => repository.confirmTaken(
        elderId: 'elder',
        scheduleId: 'schedule',
        medicationName: 'Thuốc thử',
        dosage: '1 viên',
        scheduledAt: scheduledAt,
        takenAt: takenAt,
      );

      const key = 'elder_schedule_20261211_0800';
      const intakePath = 'medication_intakes/$key';
      const historyPath = 'medication_history/$key';
      final takenAt = scheduledAt.add(const Duration(minutes: 5));
      await confirm(takenAt);
      expect(firestore.readCount, 0);
      expect(firestore.saved.keys, unorderedEquals([intakePath, historyPath]));
      expect(firestore.saved[historyPath]?['status'], 'taken');
      expect(
        firestore.saved[intakePath]?['takenAt'],
        Timestamp.fromDate(takenAt),
      );

      await confirm(takenAt.add(const Duration(minutes: 5)));
      expect(
        firestore.saved[historyPath]?['takenAt'],
        Timestamp.fromDate(takenAt),
      );
      expect(
        firestore.saved[intakePath]?['takenAt'],
        Timestamp.fromDate(takenAt),
      );
    },
  );

  testWidgets(
    'reminder can retry and closes even if the intake appears before the save returns',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(900, 1100);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final repository = _ConfirmRepository();
      final intakes = StreamController<List<MedicationIntake>>();
      addTearDown(intakes.close);
      intakes.add([]);
      final now = DateTime.now();
      final scheduledAt = DateTime(now.year, now.month, now.day, 8);
      final schedule = PillSchedule(
        id: 'schedule',
        elderUserId: 'elder',
        medicationName: 'Thuốc thử',
        dosage: '1 viên',
        instruction: 'Uống sau ăn',
        timesInMinutes: const [480],
        startDate: scheduledAt,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            medicationRepositoryProvider.overrideWithValue(repository),
            todayMedicationIntakesProvider.overrideWith(
              (ref) => intakes.stream,
            ),
            medicationSchedulesProvider.overrideWith(
              (ref) => Stream.value([schedule]),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const ElderMedicationReminderPage(),
                    ),
                  ),
                  child: const Text('Xem thuốc'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Xem thuốc'));
      await tester.pumpAndSettle();
      final confirmButton = find.text('ĐÃ UỐNG');
      await tester.ensureVisible(confirmButton);
      await tester.tap(confirmButton);
      await tester.pump();
      repository.pending.completeError(StateError('Lỗi lưu thử nghiệm'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Không thể xác nhận'), findsOneWidget);
      await tester.tap(find.text('Xác nhận'));
      await tester.pumpAndSettle();

      repository.pending = Completer<void>();
      await tester.tap(confirmButton);
      await tester.pump();
      expect(repository.confirmations, [
        ('elder', 'schedule', scheduledAt),
        ('elder', 'schedule', scheduledAt),
      ]);
      intakes.add([
        MedicationIntake(
          id: 'receipt',
          elderUserId: schedule.elderUserId,
          scheduleId: schedule.id,
          scheduledAt: scheduledAt,
          takenAt: now,
        ),
      ]);
      await tester.pump();
      expect(confirmButton, findsOneWidget);

      repository.pending.complete();
      await tester.pumpAndSettle();
      expect(find.byType(ElderMedicationReminderPage), findsNothing);
      expect(find.text('Đã ghi nhận uống thuốc.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

final class _ConfirmRepository extends Fake implements MedicationRepository {
  Completer<void> pending = Completer<void>();
  final confirmations = <(String, String, DateTime)>[];

  @override
  Future<void> confirmTaken({
    required String elderId,
    required String scheduleId,
    required String medicationName,
    required String dosage,
    required DateTime scheduledAt,
    required DateTime takenAt,
  }) {
    confirmations.add((elderId, scheduleId, scheduledAt));
    return pending.future;
  }
}

final class _Firestore extends Fake implements FirebaseFirestore {
  final saved = <String, Map<String, dynamic>>{};
  int readCount = 0;

  @override
  WriteBatch batch() => _Batch(this);

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      _Collection(this, path);
}

final class _Batch extends Fake implements WriteBatch {
  _Batch(this.firestore);
  final _Firestore firestore;
  final updates = <String, Map<String, dynamic>>{};

  @override
  void set<T>(DocumentReference<T> document, T data, [SetOptions? options]) {
    updates[document.path] = data as Map<String, dynamic>;
  }

  @override
  Future<void> commit() async {
    if (updates.keys.any(
      (path) => firestore.saved[path]?['status'] == 'taken',
    )) {
      throw _permissionDenied();
    }
    firestore.saved.addAll(updates);
  }
}

// Test doubles expose only the Firestore operations used by the repository.
// ignore: subtype_of_sealed_class
final class _Collection extends Fake
    implements CollectionReference<Map<String, dynamic>> {
  _Collection(this.firestore, this.path);
  @override
  final _Firestore firestore;
  @override
  final String path;

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) =>
      _Document(firestore, '${this.path}/$path');
}

// ignore: subtype_of_sealed_class
final class _Document extends Fake
    implements DocumentReference<Map<String, dynamic>> {
  _Document(this.firestore, this.path);
  @override
  final _Firestore firestore;
  @override
  final String path;

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([
    GetOptions? options,
  ]) async {
    firestore.readCount++;
    return _Snapshot(firestore.saved[path] ?? (throw _permissionDenied()));
  }
}

// ignore: subtype_of_sealed_class
final class _Snapshot extends Fake
    implements DocumentSnapshot<Map<String, dynamic>> {
  _Snapshot(this.fields);
  final Map<String, dynamic> fields;

  @override
  Map<String, dynamic> data() => fields;
}

FirebaseException _permissionDenied() =>
    FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied');
