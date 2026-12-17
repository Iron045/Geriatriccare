import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../../../voice_reminder/data/services/local_notification_sound_service.dart';
import '../../domain/entities/medication_intake.dart';
import '../../domain/entities/pill_schedule.dart';

final class MedicationNotificationService {
  MedicationNotificationService._();

  static final instance = MedicationNotificationService._();

  static const _defaultChannelId = 'medication_reminders';
  static const _payloadPrefix = 'medication:';
  static const _alarmTagPrefix = '${_payloadPrefix}alarm:';
  // Android Notification.FLAG_INSISTENT repeats the notification sound.
  static const _repeatSound = 4;
  static const _horizonDays = 30;

  final FlutterLocalNotificationsPlugin _notifications =
      FlutterLocalNotificationsPlugin();
  final StreamController<String> _openedController =
      StreamController<String>.broadcast();
  Future<void> _scheduleWork = Future.value();
  bool _initialized = false;
  bool _permissionRequested = false;
  bool _pendingOpen = false;
  String? _lastFingerprint;
  String? _lastElderId;
  List<PillSchedule> _lastSchedules = const [];
  List<MedicationIntake> _lastTodayIntakes = const [];

  Stream<String> get reminderOpened => _openedController.stream;

  bool consumePendingOpen() {
    final value = _pendingOpen;
    _pendingOpen = false;
    return value;
  }

  Future<void> initialize() async {
    if (_initialized || kIsWeb) return;
    tz_data.initializeTimeZones();
    try {
      final zone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(zone.identifier));
    } catch (_) {
      tz.setLocalLocation(tz.getLocation('Asia/Ho_Chi_Minh'));
    }

