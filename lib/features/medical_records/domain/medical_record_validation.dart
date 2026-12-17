import 'entities/medical_visit.dart';

const maxMedicalDocumentBytes = 15 * 1024 * 1024;

void validateMedicalVisit(MedicalVisit visit, DateTime now) {
  if (visit.hospitalName.trim().isEmpty || visit.diagnosis.trim().isEmpty) {
    throw ArgumentError('Vui lòng nhập bệnh viện và chẩn đoán.');
  }
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(
    visit.visitDate.year,
    visit.visitDate.month,
    visit.visitDate.day,
  );
  if (day.isAfter(today)) {
    throw ArgumentError('Ngày khám không được ở tương lai.');
  }
}

void validateMedicalDocument(String fileName, String contentType, int length) {
  if (fileName.trim().isEmpty) {
    throw ArgumentError('Tên tệp không được để trống.');
  }
  if (!contentType.startsWith('image/') && contentType != 'application/pdf') {
    throw ArgumentError('Chỉ chấp nhận hình ảnh hoặc PDF.');
  }
  if (length <= 0 || length >= maxMedicalDocumentBytes) {
    throw ArgumentError('Tệp phải có dữ liệu và nhỏ hơn 15 MB.');
  }
}
