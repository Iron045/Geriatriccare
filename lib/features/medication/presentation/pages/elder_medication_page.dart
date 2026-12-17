import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../core/widgets/app_error_dialog.dart';
import '../../../../core/widgets/load_error_state.dart';
import '../../../authentication/presentation/providers/auth_providers.dart';
import '../../domain/entities/medication_intake.dart';
import '../../domain/entities/pill_schedule.dart';
import '../../domain/entities/scheduled_medication_dose.dart';
import '../providers/medication_providers.dart';
import '../widgets/medication_history_section.dart';
import '../widgets/medication_schedule_dialog.dart';
import '../widgets/stop_medication_button.dart';

class ElderMedicationPage extends ConsumerWidget {
  const ElderMedicationPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final elderId = ref.watch(authRepositoryProvider).currentUserId;
    final schedules = ref.watch(medicationSchedulesProvider);
    final intakes = ref.watch(todayMedicationIntakesProvider);
    return SafeArea(
      child: schedules.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => LoadErrorState(
          message: 'Không thể tải danh sách thuốc: $error',
          onRetry: () => ref.invalidate(medicationSchedulesProvider),
        ),
        data: (items) => intakes.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => LoadErrorState(
            message: 'Không thể tải trạng thái uống thuốc: $error',
            onRetry: () => ref.invalidate(todayMedicationIntakesProvider),
          ),
          data: (logs) => _MedicationList(
            schedules: items,
            intakes: logs,
            elderId: elderId,
          ),
        ),
      ),
    );
  }
}

class _MedicationList extends ConsumerWidget {
  const _MedicationList({
    required this.schedules,
    required this.intakes,
    required this.elderId,
  });
  final List<PillSchedule> schedules;
  final List<MedicationIntake> intakes;
  final String? elderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final elderId = this.elderId;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final doses = buildMedicationDosesForDay(schedules, now);
    final futureSchedules = schedules.where((schedule) {
      if (!schedule.isActive) return false;
      final start = DateTime(
        schedule.startDate.year,
        schedule.startDate.month,
        schedule.startDate.day,
      );
      return start.isAfter(today);
    }).toList()..sort((a, b) => a.startDate.compareTo(b.startDate));
    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(medicationSchedulesProvider);
        ref.invalidate(todayMedicationIntakesProvider);
        if (elderId != null) {
          ref.invalidate(medicationHistorySyncProvider(elderId));
        }
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(24),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Thuốc của tôi',
                  style: Theme.of(
                    context,
                  ).textTheme.headlineLarge?.copyWith(color: AppColors.primary),
                ),
              ),
              IconButton.filled(
                onPressed: elderId == null
                    ? null
                    : () => showMedicationScheduleDialog(
                        context,
                        ref,
                        elderId: elderId,
                      ),
                tooltip: 'Thêm lịch thuốc',
                icon: const Icon(Icons.add_rounded),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const SizedBox(height: 20),
          if (schedules.isEmpty)
            const _EmptyState()
          else if (doses.isEmpty)
            const _NoDoseToday()
          else
            ...doses.map((dose) {
              final taken = intakes.any(
                (intake) =>
                    intake.scheduleId == dose.schedule.id &&
                    intake.scheduledAt.year == dose.scheduledAt.year &&
                    intake.scheduledAt.month == dose.scheduledAt.month &&
                    intake.scheduledAt.day == dose.scheduledAt.day &&
                    intake.scheduledAt.hour == dose.scheduledAt.hour &&
                    intake.scheduledAt.minute == dose.scheduledAt.minute,
              );
              return Padding(
                padding: const EdgeInsets.only(bottom: 20),
                child: _DoseCard(dose: dose, taken: taken),
              );
            }),
          if (futureSchedules.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('Lịch sắp tới', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            ...futureSchedules.map(
              (schedule) => _FutureScheduleCard(schedule: schedule),
            ),
          ],
          if (elderId != null) MedicationHistorySection(elderId: elderId),
        ],
      ),
    );
  }
}

class _DoseCard extends ConsumerStatefulWidget {
  const _DoseCard({required this.dose, required this.taken});
  final ScheduledMedicationDose dose;
  final bool taken;

  @override
  ConsumerState<_DoseCard> createState() => _DoseCardState();
}

