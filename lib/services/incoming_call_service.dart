import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../repositories/user_repository.dart';
import '../repositories/call_repository.dart';
import '../main.dart' show rootNavigatorKey, scaffoldMessengerKey;

class IncomingCallService {
  IncomingCallService._();
  static final IncomingCallService instance = IncomingCallService._();

  final _db = FirebaseFirestore.instance;

  StreamSubscription? _fireSub;
  String _uid = '';
  bool _initialized = false;
  bool _notificationsReady = false;

  String _lastShownCallId = '';

  final FlutterLocalNotificationsPlugin _ln = FlutterLocalNotificationsPlugin();
  static const String _channelId = 'calls';
  static const String _channelName = 'Incoming Calls';

  Future<void> bootstrap() async {
    if (_initialized) return;
    _initialized = true;

    await _initLocalNotifications();

    FirebaseMessaging.onMessageOpenedApp.listen(_handleFcmTap);

    // Foreground toast only; the full-screen UI will be shown locally below.
    FirebaseMessaging.onMessage.listen((msg) {
      final data = msg.data;
      if ((data['kind'] ?? data['type']) == 'call_invite') {
        final title = msg.notification?.title ?? 'Incoming call';
        final body = msg.notification?.body ?? '';
        scaffoldMessengerKey.currentState?.showSnackBar(
          SnackBar(content: Text('$title${body.isNotEmpty ? ': $body' : ''}')),
        );
      }
    });

    final initial = await FirebaseMessaging.instance.getInitialMessage();
    if (initial != null) _handleFcmTap(initial);

    _startOrRetryWatch();
  }

  Future<void> _initLocalNotifications() async {
    if (_notificationsReady) return;

    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    const iosSettings = DarwinInitializationSettings();

    await _ln.initialize(
      const InitializationSettings(android: androidSettings, iOS: iosSettings),
      onDidReceiveNotificationResponse: _onNotificationResponse,
      onDidReceiveBackgroundNotificationResponse: notificationTapBackground,
    );

    if (Platform.isAndroid) {
      final channel = const AndroidNotificationChannel(
        _channelId,
        _channelName,
        description: 'High-importance notifications for incoming calls.',
        importance: Importance.max,
        playSound: true,
        enableVibration: true,
        showBadge: false,
      );
      final androidPlugin =
      _ln.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      await androidPlugin?.createNotificationChannel(channel);
    }

    _notificationsReady = true;
  }

  /// Foreground Firestore watcher for ringing calls to me.
  Future<void> _startOrRetryWatch() async {
    try {
      final me = await UserRepository.instance.currentUser;
      final uid = me?.uid ?? '';
      if (uid.isEmpty) {
        Future.delayed(const Duration(seconds: 3), _startOrRetryWatch);
        return;
      }
      if (_uid == uid && _fireSub != null) return;

      _uid = uid;
      await _fireSub?.cancel();
      _fireSub = _db
          .collection('calls')
          .where('calleeId', isEqualTo: uid)
          .where('status', isEqualTo: 'ringing')
          .snapshots()
          .listen(_onIncomingSnapshot, onError: (_) {});
    } catch (_) {
      Future.delayed(const Duration(seconds: 3), _startOrRetryWatch);
    }
  }

  void _onIncomingSnapshot(QuerySnapshot<Map<String, dynamic>> snap) {
    if (snap.docs.isEmpty) return;

    final doc = snap.docs.first;
    final m = doc.data();
    final callId = doc.id;

    if (_lastShownCallId == callId) return;
    _lastShownCallId = callId;

    final callerId = (m['callerId'] ?? '') as String;
    final threadId = (m['threadId'] ?? '') as String;
    final type = (m['type'] ?? 'voice') as String;
    final ttlSec = (m['ttlSec'] as num?)?.toInt() ?? 45;
    final callerName =
        (m['callerName'] as String?) ?? (m['callerDisplayName'] as String?) ?? 'Incoming call';

    // 👉 Immediately show full-screen UI on top (WhatsApp-style)
    _showIncomingCallUI(
      callId: callId,
      threadId: threadId,
      callerId: callerId,
      callerName: callerName,
      type: type,
      ttlSec: ttlSec,
    );

    // Also post a **full-screen** notification with actions (Android).
    _showFullScreenNotification(
      callId: callId,
      title: callerName,
      body: type == 'video' ? 'Video call' : 'Voice call',
      type: type,
      threadId: threadId,
      callerId: callerId,
      ttlSec: ttlSec,
    );
  }

