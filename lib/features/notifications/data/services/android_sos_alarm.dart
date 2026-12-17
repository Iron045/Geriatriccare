import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

abstract final class AndroidSosAlarm {
  static const _channel = 'sos_looping_alarm';
  static const _sound = RawResourceAndroidNotificationSound('sos_alarm');
  static const _notificationId = 0;
  // Android Notification.FLAG_INSISTENT.
  static const _repeatSound = 4;

  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<void> handleMessage(
    RemoteMessage message, {
    required bool background,
  }) async {
    if (!supported) return;
    final data = message.data;
    final alertId = data['alertId'];
    if (alertId is! String || alertId.isEmpty) return;
    final tag = 'sos_alarm:$alertId';
    final notifications = FlutterLocalNotificationsPlugin();
    if (data['type'] == 'sos_alarm_stop') {
      await notifications.cancel(id: _notificationId, tag: tag);
      return;
    }
    if (!background || data['type'] != 'sos' || message.notification != null) {
      return;
    }
    // Reject delayed pushes for an alert which has already been handled.
    final alert = await FirebaseFirestore.instance
        .collection('sos_alerts')
        .doc(alertId)
        .get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 8));
    if (alert.data()?['status'] != 'active') return;
    await notifications.show(
      id: _notificationId,
      title: data['title'] as String?,
      body: data['body'] as String?,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _channel,
          'Chuông cảnh báo SOS',
          icon: 'ic_medication_notification',
          importance: Importance.max,
          priority: Priority.max,
          category: AndroidNotificationCategory.alarm,
          audioAttributesUsage: AudioAttributesUsage.alarm,
          sound: _sound,
          ongoing: true,
          tag: tag,
          additionalFlags: Int32List.fromList([_repeatSound]),
        ),
      ),
    );
  }
}
