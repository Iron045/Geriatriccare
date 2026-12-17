import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/app_exception.dart';
import '../../../../core/widgets/save_form_dialog.dart';
import '../../domain/entities/pill_schedule.dart';
import '../providers/medication_providers.dart';

Future<void> showMedicationScheduleDialog(
  BuildContext context,
  WidgetRef ref, {
  required String elderId,
}) async {
  final repository = ref.read(medicationRepositoryProvider);
  await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _MedicationScheduleForm(
      elderId: elderId,
      save: (schedule) async {
        try {
          await repository.createSchedule(schedule);
        } on FirebaseException catch (error) {
          if (error.code == 'permission-denied') {
            throw DatabaseException(
              'Tài khoản không có quyền thêm lịch thuốc cho người này.',
              error,
            );
          }
          if (error.code == 'unavailable' ||
              error.code == 'deadline-exceeded') {
            throw NetworkException(
              'Không thể kết nối để thêm lịch thuốc. Hãy thử lại.',
              error,
            );
          }
          rethrow;
        }
      },
    ),
  );
}

class _MedicationScheduleForm extends StatefulWidget {
  const _MedicationScheduleForm({required this.elderId, required this.save});

  final String elderId;
  final Future<void> Function(PillSchedule) save;

  @override
  State<_MedicationScheduleForm> createState() =>
      _MedicationScheduleFormState();
}

class _MedicationScheduleFormState extends State<_MedicationScheduleForm> {
  final _key = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _instruction = TextEditingController(text: 'Uống sau ăn');
  final _today = DateUtils.dateOnly(DateTime.now());
  int _quantity = 1;
  late DateTime _start = _today;
  DateTime? _end;
  TimeOfDay? _time;

  @override
  void dispose() {
    _name.dispose();
    _instruction.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SaveFormDialog(
    title: 'Thêm lịch uống thuốc',
    saveLabel: 'Lưu thuốc',
    builder: (dialogContext, rebuild) => Form(
      key: _key,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextFormField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Tên thuốc *'),
            validator: (value) => value?.trim().isNotEmpty == true
                ? null
                : 'Vui lòng nhập tên thuốc',
          ),
          DropdownButtonFormField<int>(
            initialValue: _quantity,
            decoration: const InputDecoration(labelText: 'Liều dùng *'),
            items: List.generate(
              20,
              (i) =>
                  DropdownMenuItem(value: i + 1, child: Text('${i + 1} viên')),
            ),
            onChanged: (value) => _quantity = value ?? 1,
          ),
          TextFormField(
            controller: _instruction,
            decoration: const InputDecoration(labelText: 'Hướng dẫn uống'),
          ),
          FormField<TimeOfDay>(
            initialValue: _time,
            validator: (_) => _time == null ? 'Vui lòng chọn giờ uống' : null,
            builder: (field) => Column(
              children: [
                ListTile(
                  title: const Text('Giờ uống *'),
                  subtitle: Text(_time?.format(dialogContext) ?? 'Chưa chọn'),
                  trailing: const Icon(Icons.schedule),
                  onTap: () async {
                    final picked = await showTimePicker(
                      context: dialogContext,
                      initialTime: _time ?? TimeOfDay.now(),
                    );
                    if (picked != null && dialogContext.mounted) {
                      rebuild(() => _time = picked);
                      field.didChange(picked);
                    }
                  },
                ),
                if (field.hasError)
                  Text(
                    field.errorText!,
                    style: TextStyle(
                      color: Theme.of(dialogContext).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
          ListTile(
            title: const Text('Ngày bắt đầu *'),
            subtitle: Text(_day(_start)),
            trailing: const Icon(Icons.calendar_month),
            onTap: () async {
              final picked = await showDatePicker(
                context: dialogContext,
                initialDate: _start,
                firstDate: _today,
                lastDate: DateTime(_today.year + 10, _today.month, _today.day),
              );
              if (picked != null && dialogContext.mounted) {
                rebuild(() => _start = picked);
              }
            },
          ),
          ListTile(
            title: const Text('Ngày kết thúc (không bắt buộc)'),
            subtitle: Text(_end == null ? 'Chưa chọn' : _day(_end!)),
            trailing: _end == null
                ? const Icon(Icons.calendar_month)
                : IconButton(
                    tooltip: 'Bỏ ngày kết thúc',
                    onPressed: () => rebuild(() => _end = null),
                    icon: const Icon(Icons.close),
                  ),
            onTap: () async {
              final picked = await showDatePicker(
                context: dialogContext,
                initialDate: _end == null || _end!.isBefore(_start)
                    ? _start
                    : _end!,
                firstDate: _start,
                lastDate: DateTime(_today.year + 10, _today.month, _today.day),
              );
              if (picked != null && dialogContext.mounted) {
                rebuild(() => _end = picked);
              }
            },
          ),
        ],
      ),
    ),
    onSave: () async {
      if (!_key.currentState!.validate()) return false;
      final schedule = PillSchedule(
        id: '',
        elderUserId: widget.elderId,
        medicationName: _name.text.trim(),
        dosage: '$_quantity viên',
        instruction: _instruction.text.trim().isEmpty
            ? 'Uống sau ăn'
            : _instruction.text.trim(),
        timesInMinutes: [_time!.hour * 60 + _time!.minute],
        startDate: _start,
        endDate: _end,
      );
      await widget.save(schedule);
      return true;
    },
  );

  String _day(DateTime date) => '${date.day}/${date.month}/${date.year}';
}
