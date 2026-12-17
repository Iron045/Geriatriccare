import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geriatriccare/features/medication/data/services/medication_notification_service.dart';
import 'package:geriatriccare/features/medication/domain/entities/medication_intake.dart';
import 'package:geriatriccare/features/medication/domain/entities/pill_schedule.dart';
import 'package:timezone/timezone.dart' as tz;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'schedules a looping alarm and cancels only the resolved dose',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      const notifications = MethodChannel(
        'dexterous.com/flutter/local_notifications',
      );
      const sound = MethodChannel(
        'com.example.geriatriccare/notification_sound',
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final scheduled = <Map<Object?, Object?>>[];
      final cancelled = <Map<Object?, Object?>>[];
      var active = <Map<String, Object?>>[];
      messenger.setMockMethodCallHandler(notifications, (call) async {
        switch (call.method) {
          case 'initialize':
          case 'requestNotificationsPermission':
            return true;
          case 'pendingNotificationRequests':
            return <Object>[];
          case 'getActiveNotifications':
            return active;
          case 'zonedSchedule':
            scheduled.add(call.arguments as Map<Object?, Object?>);
            return null;
          case 'cancel':
            cancelled.add(call.arguments as Map<Object?, Object?>);
            return null;
        }
        return null;
      });
      messenger.setMockMethodCallHandler(
        sound,
        (_) async => 'content://test/voice',
      );
      addTearDown(() {
        messenger.setMockMethodCallHandler(notifications, null);
        messenger.setMockMethodCallHandler(sound, null);
      });

      final service = MedicationNotificationService.instance;
      await service.initialize();
      final now = tz.TZDateTime.now(tz.local);
      final doseTime = tz.TZDateTime(
        tz.local,
        now.year,
        now.month,
        now.day + 1,
        8,
      );
      PillSchedule schedule(String id) => PillSchedule(
        id: id,
        elderUserId: 'elder',
        medicationName: id,
        dosage: '1 viên',
        instruction: '',
        timesInMinutes: const [480],
        startDate: doseTime,
        endDate: doseTime,
      );

      final first = schedule('first');
      final second = schedule('second');
      await service.syncSchedules('elder', [first, second]);
      expect(scheduled, hasLength(2));
      final firstDetails = scheduled.first['platformSpecifics'] as Map;
      expect(firstDetails['additionalFlags'], [4]);
      expect(firstDetails['sound'], 'content://test/voice');
      final action = (firstDetails['actions'] as List).single as Map;
      expect(action['cancelNotification'], true);
      expect(action['title'], 'Tắt chuông');

      final firstId = scheduled.first['id'];
      final firstTag = scheduled.first['payload'];
      final secondId = scheduled.last['id'];
      final secondTag = scheduled.last['payload'];
      final intake = MedicationIntake(
        id: 'intake',
        elderUserId: 'elder',
        scheduleId: 'first',
        scheduledAt: doseTime,
        takenAt: doseTime,
      );
      await service.syncSchedules(
        'elder',
        [first, second],
        todayIntakes: [intake],
      );
      expect(cancelled, [
        {'id': firstId, 'tag': firstTag},
      ]);
      expect(scheduled, hasLength(2));

      active = [
        {'id': secondId, 'tag': secondTag},
        {'id': 0, 'tag': 'sos_alarm:alert'},
      ];
      await service.syncSchedules('elder', [first], todayIntakes: [intake]);
      expect(cancelled.last, {'id': secondId, 'tag': secondTag});
      expect(cancelled, hasLength(2));
      expect(scheduled, hasLength(2));
    },
  );
}
