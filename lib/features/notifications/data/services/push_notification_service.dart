import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'android_sos_alarm.dart';

/// Registers notification tokens for children and caregivers.
///
/// The SOS itself is still delivered through Firestore in the foreground;
/// FCM makes it visible when the app is in the background or terminated.
final class PushNotificationService {
  PushNotificationService._();

  static final PushNotificationService instance = PushNotificationService._();

  static const _webVapidKey = String.fromEnvironment('FCM_WEB_VAPID_KEY');

  final _auth = FirebaseAuth.instance;
  final _firestore = FirebaseFirestore.instance;
  final _messaging = FirebaseMessaging.instance;
  final _sosOpenedController = StreamController<String>.broadcast();

  StreamSubscription<User?>? _authSubscription;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
  _profileSubscription;
  StreamSubscription<String>? _tokenSubscription;
  String? _registeredUserId;
  String? _registeredToken;
  String? _pendingSosAlertId;

  Stream<String> get sosNotificationOpened => _sosOpenedController.stream;

  String? consumePendingSosAlertId() {
    final value = _pendingSosAlertId;
    _pendingSosAlertId = null;
    return value;
  }

  Future<void> initialize() async {
    if (!kIsWeb) {
      const channel = AndroidNotificationChannel(
        'sos_emergency',
        'Cảnh báo SOS khẩn cấp',
        description: 'Thông báo khẩn cấp khi người cao tuổi bấm SOS',
        importance: Importance.max,
        playSound: true,
        enableVibration: true,
      );
      await FlutterLocalNotificationsPlugin()
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.createNotificationChannel(channel);
      const appointmentChannel = AndroidNotificationChannel(
        'appointment_updates',
        'Lịch khám gia đình',
        description: 'Thông báo phân công người đưa đi khám',
        importance: Importance.high,
        playSound: true,
        enableVibration: true,
      );
      await FlutterLocalNotificationsPlugin()
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.createNotificationChannel(appointmentChannel);
    }
    await _authSubscription?.cancel();
    _authSubscription = _auth.authStateChanges().listen(_handleAuthChanged);
    FirebaseMessaging.onMessageOpenedApp.listen(_handleOpenedMessage);
    FirebaseMessaging.onMessage.listen(
      (message) => AndroidSosAlarm.handleMessage(message, background: false),
    );
    final initialMessage = await _messaging.getInitialMessage();
    if (initialMessage != null) _handleOpenedMessage(initialMessage);
  }

  void _handleOpenedMessage(RemoteMessage message) {
    if (message.data['type'] != 'sos') return;
    final alertId = message.data['alertId'];
    if (alertId is! String || alertId.isEmpty) return;
    _pendingSosAlertId = alertId;
    _sosOpenedController.add(alertId);
  }

  Future<void> _handleAuthChanged(User? user) async {
    await _profileSubscription?.cancel();
    _profileSubscription = null;
    if (user == null) {
      await _removePreviousToken(invalidateDeviceToken: true);
      return;
    }

    _profileSubscription = _firestore
        .collection('users')
        .doc(user.uid)
        .snapshots()
        .listen((profile) async {
          final role = profile.data()?['role'];
          if (role == 'child' || role == 'caregiver') {
            await _activateForChild(user.uid, loopSos: role == 'child');
          } else {
            await _removePreviousToken(invalidateDeviceToken: true);
          }
        });
  }

  Future<void> _activateForChild(String userId, {required bool loopSos}) async {
    if (_registeredUserId == userId && _registeredToken != null) return;

    final settings = await _messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    if (settings.authorizationStatus == AuthorizationStatus.denied) return;

    if (kIsWeb && _webVapidKey.isEmpty) {
      debugPrint(
        'FCM Web chưa đăng ký: hãy truyền '
        '--dart-define=FCM_WEB_VAPID_KEY=<PUBLIC_VAPID_KEY>.',
      );
      return;
    }

    final token = await _messaging.getToken(
      vapidKey: kIsWeb ? _webVapidKey : null,
    );
    if (token == null || token.isEmpty) return;
    await _saveToken(userId, token, loopSos: loopSos);
    if (_auth.currentUser?.uid != userId) return;

    await _tokenSubscription?.cancel();
    if (_auth.currentUser?.uid != userId) return;
    _tokenSubscription = _messaging.onTokenRefresh.listen((newToken) async {
      try {
        await _saveToken(userId, newToken, loopSos: loopSos);
      } on FirebaseException catch (error) {
        debugPrint('FCM token refresh failed: ${error.code}');
      }
    });
  }

  Future<void> _saveToken(
    String userId,
    String token, {
    required bool loopSos,
  }) async {
    if (_auth.currentUser?.uid != userId) return;
    final previousToken = _registeredToken;
    final tokenId = base64Url.encode(utf8.encode(token)).replaceAll('=', '');
    await _firestore.collection('fcm_tokens').doc(tokenId).set({
      'userId': userId,
      'token': token,
      'platform': kIsWeb ? 'web' : defaultTargetPlatform.name,
      'sosLoop': AndroidSosAlarm.supported && loopSos,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    if (_auth.currentUser?.uid != userId) return;
    _registeredUserId = userId;
    _registeredToken = token;
    if (previousToken != null && previousToken != token) {
      await _deleteTokenRecord(previousToken);
    }
  }

  Future<void> _removePreviousToken({
    bool invalidateDeviceToken = false,
  }) async {
    await _tokenSubscription?.cancel();
    _tokenSubscription = null;
    final token = _registeredToken;
    if (token != null) {
      await _deleteTokenRecord(token);
    }
    if (invalidateDeviceToken) {
      try {
        await _messaging.deleteToken();
      } on FirebaseException {
        // Token invalidation will be retried when the next session changes.
      }
    }
    _registeredUserId = null;
    _registeredToken = null;
  }

  Future<void> _deleteTokenRecord(String token) async {
    final tokenId = base64Url.encode(utf8.encode(token)).replaceAll('=', '');
    try {
      await _firestore.collection('fcm_tokens').doc(tokenId).delete();
    } on FirebaseException catch (error) {
      debugPrint('FCM token record removal failed: ${error.code}');
    }
  }
}
