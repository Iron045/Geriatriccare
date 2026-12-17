import 'package:flutter_test/flutter_test.dart';
import 'package:geriatriccare/features/appointments/domain/appointment_validation.dart';
import 'package:geriatriccare/features/appointments/domain/entities/medical_appointment.dart';
import 'package:geriatriccare/features/medical_records/domain/entities/medical_visit.dart';
import 'package:geriatriccare/features/medical_records/domain/medical_record_validation.dart';
import 'package:geriatriccare/features/medication/domain/entities/pill_schedule.dart';
import 'package:geriatriccare/features/medication/domain/entities/scheduled_medication_dose.dart';
import 'package:geriatriccare/features/medication/domain/medication_validation.dart';

void main() {
  final now = DateTime(2026, 11, 16, 10);
  MedicalAppointment appointment({
    DateTime? at,
    String? assignee,
    AppointmentStatus status = AppointmentStatus.unassigned,
  }) => MedicalAppointment(
    id: 'a',
    elderUserId: 'elder',
    title: 'Khám định kỳ',
    hospitalName: 'Bệnh viện',
    scheduledAt: at ?? now.add(const Duration(days: 1)),
    status: status,
    createdById: 'carer',
    assigneeId: assignee,
    assigneeName: assignee == null ? null : 'Người chăm sóc',
  );
  PillSchedule medication({
    List<int> times = const [480],
    String dosage = '1 viên',
    DateTime? start,
    DateTime? end,
    bool active = true,
  }) => PillSchedule(
    id: 'm',
    elderUserId: 'elder',
    medicationName: 'Thuốc',
    dosage: dosage,
    instruction: 'Uống sau ăn',
    timesInMinutes: times,
    startDate: start ?? now,
    endDate: end,
    isActive: active,
  );

  test(
    'appointments can be created without an assignee or with a linked assignee',
    () {
      expect(() => validateNewAppointment(appointment(), now), returnsNormally);
      expect(
        () => validateNewAppointment(
          appointment(assignee: 'carer', status: AppointmentStatus.accepted),
          now,
        ),
        returnsNormally,
      );
      expect(
        () => validateNewAppointment(
          appointment(status: AppointmentStatus.accepted),
          now,
        ),
        throwsArgumentError,
      );
    },
  );
  test('appointment creation rejects past and beyond ten-year dates', () {
    for (final date in [
      now,
      now.subtract(const Duration(seconds: 1)),
      DateTime(2037, 1, 1),
    ]) {
      expect(
        () => validateNewAppointment(appointment(at: date), now),
        throwsArgumentError,
      );
    }
  });
  test('legacy assigned appointments use the current accepted status', () {
    expect(
      AppointmentStatus.fromStoredValue('assigned'),
      AppointmentStatus.accepted,
    );
    expect(
      AppointmentStatus.fromStoredValue('completed'),
      AppointmentStatus.completed,
    );
  });
  test(
    'only current assignee can release or complete, and only after appointment time',
    () {
      void change(
        AppointmentStatus status,
        AppointmentStatus target,
        String actor,
        DateTime at,
      ) => validateAppointmentTransition(
        status: status,
        target: target,
        assigneeId: 'carer',
        userId: actor,
        scheduledAt: at,
        now: now,
      );
      expect(
        () => change(
          AppointmentStatus.accepted,
          AppointmentStatus.unassigned,
          'other',
          now,
        ),
        throwsStateError,
      );
      expect(
        () => change(
          AppointmentStatus.completed,
          AppointmentStatus.completed,
          'carer',
          now,
        ),
        throwsStateError,
      );
      expect(
        () => change(
          AppointmentStatus.accepted,
          AppointmentStatus.completed,
          'carer',
          now.add(const Duration(seconds: 1)),
        ),
        throwsStateError,
      );
      expect(
        () => change(
          AppointmentStatus.accepted,
          AppointmentStatus.completed,
          'carer',
          now,
        ),
        returnsNormally,
      );
      expect(
        () => change(
          AppointmentStatus.accepted,
          AppointmentStatus.unassigned,
          'carer',
          now,
        ),
        returnsNormally,
      );
    },
  );
  test('a second caregiver cannot accept an already claimed appointment', () {
    expect(
      () => validateAppointmentTransition(
        status: AppointmentStatus.accepted,
        target: AppointmentStatus.accepted,
        assigneeId: 'carer',
        userId: 'other',
        scheduledAt: now,
        now: now,
      ),
      throwsStateError,
    );
  });
  test(
    'each medication schedule requires exactly one valid time and a dose from 1 to 20',
    () {
      for (final times in [
        <int>[],
        [480, 960],
        [-1],
        [1440],
      ]) {
        expect(
          () => validateMedicationSchedule(medication(times: times), now),
          throwsArgumentError,
        );
      }
      for (final amount in ['0 viên', '21 viên', 'abc']) {
        expect(
          () => validateMedicationSchedule(medication(dosage: amount), now),
          throwsArgumentError,
        );
      }
      expect(
        () => validateMedicationSchedule(
          medication(dosage: '20 viên', times: [1439]),
          now,
        ),
        returnsNormally,
      );
    },
  );
  test(
    'new medication schedules reject past start dates and reversed dates',
    () {
      final past = now.subtract(const Duration(days: 3));
      expect(
        () => validateMedicationSchedule(medication(start: past), now),
        throwsArgumentError,
      );
      expect(
        () => validateMedicationSchedule(medication(end: past), now),
        throwsArgumentError,
      );
    },
  );
  test('stopped and ended medication schedules produce no reminders/doses', () {
    expect(
      buildMedicationDosesForDay([medication(active: false)], now),
      isEmpty,
    );
    expect(
      buildMedicationDosesForDay([
        medication(
          start: now.subtract(const Duration(days: 5)),
          end: now.subtract(const Duration(days: 1)),
        ),
      ], now),
      isEmpty,
    );
  });
  test('medical visits accept today but reject a future calendar day', () {
    MedicalVisit visit(DateTime date) => MedicalVisit(
      id: '',
      elderUserId: 'elder',
      visitDate: date,
      hospitalName: 'Bệnh viện',
      diagnosis: 'Chẩn đoán',
      createdById: 'carer',
    );
    expect(
      () => validateMedicalVisit(visit(DateTime(2026, 11, 16, 23)), now),
      returnsNormally,
    );
    expect(
      () => validateMedicalVisit(visit(DateTime(2026, 11, 17)), now),
      throwsArgumentError,
    );
  });
  test('document size is strictly below 15 MB and type/name must be valid', () {
    expect(
      () => validateMedicalDocument(
        'a.pdf',
        'application/pdf',
        maxMedicalDocumentBytes - 1,
      ),
      returnsNormally,
    );
    for (final length in [
      0,
      maxMedicalDocumentBytes,
      maxMedicalDocumentBytes + 1,
    ]) {
      expect(
        () => validateMedicalDocument('a.pdf', 'application/pdf', length),
        throwsArgumentError,
      );
    }
    expect(
      () => validateMedicalDocument(' ', 'image/png', 1),
      throwsArgumentError,
    );
    expect(
      () => validateMedicalDocument('a.txt', 'text/plain', 1),
      throwsArgumentError,
    );
  });
}