    await _notifications.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_medication_notification'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload;
        if (payload?.startsWith(_payloadPrefix) != true) return;
        _pendingOpen = true;
        _openedController.add(payload!);
      },
    );
    final launchDetails = await _notifications
        .getNotificationAppLaunchDetails();
    if (launchDetails?.didNotificationLaunchApp == true &&
        launchDetails?.notificationResponse?.payload?.startsWith(
              _payloadPrefix,
            ) ==
            true) {
      _pendingOpen = true;
    }
    _initialized = true;
  }

  Future<void> _requestPermission() async {
    if (_permissionRequested) return;
    await _notifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.requestNotificationsPermission();
    await _notifications
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >()
        ?.requestPermissions(alert: true, badge: true, sound: true);
    _permissionRequested = true;
  }

  Future<void> syncSchedules(
    String elderId,
    List<PillSchedule> schedules, {
    List<MedicationIntake> todayIntakes = const [],
  }) => _enqueue(() => _syncSchedules(elderId, schedules, todayIntakes));

  Future<void> _syncSchedules(
    String elderId,
    List<PillSchedule> schedules,
    List<MedicationIntake> todayIntakes,
  ) async {
    if (kIsWeb) return;
    await initialize();
    await _requestPermission();
    final soundUri = await LocalNotificationSoundService.instance
        .getSelectedSoundUri();
    final now = tz.TZDateTime.now(tz.local);
    final today = tz.TZDateTime(tz.local, now.year, now.month, now.day);
    final confirmedAlarms = _confirmedAlarms(elderId, todayIntakes);
    final fingerprint = '${_fingerprint(elderId, schedules)}|$soundUri|$today';
    if (_lastFingerprint == fingerprint) {
      final previous = _confirmedAlarms(elderId, _lastTodayIntakes);
      for (final alarm in confirmedAlarms.difference(previous)) {
        await _notifications.cancel(id: alarm.id, tag: alarm.tag);
      }
      _lastTodayIntakes = List.unmodifiable(todayIntakes);
      return;
    }
    _lastFingerprint = null;
    _lastElderId = elderId;
    _lastSchedules = List.unmodifiable(schedules);
    _lastTodayIntakes = List.unmodifiable(todayIntakes);

    await _cancelPendingReminders();
    final activeSchedules = schedules.where((item) => item.isActive);
    final activeTags = {
      for (final schedule in activeSchedules) _alarmTag(elderId, schedule.id),
    };
    await _cancelActiveAlarms(activeTags, confirmedAlarms);

    final horizon = today.add(const Duration(days: _horizonDays));
    for (final schedule in activeSchedules) {
      final tag = _alarmTag(elderId, schedule.id);
      for (
        var day = today;
        day.isBefore(horizon);
        day = day.add(const Duration(days: 1))
      ) {
        if (!_isScheduleActiveOn(schedule, day)) continue;
        for (final minuteOfDay in schedule.timesInMinutes) {
          final scheduledDate = tz.TZDateTime(
            tz.local,
            day.year,
            day.month,
            day.day,
            minuteOfDay ~/ 60,
            minuteOfDay % 60,
          );
          if (!scheduledDate.isAfter(now)) continue;
          final id = _notificationId(schedule.id, scheduledDate);
          if (confirmedAlarms.contains((id: id, tag: tag))) continue;
          final channelId = soundUri == null
              ? _defaultChannelId
              : 'medication_voice_${_stableHash(soundUri)}';
          await _notifications.zonedSchedule(
            id: id,
            title: 'Đã đến giờ uống thuốc',
            body:
                '${schedule.dosage} ${schedule.medicationName}. ${schedule.instruction}',
            scheduledDate: scheduledDate,
            notificationDetails: NotificationDetails(
              android: AndroidNotificationDetails(
                channelId,
                'Nhắc uống thuốc',
                channelDescription: 'Thông báo khi đến giờ uống thuốc',
                importance: Importance.max,
                priority: Priority.high,
                playSound: true,
                sound: soundUri == null
                    ? null
                    : UriAndroidNotificationSound(soundUri),
                enableVibration: true,
                category: AndroidNotificationCategory.reminder,
                tag: tag,
                additionalFlags: Int32List.fromList([_repeatSound]),
                actions: const [
                  AndroidNotificationAction('mute_medication', 'Tắt chuông'),
                ],
              ),
              iOS: DarwinNotificationDetails(
                presentAlert: true,
                presentBadge: true,
                presentSound: true,
              ),
            ),
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
            payload: tag,
          );
        }
      }
    }
    _lastFingerprint = fingerprint;
  }

  Future<void> rescheduleWithSelectedSound() => _enqueue(() async {
    final elderId = _lastElderId;
    if (elderId == null) return;
    _lastFingerprint = null;
    await _syncSchedules(elderId, _lastSchedules, _lastTodayIntakes);
  });

  Future<void> clearSchedules() => _enqueue(() async {
    if (kIsWeb) return;
    await initialize();
    _lastElderId = null;
    _lastSchedules = const [];
    _lastTodayIntakes = const [];
    _lastFingerprint = null;
    _pendingOpen = false;
    await _cancelPendingReminders();
    await _cancelActiveAlarms(const {}, const {});
  });

  Future<void> _cancelPendingReminders() async {
    final pending = await _notifications.pendingNotificationRequests();
    for (final notification in pending) {
      final payload = notification.payload;
      if (payload == null || !payload.startsWith(_payloadPrefix)) continue;
      await _notifications.cancel(
        id: notification.id,
        tag: payload.startsWith(_alarmTagPrefix) ? payload : null,
      );
    }
  }

  Future<void> _cancelActiveAlarms(
    Set<String> activeTags,
    Set<({int id, String tag})> confirmedAlarms,
  ) async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    for (final notification in await _notifications.getActiveNotifications()) {
      final tag = notification.tag;
      final id = notification.id;
      if (tag == null || id == null || !tag.startsWith(_alarmTagPrefix)) {
        continue;
      }
      if (!activeTags.contains(tag) ||
          confirmedAlarms.contains((id: id, tag: tag))) {
        await _notifications.cancel(id: id, tag: tag);
      }
    }
  }

  Future<void> _enqueue(Future<void> Function() action) {
    final operation = _scheduleWork.then((_) => action());
    _scheduleWork = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return operation;
  }

  bool _isScheduleActiveOn(PillSchedule schedule, DateTime day) {
    final start = DateTime(
      schedule.startDate.year,
      schedule.startDate.month,
      schedule.startDate.day,
    );
    final value = DateTime(day.year, day.month, day.day);
    if (value.isBefore(start)) return false;
    final endDate = schedule.endDate;
    if (endDate == null) return true;
    final end = DateTime(endDate.year, endDate.month, endDate.day);
    return !value.isAfter(end);
  }

  String _fingerprint(String elderId, List<PillSchedule> schedules) {
    final items = schedules.toList()..sort((a, b) => a.id.compareTo(b.id));
    return '$elderId|${items.map((item) => '${item.id}:${item.medicationName}:${item.dosage}:${item.instruction}:${item.timesInMinutes.join(',')}:${item.startDate.millisecondsSinceEpoch}:${item.endDate?.millisecondsSinceEpoch}:${item.isActive}').join('|')}';
  }

  String _alarmTag(String elderId, String scheduleId) =>
      '$_alarmTagPrefix${Uri.encodeComponent(elderId)}:${Uri.encodeComponent(scheduleId)}';

  Set<({int id, String tag})> _confirmedAlarms(
    String elderId,
    List<MedicationIntake> intakes,
  ) => {
    for (final intake in intakes)
      if (intake.elderUserId == elderId)
        (
          id: _notificationId(intake.scheduleId, intake.scheduledAt),
          tag: _alarmTag(elderId, intake.scheduleId),
        ),
  };

  int _notificationId(String scheduleId, DateTime day) {
    var hash = 0x811c9dc5;
    final minuteOfDay = day.hour * 60 + day.minute;
    final value =
        '$scheduleId:${day.year}-${day.month}-${day.day}:$minuteOfDay';
    for (final unit in value.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return hash;
  }

  int _stableHash(String value) {
    var hash = 0x811c9dc5;
    for (final unit in value.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return hash;
  }
}
