import 'entities/medical_appointment.dart';

void validateNewAppointment(MedicalAppointment appointment, DateTime now) {
  if (appointment.title.trim().isEmpty ||
      appointment.hospitalName.trim().isEmpty) {
    throw ArgumentError('Vui lòng nhập nội dung khám và cơ sở y tế.');
  }
  final latest = DateTime(now.year + 10, now.month, now.day, 23, 59, 59, 999);
  if (!appointment.scheduledAt.isAfter(now) ||
      appointment.scheduledAt.isAfter(latest)) {
    throw ArgumentError('Thời gian khám phải ở tương lai, trong vòng 10 năm.');
  }
  final assigned = appointment.assigneeId != null;
  if ((assigned &&
          (appointment.assigneeId!.isEmpty ||
              appointment.assigneeName?.trim().isNotEmpty != true ||
              appointment.status != AppointmentStatus.accepted)) ||
      (!assigned && appointment.status != AppointmentStatus.unassigned)) {
    throw ArgumentError(
      'Người phụ trách và trạng thái lịch khám không hợp lệ.',
    );
  }
}

void validateAppointmentTransition({
  required AppointmentStatus status,
  required AppointmentStatus target,
  required String? assigneeId,
  required String userId,
  required DateTime scheduledAt,
  required DateTime now,
}) {
  if (target == AppointmentStatus.accepted) {
    if (status != AppointmentStatus.unassigned) {
      throw StateError('Lịch khám đã có người nhận hoặc đã kết thúc.');
    }
    return;
  }
  if (status != AppointmentStatus.accepted || assigneeId != userId) {
    throw StateError('Chỉ người đang phụ trách được thực hiện thao tác này.');
  }
  if (target == AppointmentStatus.completed && now.isBefore(scheduledAt)) {
    throw StateError('Chưa đến thời gian hẹn, chưa thể hoàn thành lịch khám.');
  }
}
