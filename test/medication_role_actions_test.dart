import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geriatriccare/features/account_linking/domain/entities/account_link_request.dart';
import 'package:geriatriccare/features/account_linking/presentation/providers/account_link_providers.dart';
import 'package:geriatriccare/features/authentication/domain/entities/app_user.dart';
import 'package:geriatriccare/features/authentication/domain/repositories/auth_repository.dart';
import 'package:geriatriccare/features/authentication/presentation/providers/auth_providers.dart';
import 'package:geriatriccare/features/care/presentation/pages/child_care_page.dart';
import 'package:geriatriccare/features/health/presentation/providers/health_providers.dart';
import 'package:geriatriccare/features/medication/domain/entities/medication_history_entry.dart';
import 'package:geriatriccare/features/medication/domain/entities/medication_intake.dart';
import 'package:geriatriccare/features/medication/domain/entities/pill_schedule.dart';
import 'package:geriatriccare/features/medication/domain/repositories/medication_repository.dart';
import 'package:geriatriccare/features/medication/presentation/pages/elder_medication_page.dart';
import 'package:geriatriccare/features/medication/presentation/providers/medication_providers.dart';

void main() {
  for (final role in UserRole.values) {
    testWidgets('${role.name} can add and stop the selected elder schedule', (
      tester,
    ) async {
      final now = DateTime.now();
      final user = _user(role, now);
      final repository = _MedicationRepository(now);
      await _showMedicationPage(tester, user, repository, [
        _link(user, 'other-elder', LinkRequestStatus.accepted),
        _link(user, 'selected-elder', LinkRequestStatus.accepted),
      ]);

      expect(find.byTooltip('Sửa lịch thuốc'), findsNothing);
      expect(find.text('Sửa lịch'), findsNothing);

      await tester.tap(find.byTooltip('Thêm lịch thuốc'));
      await tester.pumpAndSettle();
      expect(find.text('Thêm lịch uống thuốc'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'Lịch mới');
      final time = find.text('Giờ uống *');
      await tester.ensureVisible(time);
      await tester.tap(time);
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lưu thuốc'));
      await tester.pumpAndSettle();

      expect(repository.created.single.elderUserId, 'selected-elder');
      expect(repository.created.single.medicationName, 'Lịch mới');

      final stop = find.text('Ngừng thuốc');
      await tester.ensureVisible(stop);
      await tester.tap(stop);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dừng thuốc'));
      await tester.pumpAndSettle();
      expect(repository.stopped, [('schedule', 'selected-elder')]);
    });
  }

  testWidgets('a revoked caregiver link exposes no medication actions', (
    tester,
  ) async {
    final now = DateTime.now();
    final user = _user(UserRole.caregiver, now);
    final repository = _MedicationRepository(now);
    await _showMedicationPage(tester, user, repository, [
      _link(user, 'selected-elder', LinkRequestStatus.revoked),
    ]);

    expect(find.byTooltip('Thêm lịch thuốc'), findsNothing);
    expect(find.text('Ngừng thuốc'), findsNothing);
    expect(repository.requestedElders, isEmpty);
  });
}

AppUser _user(UserRole role, DateTime now) => AppUser(
  id: role == UserRole.elder ? 'selected-elder' : role.name,
  phoneNumber: '0900000000',
  fullName: 'Tài khoản thử nghiệm',
  role: role,
  createdAt: now,
);

AccountLinkRequest _link(
  AppUser user,
  String elderId,
  LinkRequestStatus status,
) => AccountLinkRequest(
  id: '${user.id}-$elderId',
  elderId: elderId,
  elderName: 'Người cao tuổi',
  elderPhone: '0910000000',
  childId: user.id,
  childPhone: user.phoneNumber,
  relationship: 'Chăm sóc',
  status: status,
  createdAt: user.createdAt,
);

Future<void> _showMedicationPage(
  WidgetTester tester,
  AppUser user,
  _MedicationRepository repository,
  List<AccountLinkRequest> links,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(_AuthRepository(user)),
        childAccountLinksProvider.overrideWith(
          (ref, phone) => Stream.value(links),
        ),
        healthRecordsForElderProvider.overrideWith(
          (ref, elderId) => Stream.value(const []),
        ),
        medicationRepositoryProvider.overrideWithValue(repository),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: user.role == UserRole.elder
              ? const ElderMedicationPage()
              : ChildCarePage(user: user, elderId: 'selected-elder'),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

final class _AuthRepository extends Fake implements AuthRepository {
  _AuthRepository(this.user);

  final AppUser user;

  @override
  String get currentUserId => user.id;

  @override
  Stream<String?> watchUserId() => Stream.value(user.id);

  @override
  Future<AppUser?> getProfile(String userId) async => null;
}

final class _MedicationRepository extends Fake implements MedicationRepository {
  _MedicationRepository(this.now);

  final DateTime now;
  final requestedElders = <String>[];
  final created = <PillSchedule>[];
  final stopped = <(String, String)>[];

  @override
  Stream<List<PillSchedule>> watchSchedules(String elderId) {
    requestedElders.add(elderId);
    return Stream.value([
      PillSchedule(
        id: 'schedule',
        elderUserId: elderId,
        medicationName: 'Lịch đang dùng',
        dosage: '1 viên',
        instruction: 'Uống sau ăn',
        timesInMinutes: const [480],
        startDate: now,
      ),
    ]);
  }

  @override
  Stream<List<MedicationIntake>> watchIntakes({
    required String elderId,
    required DateTime day,
  }) => Stream.value(const []);

  @override
  Stream<List<MedicationHistoryEntry>> watchHistory(String elderId) =>
      Stream.value(const []);

  @override
  Future<void> syncMissedDoses({
    required String elderId,
    required List<PillSchedule> schedules,
    required DateTime now,
  }) async {}

  @override
  Future<void> createSchedule(PillSchedule schedule) async {
    created.add(schedule);
  }

  @override
  Future<void> stopSchedule({
    required String scheduleId,
    required String elderId,
  }) async {
    stopped.add((scheduleId, elderId));
  }
}
