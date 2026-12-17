import 'entities/medical_visit.dart';

class MedicalVisitGroup {
  const MedicalVisitGroup({
    required this.key,
    required this.diagnosis,
    required this.visits,
    required this.visitNumbers,
  });

  final String key;
  final String diagnosis;
  final List<MedicalVisit> visits;
  final Map<String, int> visitNumbers;
}

String medicalDiagnosisKey(String diagnosis) =>
    diagnosis.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

List<MedicalVisitGroup> groupMedicalVisitsByDiagnosis(
  Iterable<MedicalVisit> visits, {
  String query = '',
}) {
  final items = visits.toList();
  final normalizedQuery = _searchText(query).trim();
  final matchedNumber = _visitNumberTerm.firstMatch(normalizedQuery);
  final visitNumber = int.tryParse(matchedNumber?.group(1) ?? '');
  final bareNumber = _numberOnly.hasMatch(normalizedQuery)
      ? int.tryParse(normalizedQuery)
      : null;
  final terms = normalizedQuery
      .replaceFirst(_visitNumberTerm, '')
      .split(RegExp(r'[\s,;·]+'))
      .where((term) => term.isNotEmpty)
      .toList();
  final numbers = medicalVisitNumbers(items);
  final ordered =
      items.where((visit) {
        final number = numbers[visit.id];
        if (bareNumber != null) {
          return number == bareNumber ||
              visit.visitDate.year.toString() == normalizedQuery;
        }
        return (matchedNumber == null || number == visitNumber) &&
            (terms.isEmpty || _matchesVisit(visit, terms));
      }).toList()..sort((a, b) {
        final byDate = b.visitDate.compareTo(a.visitDate);
        return byDate == 0 ? a.id.compareTo(b.id) : byDate;
      });
  final groups = <String, List<MedicalVisit>>{};
  String normalize(String diagnosis) =>
      diagnosis.trim().replaceAll(RegExp(r'\s+'), ' ');

  for (final visit in ordered) {
    final key = medicalDiagnosisKey(visit.diagnosis);
    groups.putIfAbsent(key, () => []).add(visit);
  }

  return [
    for (final entry in groups.entries)
      MedicalVisitGroup(
        key: entry.key,
        diagnosis: entry.key.isEmpty
            ? 'Chưa ghi chẩn đoán'
            : normalize(entry.value.first.diagnosis),
        visits: List.unmodifiable(entry.value),
        visitNumbers: {
          for (final visit in entry.value) visit.id: numbers[visit.id]!,
        },
      ),
  ];
}

/// Old records are numbered by visit date within the gaps left by saved numbers.
Map<String, int> medicalVisitNumbers(Iterable<MedicalVisit> visits) {
  final byDisease = <(String, String), List<MedicalVisit>>{};
  for (final visit in visits) {
    byDisease
        .putIfAbsent((
          visit.elderUserId,
          medicalDiagnosisKey(visit.diagnosis),
        ), () => [])
        .add(visit);
  }
  final result = <String, int>{};
  for (final group in byDisease.values) {
    final ordered = group.toList()
      ..sort((a, b) {
        final order = a.visitDate.compareTo(b.visitDate);
        return order == 0 ? a.id.compareTo(b.id) : order;
      });
    final used = <int>{};
    for (final visit in ordered) {
      final number = visit.visitNumber;
      if (number != null && number > 0 && used.add(number)) {
        result[visit.id] = number;
      }
    }
    var next = 1;
    for (final visit in ordered) {
      if (result.containsKey(visit.id)) continue;
      while (used.contains(next)) {
        next++;
      }
      result[visit.id] = next++;
    }
  }
  return result;
}

bool _matchesVisit(MedicalVisit visit, List<String> terms) {
  final date = visit.visitDate;
  final day = date.day.toString().padLeft(2, '0');
  final month = date.month.toString().padLeft(2, '0');
  final description = _searchText(
    [
      visit.diagnosis.trim().isEmpty ? 'Chưa ghi chẩn đoán' : visit.diagnosis,
      visit.hospitalName,
    ].join(' '),
  );
  final dates = [
    '$day/$month/${date.year}',
    '${date.day}/${date.month}/${date.year}',
    '$day-$month-${date.year}',
    '${date.year}-$month-$day',
  ];
  return terms.every(
    (term) => _dateTerm.hasMatch(term)
        ? dates.any(
            (value) =>
                value == term ||
                value.startsWith('$term/') ||
                value.startsWith('$term-'),
          )
        : description.contains(term) || date.year.toString() == term,
  );
}

final _dateTerm = RegExp(r'^\d+[/-]\d');
final _numberOnly = RegExp(r'^\d+$');
final _visitNumberTerm = RegExp(
  r'(?:\blan(?:\s+kham)?(?:\s+(?:thu|so))?[\s:#]+|#\s*)(\d+)\b(?![/-]\d)',
);
final _accentPatterns = <String, RegExp>{
  'a': RegExp('[àáảãạăằắẳẵặâầấẩẫậ]'),
  'd': RegExp('đ'),
  'e': RegExp('[èéẻẽẹêềếểễệ]'),
  'i': RegExp('[ìíỉĩị]'),
  'o': RegExp('[òóỏõọôồốổỗộơờớởỡợ]'),
  'u': RegExp('[ùúủũụưừứửữự]'),
  'y': RegExp('[ỳýỷỹỵ]'),
};
final _combiningAccents = RegExp(r'[\u0300-\u036f]');

String _searchText(String value) {
  var normalized = value.toLowerCase().replaceAll(_combiningAccents, '');
  for (final entry in _accentPatterns.entries) {
    normalized = normalized.replaceAll(entry.value, entry.key);
  }
  return normalized;
}
