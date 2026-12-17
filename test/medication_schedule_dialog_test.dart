import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geriatriccare/features/medication/domain/entities/pill_schedule.dart';
import 'package:geriatriccare/features/medication/domain/repositories/medication_repository.dart';
import 'package:geriatriccare/features/medication/presentation/providers/medication_providers.dart';
import 'package:geriatriccare/features/medication/presentation/widgets/medication_schedule_dialog.dart';

void main() {
  testWidgets('adds a schedule and keeps the form alive until it closes', (
    tester,
  ) async {
    final repository = _MedicationRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [medicationRepositoryProvider.overrideWithValue(repository)],
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => showMedicationScheduleDialog(
                  context,
                  ref,
                  elderId: 'elder-under-care',
                ),
                child: const Text('Mở biểu mẫu thuốc'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Mở biểu mẫu thuốc'));
    await tester.pumpAndSettle();

    final name = find.byType(TextField).first;
    await tester.enterText(name, 'Thuốc kiểm thử');
    await tester.tap(find.text('Lưu thuốc'));
    await tester.pumpAndSettle();
    expect(find.text('Vui lòng chọn giờ uống'), findsOneWidget);
    expect(repository.writes, isEmpty);

    await tester.ensureVisible(find.text('Giờ uống *'));
    await tester.tap(find.text('Giờ uống *'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Lưu thuốc'));
    await tester.pump();
    repository.pending.completeError(StateError('Không thể lưu lịch thử'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Không thể lưu lịch thử'), findsOneWidget);
    expect(find.text('Thuốc kiểm thử'), findsOneWidget);

    repository.pending = Completer<void>();
    await tester.ensureVisible(name);
    await tester.tap(name);
    final controller = tester.widget<TextField>(name).controller!;
    await tester.tap(find.text('Lưu thuốc'));
    await tester.pump();
    expect(repository.writes, hasLength(2));
    final saved = repository.writes.last;
    expect(saved.elderUserId, 'elder-under-care');
    expect(saved.medicationName, 'Thuốc kiểm thử');
    expect(saved.timesInMinutes, hasLength(1));
    expect(saved.endDate, isNull);

    repository.pending.complete();
    await tester.pump();
    void listener() {}
    // Popping returns to the launcher before the closing animation completes.
    controller.addListener(listener);
    controller.removeListener(listener);
    await tester.pumpAndSettle();
    expect(find.text('Thêm lịch uống thuốc'), findsNothing);
    expect(() => controller.addListener(listener), throwsFlutterError);
    expect(tester.takeException(), isNull);
  });
}

final class _MedicationRepository extends Fake implements MedicationRepository {
  final writes = <PillSchedule>[];
  Completer<void> pending = Completer<void>();

  @override
  Future<void> createSchedule(PillSchedule schedule) {
    writes.add(schedule);
    return pending.future;
  }
}
