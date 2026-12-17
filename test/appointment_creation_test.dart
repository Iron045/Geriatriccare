import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geriatriccare/features/account_linking/domain/entities/account_link_request.dart';
import 'package:geriatriccare/features/account_linking/presentation/providers/account_link_providers.dart';
import 'package:geriatriccare/features/appointments/domain/entities/medical_appointment.dart';
import 'package:geriatriccare/features/appointments/domain/repositories/appointment_repository.dart';
import 'package:geriatriccare/features/appointments/presentation/pages/family_coordination_page.dart';
import 'package:geriatriccare/features/appointments/presentation/providers/appointment_providers.dart';
import 'package:geriatriccare/features/authentication/domain/entities/app_user.dart';
import 'package:geriatriccare/features/medical_records/domain/entities/medical_visit.dart';
import 'package:geriatriccare/features/medical_records/domain/repositories/medical_record_repository.dart';
import 'package:geriatriccare/features/medical_records/presentation/providers/medical_record_providers.dart';

void main() {
  testWidgets(
    'can save an unassigned visit or select a duplicated escort once',
    (tester) async {
      final repository = _Appointments();
      final user = AppUser(
        id: 'family',
        phoneNumber: '0900000000',
        fullName: 'Tài khoản thử nghiệm',
        role: UserRole.child,
        createdAt: DateTime(2026, 12, 11),
      );
      const elderId = 'elder';
      final links = [
        for (final id in ['old-request', 'new-request'])
          AccountLinkRequest(
            id: id,
            elderId: elderId,
            elderName: 'Người cao tuổi',
            elderPhone: '0910000000',
            childId: 'escort',
            childName: 'Người đưa đi khám thử nghiệm',
            childPhone: '0920000000',
            relationship: 'Người thân',
            status: LinkRequestStatus.accepted,
            createdAt: user.createdAt,
          ),
      ];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appointmentRepositoryProvider.overrideWithValue(repository),
            acceptedFamilyLinksProvider.overrideWith(
              (ref, id) => Stream.value(links),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: FamilyCoordinationPage(user: user, elderId: elderId),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> openForm() async {
        await tester.tap(find.text('Thêm lịch'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byType(TextFormField).at(1),
          'Bệnh viện thử nghiệm',
        );
      }

      Future<void> save() async {
        await tester.tap(find.text('Lưu'));
        await tester.pumpAndSettle();
        expect(find.text('Đã thêm lịch khám.'), findsOneWidget);
        await tester.tap(find.text('Xác nhận'));
        await tester.pumpAndSettle();
      }

      await openForm();
      await save();
      final unassigned = repository.created.single;
      expect(unassigned.elderUserId, elderId);
      expect(unassigned.status, AppointmentStatus.unassigned);
      expect(unassigned.assigneeId, isNull);

      await openForm();
      final dropdown = find.byType(DropdownButtonFormField<String>);
      await tester.ensureVisible(dropdown);
      await tester.tap(dropdown);
      await tester.pumpAndSettle();
      final escort = find.text('Người đưa đi khám thử nghiệm').hitTestable();
      expect(escort, findsOneWidget);
      expect(
        find.text('Tôi (Tài khoản thử nghiệm)').hitTestable(),
        findsOneWidget,
      );
      await tester.tap(escort);
      await tester.pumpAndSettle();
      await save();

      final assigned = repository.created.last;
      expect(assigned.status, AppointmentStatus.accepted);
      expect(assigned.assigneeId, 'escort');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('completing an assigned visit opens the prefilled record form', (
    tester,
  ) async {
    const elderId = 'elder';
    final visitTime = DateTime.now().subtract(const Duration(days: 1));
    final user = AppUser(
      id: 'caregiver',
      phoneNumber: '0900000000',
      fullName: 'Người chăm sóc thử nghiệm',
      role: UserRole.caregiver,
      createdAt: visitTime,
    );
    final appointment = MedicalAppointment(
      id: 'appointment',
      elderUserId: elderId,
      title: 'Tái khám',
      hospitalName: 'Bệnh viện thử nghiệm',
      scheduledAt: visitTime,
      status: AppointmentStatus.fromStoredValue('assigned'),
      createdById: 'family',
      assigneeId: user.id,
    );
    final appointments = _Appointments([appointment]);
    final records = _Records();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appointmentRepositoryProvider.overrideWithValue(appointments),
          acceptedFamilyLinksProvider.overrideWith(
            (ref, id) => Stream.value(const []),
          ),
          medicalRecordRepositoryProvider.overrideWithValue(records),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: FamilyCoordinationPage(user: user, elderId: elderId),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Hoàn thành'));
    await tester.pumpAndSettle();
    expect(appointments.completed, [(appointment.id, user.id)]);
    expect(find.text('Thêm hồ sơ khám'), findsOneWidget);
    expect(find.text(appointment.hospitalName), findsWidgets);

    await tester.enterText(find.byType(TextFormField).at(1), 'Tăng huyết áp');
    await tester.tap(find.text('Lưu'));
    await tester.pumpAndSettle();
    expect(records.saved.single.hospitalName, appointment.hospitalName);
    expect(records.saved.single.visitDate, appointment.scheduledAt);
    expect(records.saved.single.elderUserId, elderId);
    expect(tester.takeException(), isNull);
  });
}

final class _Appointments extends Fake implements AppointmentRepository {
  _Appointments([this.items = const []]);

  final List<MedicalAppointment> items;
  final created = <MedicalAppointment>[];
  final completed = <(String, String)>[];

  @override
  Stream<List<MedicalAppointment>> watchAppointments(String elderId) =>
      Stream.value(items);

  @override
  Future<void> createAppointment(MedicalAppointment appointment) async {
    created.add(appointment);
  }

  @override
  Future<void> completeAppointment({
    required String appointmentId,
    required String userId,
  }) async {
    completed.add((appointmentId, userId));
  }
}

final class _Records extends Fake implements MedicalRecordRepository {
  final saved = <MedicalVisit>[];

  @override
  Stream<List<MedicalVisit>> watchVisits(String elderId) => Stream.value(saved);

  @override
  Future<String> createVisit(MedicalVisit visit) async {
    saved.add(visit);
    return 'visit';
  }
}