  Future<void> _showFullScreenNotification({
    required String callId,
    required String title,
    required String body,
    required String type,
    required String threadId,
    required String callerId,
    required int ttlSec,
  }) async {
    if (!_notificationsReady || !Platform.isAndroid) return;

    final payload = jsonEncode({
      'callId': callId,
      'threadId': threadId,
      'callerId': callerId,
      'callerName': title,
      'type': type,
      'ttlSec': ttlSec,
    });

    final android = AndroidNotificationDetails(
      _channelId,
      _channelName,
      category: AndroidNotificationCategory.call, // 👈 mark as CALL
      priority: Priority.max,
      importance: Importance.max,
      fullScreenIntent: true,                     // 👈 pop over everything
      visibility: NotificationVisibility.public,
      ongoing: true,
      autoCancel: false,
      ticker: 'Incoming call',
      actions: <AndroidNotificationAction>[
        AndroidNotificationAction(
          'ACCEPT_CALL',
          'Accept',
          showsUserInterface: true,
          titleColor: const Color(0xFF00C853),
        ),
        AndroidNotificationAction(
          'DECLINE_CALL',
          'Decline',
          showsUserInterface: true,
          titleColor: const Color(0xFFFF5252),
        ),
      ],
    );

    const ios = DarwinNotificationDetails(); // iOS won’t be full-screen without CallKit.

    await _ln.show(
      // unique id (stable per call)
      callId.hashCode & 0x7fffffff,
      title,
      body,
      NotificationDetails(android: android, iOS: ios),
      payload: payload,
    );
  }

  // Notification tap / action handler
  void _onNotificationResponse(NotificationResponse r) async {
    final payload = r.payload ?? '{}';
    Map<String, dynamic> data;
    try {
      data = jsonDecode(payload) as Map<String, dynamic>;
    } catch (_) {
      data = {};
    }

    final callId = (data['callId'] ?? '').toString();
    final threadId = (data['threadId'] ?? '').toString();
    final callerId = (data['callerId'] ?? '').toString();
    final callerName = (data['callerName'] ?? 'Incoming call').toString();
    final type = (data['type'] ?? 'voice').toString();
    final ttlSec = (data['ttlSec'] as int?) ?? 45;

    // If user tapped Accept/Decline buttons, act immediately
    if (r.actionId == 'ACCEPT_CALL' && callId.isNotEmpty) {
      await CallRepository.instance.acceptCall(callId);
      _navigateToCall(type, callId, threadId, callerId, callerName);
      return;
    }
    if (r.actionId == 'DECLINE_CALL' && callId.isNotEmpty) {
      await CallRepository.instance.declineCall(callId);
      return;
    }

    // Otherwise, just open the incoming screen
    if (callId.isNotEmpty) {
      _showIncomingCallUI(
        callId: callId,
        threadId: threadId,
        callerId: callerId,
        callerName: callerName,
        type: type,
        ttlSec: ttlSec,
      );
    }
  }

  // Needed when the app is background/terminated and user taps the FCM
  void _handleFcmTap(RemoteMessage msg) {
    final data = msg.data;
    if ((data['kind'] ?? data['type']) != 'call_invite') return;

    final callId = (data['callId'] ?? '').toString();
    if (callId.isEmpty) return;

    CallRepository.instance.fetchCall(callId).then((snap) {
      final m = snap.data();
      if (m == null) return;
      if ((m['status'] as String?) != 'ringing') return;

      final callerId = (m['callerId'] ?? '') as String;
      final threadId = (m['threadId'] ?? '') as String;
      final type = (m['type'] ?? 'voice') as String;
      final ttlSec = (m['ttlSec'] as num?)?.toInt() ?? 45;
      final callerName =
          (m['callerName'] as String?) ?? (m['callerDisplayName'] as String?) ?? 'Incoming call';

      _showIncomingCallUI(
        callId: callId,
        threadId: threadId,
        callerId: callerId,
        callerName: callerName,
        type: type,
        ttlSec: ttlSec,
      );
    }).catchError((_) {});
  }

  void _showIncomingCallUI({
    required String callId,
    required String threadId,
    required String callerId,
    required String callerName,
    required String type,
    required int ttlSec,
  }) {
    final nav = rootNavigatorKey.currentState;
    if (nav == null) return;

    nav.pushNamed(
      '/incoming-call',
      arguments: {
        'callId': callId,
        'threadId': threadId,
        'callerId': callerId,
        'callerName': callerName,
        'type': type,
        'ttlSec': ttlSec,
      },
    );
  }

  void _navigateToCall(
      String type,
      String callId,
      String threadId,
      String otherUid,
      String name,
      ) {
    final nav = rootNavigatorKey.currentState;
    if (nav == null) return;
    nav.pushNamedAndRemoveUntil(
      type == 'video' ? '/video-call' : '/voice-call',
          (r) => r.settings.name != '/incoming-call',
      arguments: {
        'callId': callId,
        'threadId': threadId,
        'otherUid': otherUid,
        'name': name,
      },
    );
  }

  Future<void> dispose() async {
    await _fireSub?.cancel();
    _fireSub = null;
  }
}

// Background tap handler (Android)
@pragma('vm:entry-point')
void notificationTapBackground(NotificationResponse r) {
  // Keep minimal; complex work when app is resumed.
}
