import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../authentication/presentation/providers/auth_providers.dart';
import '../../data/repositories/medication_repository_impl.dart';
import '../../domain/entities/medication_intake.dart';
import '../../domain/entities/medication_history_entry.dart';
import '../../domain/entities/pill_schedule.dart';
import '../../domain/repositories/medication_repository.dart';

final medicationRepositoryProvider = Provider<MedicationRepository>(
  (ref) => MedicationRepositoryImpl(ref.watch(firestoreProvider)),
);

final medicationSchedulesProvider = StreamProvider<List<PillSchedule>>((ref) {
  final userId = ref.watch(authUserIdProvider).asData?.value;
  if (userId == null) return const Stream.empty();
  return ref.watch(medicationRepositoryProvider).watchSchedules(userId);
});

final medicationSchedulesForElderProvider =
    StreamProvider.family<List<PillSchedule>, String>((ref, elderId) {
      return ref.watch(medicationRepositoryProvider).watchSchedules(elderId);
    });

final todayMedicationIntakesProvider =
    StreamProvider.autoDispose<List<MedicationIntake>>((ref) {
      final userId = ref.watch(authUserIdProvider).asData?.value;
      if (userId == null) return const Stream.empty();
      return ref
          .watch(medicationRepositoryProvider)
          .watchIntakes(
            elderId: userId,
            day:
                ref.watch(_medicationDayProvider).asData?.value ??
                _medicationDay(),
          );
    });

final todayMedicationIntakesForElderProvider = StreamProvider.autoDispose
    .family<List<MedicationIntake>, String>((ref, elderId) {
      return ref
          .watch(medicationRepositoryProvider)
          .watchIntakes(
            elderId: elderId,
            day:
                ref.watch(_medicationDayProvider).asData?.value ??
                _medicationDay(),
          );
    });

final _medicationDayProvider = StreamProvider.autoDispose<DateTime>((
  ref,
) async* {
  final today = _medicationDay();
  yield today;
  yield* Stream.periodic(
    const Duration(seconds: 30),
    (_) => _medicationDay(),
  ).distinct();
});

DateTime _medicationDay() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

final medicationHistoryProvider =
    StreamProvider.family<List<MedicationHistoryEntry>, String>((ref, elderId) {
      return ref.watch(medicationRepositoryProvider).watchHistory(elderId);
    });

final medicationHistorySyncProvider = FutureProvider.family<void, String>((
  ref,
  elderId,
) async {
  final schedules = await ref.watch(
    medicationSchedulesForElderProvider(elderId).future,
  );
  await ref
      .read(medicationRepositoryProvider)
      .syncMissedDoses(
        elderId: elderId,
        schedules: schedules,
        now: DateTime.now(),
      );
});
