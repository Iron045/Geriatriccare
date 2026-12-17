import 'entities/pill_schedule.dart';

void validateMedicationSchedule(PillSchedule schedule, DateTime now) {
  if (schedule.medicationName.trim().isEmpty) {
    throw ArgumentError('Vui lòng nhập tên thuốc.');
  }
  final quantity = int.tryParse(schedule.dosage.split(' ').first);
  if (quantity == null || quantity < 1 || quantity > 20) {
    throw ArgumentError('Liều dùng phải từ 1 đến 20 viên.');
  }
  if (schedule.timesInMinutes.length != 1 ||
      schedule.timesInMinutes.single < 0 ||
      schedule.timesInMinutes.single >= 1440) {
    throw ArgumentError('Mỗi lịch thuốc phải có đúng một giờ uống hợp lệ.');
  }
  DateTime day(DateTime value) => DateTime(value.year, value.month, value.day);
  final start = day(schedule.startDate);
  if (start.isBefore(day(now))) {
    throw ArgumentError('Ngày bắt đầu phải từ hôm nay trở đi.');
  }
  if (schedule.endDate != null && day(schedule.endDate!).isBefore(start)) {
    throw ArgumentError('Ngày kết thúc không được trước ngày bắt đầu.');
  }
}
