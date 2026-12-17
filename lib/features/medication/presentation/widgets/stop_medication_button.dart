import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../core/error/app_exception.dart';
import '../../../../core/widgets/save_form_dialog.dart';
import '../../domain/entities/pill_schedule.dart';
import '../providers/medication_providers.dart';

class StopMedicationButton extends ConsumerStatefulWidget {
  const StopMedicationButton({
    super.key,
    required this.schedule,
    this.compact = false,
  });

  final PillSchedule schedule;
  final bool compact;

  @override
  ConsumerState<StopMedicationButton> createState() =>
      _StopMedicationButtonState();
}

class _StopMedicationButtonState extends ConsumerState<StopMedicationButton> {
  bool _loading = false;

  Future<void> _stop() async {
    if (_loading) return;
    final schedule = widget.schedule;
    final repository = ref.read(medicationRepositoryProvider);
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _loading = true);
    try {
      final stopped = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => FilledButtonTheme(
          data: FilledButtonThemeData(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
          ),
          child: SaveFormDialog(
            title: 'Dừng lịch thuốc?',
            saveLabel: 'Dừng thuốc',
            builder: (_, _) => Text(
              'Dừng nhắc ${schedule.medicationName}. Lịch thuốc và lịch sử đã uống vẫn được giữ lại.',
              textAlign: TextAlign.center,
            ),
            onSave: () async {
              try {
                await repository.stopSchedule(
                  scheduleId: schedule.id,
                  elderId: schedule.elderUserId,
                );
              } on FirebaseException catch (error) {
                if (error.code == 'permission-denied') {
                  throw DatabaseException(
                    'Tài khoản không có quyền dừng lịch thuốc này.',
                    error,
                  );
                }
                if (error.code == 'unavailable' ||
                    error.code == 'deadline-exceeded') {
                  throw NetworkException(
                    'Không thể kết nối để dừng lịch thuốc. Hãy thử lại.',
                    error,
                  );
                }
                rethrow;
              }
              return true;
            },
          ),
        ),
      );
      if (stopped == true && messenger != null && messenger.mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text('Đã dừng ${schedule.medicationName}.')),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.schedule.isActive) return const SizedBox.shrink();
    const icon = Icon(Icons.stop_circle_outlined);
    if (widget.compact) {
      return IconButton(
        onPressed: _loading ? null : _stop,
        color: AppColors.danger,
        tooltip: 'Dừng thuốc',
        icon: icon,
      );
    }
    return TextButton.icon(
      onPressed: _loading ? null : _stop,
      style: TextButton.styleFrom(foregroundColor: AppColors.danger),
      icon: icon,
      label: const Text('Ngừng thuốc'),
    );
  }
}