class _DoseCardState extends ConsumerState<_DoseCard> {
  bool loading = false;

  Future<void> confirm() async {
    setState(() => loading = true);
    try {
      await ref
          .read(medicationRepositoryProvider)
          .confirmTaken(
            elderId: widget.dose.schedule.elderUserId,
            scheduleId: widget.dose.schedule.id,
            medicationName: widget.dose.schedule.medicationName,
            dosage: widget.dose.schedule.dosage,
            scheduledAt: widget.dose.scheduledAt,
            takenAt: DateTime.now(),
          );
    } catch (error) {
      if (mounted) {
        await showAppErrorDialog(
          context,
          title: 'Không thể xác nhận',
          message: error,
        );
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final schedule = widget.dose.schedule;
    final missed =
        !widget.taken &&
        DateTime.now().isAfter(
          widget.dose.scheduledAt.add(const Duration(hours: 5)),
        );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 34,
              backgroundColor: widget.taken
                  ? const Color(0xFFD8F7E3)
                  : const Color(0xFFDCE8FF),
              child: Icon(
                widget.taken ? Icons.check_rounded : Icons.medication_rounded,
                size: 38,
                color: widget.taken ? AppColors.success : AppColors.primary,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${_formatDate(widget.dose.scheduledAt)} • '
                    '${_formatTime(widget.dose.scheduledAt.hour, widget.dose.scheduledAt.minute)}',
                    style: const TextStyle(
                      color: AppColors.primary,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    schedule.medicationName,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Text(
                    '${schedule.dosage} • ${schedule.instruction}',
                    style: const TextStyle(
                      fontSize: 17,
                      color: AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 12),
                  widget.taken
                      ? const Chip(
                          avatar: Icon(
                            Icons.check_circle,
                            color: AppColors.success,
                          ),
                          label: Text('Đã uống'),
                        )
                      : missed
                      ? const Chip(
                          avatar: Icon(
                            Icons.warning_rounded,
                            color: AppColors.danger,
                          ),
                          label: Text('Bỏ lỡ'),
                        )
                      : OutlinedButton.icon(
                          onPressed: loading ? null : confirm,
                          icon: loading
                              ? const SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.check_circle_outline),
                          label: const Text('Xác nhận uống'),
                        ),
                  StopMedicationButton(schedule: schedule),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 70),
    child: Column(
      children: [
        const Icon(
          Icons.medication_outlined,
          size: 82,
          color: AppColors.textMuted,
        ),
        const SizedBox(height: 18),
        Text(
          'Chưa có lịch uống thuốc',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        const Text(
          'Nhấn nút + để thêm lịch thuốc đầu tiên.',
          style: TextStyle(fontSize: 17, color: AppColors.textMuted),
        ),
      ],
    ),
  );
}

class _NoDoseToday extends StatelessWidget {
  const _NoDoseToday();

  @override
  Widget build(BuildContext context) => const Card(
    child: Padding(
      padding: EdgeInsets.all(24),
      child: Row(
        children: [
          Icon(Icons.today_rounded, size: 38, color: AppColors.textMuted),
          SizedBox(width: 14),
          Expanded(child: Text('Không có liều thuốc trong hôm nay.')),
        ],
      ),
    ),
  );
}

class _FutureScheduleCard extends StatelessWidget {
  const _FutureScheduleCard({required this.schedule});

  final PillSchedule schedule;

  @override
  Widget build(BuildContext context) {
    final times = schedule.timesInMinutes
        .map((minute) => _formatTime(minute ~/ 60, minute % 60))
        .join(', ');
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      child: ListTile(
        contentPadding: const EdgeInsets.all(18),
        leading: const CircleAvatar(
          radius: 29,
          backgroundColor: Color(0xFFDCE8FF),
          child: Icon(Icons.event_available_rounded, color: AppColors.primary),
        ),
        title: Text(
          schedule.medicationName,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
        ),
        subtitle: Text(
          'Bắt đầu ${_formatDate(schedule.startDate)} • $times\n'
          '${schedule.dosage} • ${schedule.instruction}',
        ),
        isThreeLine: true,
        trailing: StopMedicationButton(schedule: schedule, compact: true),
      ),
    );
  }
}

String _formatTime(int hour, int minute) =>
    '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

String _formatDate(DateTime value) =>
    '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}/${value.year}';
