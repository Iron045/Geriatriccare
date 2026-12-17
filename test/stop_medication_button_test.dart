import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geriatriccare/features/medication/domain/entities/pill_schedule.dart';
import 'package:geriatriccare/features/medication/domain/repositories/medication_repository.dart';
import 'package:geriatriccare/features/medication/presentation/providers/medication_providers.dart';
import 'package:geriatriccare/features/medication/presentation/widgets/stop_medication_button.dart';

void main() {
  testWidgets(
    'stop keeps the confirmed target when the schedule list changes',
    (tester) async {
      final repository = _StopRepository();
      final current = ValueNotifier<PillSchedule?>(
        _schedule('first', 'elder-a'),
      );
      addTearDown(current.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            medicationRepositoryProvider.overrideWithValue(repository),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: ValueListenableBuilder<PillSchedule?>(
                valueListenable: current,
                builder: (context, schedule, _) => schedule == null
                    ? const Text('Danh sách đã cập nhật')
                    : StopMedicationButton(schedule: schedule),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Ngừng thuốc'));
      await tester.pumpAndSettle();
      current.value = _schedule('second', 'elder-b');
      await tester.pump();

      await tester.tap(find.text('Dừng thuốc'));
      await tester.pump();
      expect(repository.stops, [('first', 'elder-a')]);
      repository.pending.completeError(StateError('Lỗi ghi thử nghiệm'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Lỗi ghi thử nghiệm'), findsOneWidget);
      expect(find.text('Dừng lịch thuốc?'), findsOneWidget);

      repository.pending = Completer<void>();
      await tester.tap(find.text('Dừng thuốc'));
      await tester.pump();
      expect(repository.stops, [('first', 'elder-a'), ('first', 'elder-a')]);
      current.value = null;
      await tester.pump();
      repository.pending.complete();
      await tester.pumpAndSettle();
      expect(find.text('Dừng lịch thuốc?'), findsNothing);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

PillSchedule _schedule(String id, String elderId) => PillSchedule(
  id: id,
  elderUserId: elderId,
  medicationName: 'Lịch thuốc $id',
  dosage: '1 viên',
  instruction: '',
  timesInMinutes: const [480],
  startDate: DateTime(2026, 12, 10),
);

final class _StopRepository extends Fake implements MedicationRepository {
  final stops = <(String, String)>[];
  Completer<void> pending = Completer<void>();

  @override
  Future<void> stopSchedule({
    required String scheduleId,
    required String elderId,
  }) {
    stops.add((scheduleId, elderId));
    return pending.future;
  }
}
