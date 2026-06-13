import 'dart:io' show Platform;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

class FcmTokenService {
  /// Writes the device's FCM token directly on the user document:
  /// users/{emailLower} with fields:
  ///   fcmToken, fcmPlatform, fcmUpdatedAt, fcmTokens (history array)
  static Future<void> syncForUserFlat({required String emailLower}) async {
    final messaging = FirebaseMessaging.instance;

    // iOS/macOS prompt (Android ignores)
    await messaging.requestPermission();

    final token = await messaging.getToken();
    if (token == null) return;

    final userRef = FirebaseFirestore.instance.collection('users').doc(emailLower);

    // Merge the token into the user doc (no subcollection)
    await userRef.set({
      'fcmToken': token,
      'fcmPlatform': Platform.operatingSystem,
      'fcmUpdatedAt': FieldValue.serverTimestamp(),
      // Optional history of tokens this device has had:
      'fcmTokens': FieldValue.arrayUnion([token]),
    }, SetOptions(merge: true));

    // Keep it fresh when Firebase rotates the token
    messaging.onTokenRefresh.listen((newToken) async {
      await userRef.set({
        'fcmToken': newToken,
        'fcmPlatform': Platform.operatingSystem,
        'fcmUpdatedAt': FieldValue.serverTimestamp(),
        'fcmTokens': FieldValue.arrayUnion([newToken]),
      }, SetOptions(merge: true));
    });
  }
}
