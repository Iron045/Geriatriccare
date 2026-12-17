import 'package:flutter_test/flutter_test.dart';
import 'package:geriatriccare/features/medical_records/domain/entities/medical_visit.dart';
import 'package:geriatriccare/features/medical_records/domain/medical_visit_group.dart';

MedicalVisit visit(
  String id,
  String diagnosis,
  int day, {
  String hospital = 'Bệnh viện',
  int? number,
}) => MedicalVisit(
  id: id,
  elderUserId: 'elder',
  visitDate: DateTime(2026, 12, day),
  hospitalName: hospital,
  diagnosis: diagnosis,
  createdById: 'relative',
  visitNumber: number,
);

void main() {
  test('groups matching diagnoses and sorts visits newest first', () {
    final groups = groupMedicalVisitsByDiagnosis([
      visit('old', '  Tăng  huyết áp ', 1),
      visit('other', 'Đái tháo đường', 2),
      visit('new', 'tăng huyết áp', 3),
    ]);

    expect(groups.map((group) => group.key), [
      'tăng huyết áp',
      'đái tháo đường',
    ]);
    expect(groups.first.visits.map((item) => item.id), ['new', 'old']);
    expect(groups.last.visits.single.id, 'other');
  });

  test('keeps visits without a diagnosis in a separate group', () {
    final groups = groupMedicalVisitsByDiagnosis([visit('legacy', '  ', 1)]);

    expect(groups.single.diagnosis, 'Chưa ghi chẩn đoán');
    expect(groups.single.visits.single.id, 'legacy');
  });

  test(
    'keeps saved visit numbers and numbers older records before filtering',
    () {
      final items = [
        visit('second', 'Tăng huyết áp', 10),
        visit('first', 'Tăng huyết áp', 4),
        visit('backdated', '  tăng   huyết áp ', 1, number: 3),
        visit('other', 'Đái tháo đường', 8),
      ];
      expect(medicalVisitNumbers(items), {
        'first': 1,
        'second': 2,
        'backdated': 3,
        'other': 1,
      });
      final group = groupMedicalVisitsByDiagnosis(
        items,
        query: 'tang huyet lan kham 2',
      ).single;
      expect(group.visits.single.id, 'second');
      expect(group.visitNumbers['second'], 2);
    },
  );

  test('searches by disease without accents and preserves visit order', () {
    final items = [
      visit('old', 'Tăng huyết áp', 1),
      visit('other', 'Đái tháo đường', 2),
      visit('new', 'Tăng huyết áp', 3),
    ];

    final groups = groupMedicalVisitsByDiagnosis(
      items,
      query: '  TANG HUYET  ',
    );
    expect(groups.single.diagnosis, 'Tăng huyết áp');
    expect(groups.single.visits.map((item) => item.id), ['new', 'old']);
  });

  test('finds the exact visit number in each diagnosis group', () {
    final items = [
      visit('pressure-1', 'Tăng huyết áp', 1, number: 1),
      visit('pressure-2', 'Tăng huyết áp', 2, number: 2),
      visit('pressure-12', 'Tăng huyết áp', 12, number: 12),
      visit('diabetes-1', 'Đái tháo đường típ 2', 3, number: 1),
      visit('diabetes-2', 'Đái tháo đường típ 2', 4, number: 2),
    ];

    for (final query in [
      ' 2 ',
      'lần 2',
      'lần thứ 2',
      'LẦN KHÁM THỨ 2',
      'lan kham so 2',
      '# 2',
      'Lần khám: 2',
    ]) {
      final groups = groupMedicalVisitsByDiagnosis(items, query: query);
      expect(
        groups.expand((group) => group.visits).map((visit) => visit.id),
        unorderedEquals(['pressure-2', 'diabetes-2']),
        reason: query,
      );
    }
    expect(groupMedicalVisitsByDiagnosis(items, query: '2026'), hasLength(2));
    expect(groupMedicalVisitsByDiagnosis(items, query: 'lần 20'), isEmpty);
  });

  test(
    'filters individual visits by date and hospital within the same disease',
    () {
      final items = [
        visit('old', 'Tăng huyết áp', 1, hospital: 'Bệnh viện Chợ Rẫy'),
        visit('new', 'Tăng huyết áp', 3, hospital: 'Bệnh viện Thống Nhất'),
        visit('later', 'Tăng huyết áp', 11, hospital: 'Bệnh viện Chợ Rẫy'),
      ];

      expect(
        groupMedicalVisitsByDiagnosis(
          items,
          query: 'tang huyet 1/12',
        ).single.visits.single.id,
        'old',
      );
      expect(
        groupMedicalVisitsByDiagnosis(
          items,
          query: 'thong nhat 2026-12-03',
        ).single.visits.single.id,
        'new',
      );
      expect(
        groupMedicalVisitsByDiagnosis(items, query: 'cho ray 03/12'),
        isEmpty,
      );
      expect(
        groupMedicalVisitsByDiagnosis(
          items,
          query: 'thống nhất, lần khám thứ 2 · 03/12/2026',
        ).single.visits.single.id,
        'new',
      );
    },
  );
}
