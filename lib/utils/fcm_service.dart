import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class FcmService {
  static const String _pushEndpoint =
      'https://jr-warrior-push-api.vercel.app/api/send-notification';

  static const String _webVapidKey =
      'BM9Seg7R04574YT2yFjZr2402sIr9qOanLeRkwZjidYybk1wwRxGv2VtmRoH8Bjej3D_bH51YzSxKK11QBgSvVQ';

  static StreamSubscription<String>? _tokenRefreshSub;
  static String? _registeredUid;

  /// Requests notification permission, saves the device/browser token to Firestore,
  /// and subscribes mobile devices to the 'announcements' topic.
  static Future<void> registerDeviceToken() async {
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) return;

      if (_registeredUid == uid && _tokenRefreshSub != null) {
        return;
      }

      final messaging = FirebaseMessaging.instance;
      final settings = await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );

      if (settings.authorizationStatus != AuthorizationStatus.authorized &&
          settings.authorizationStatus != AuthorizationStatus.provisional) {
        return;
      }

      final token = await messaging.getToken(
        vapidKey: kIsWeb ? _webVapidKey : null,
      );

      if (token != null && token.isNotEmpty) {
        await _saveTokenToUser(uid, token);
      }

      if (!kIsWeb) {
        await FirebaseMessaging.instance.subscribeToTopic('announcements');
      }

      await _tokenRefreshSub?.cancel();
      _registeredUid = uid;
      _tokenRefreshSub = messaging.onTokenRefresh.listen((newToken) async {
        final activeUid = FirebaseAuth.instance.currentUser?.uid;
        if (activeUid != null && newToken.isNotEmpty) {
          await _saveTokenToUser(activeUid, newToken);
        }
      });
    } catch (e) {
      debugPrint('Error registering FCM token: $e');
    }
  }

  static Future<void> _saveTokenToUser(String uid, String token) async {
    await FirebaseFirestore.instance.collection('users').doc(uid).set({
      'fcmToken': token,
      'fcmTokens': FieldValue.arrayUnion([token]),
    }, SetOptions(merge: true));
  }

  /// Internal helper that posts notification payloads to your Vercel backend
  static Future<bool> _sendViaVercel({
    required String title,
    required String body,
    String? token,
    List<String>? tokens,
    String? topic,
    String? targetRole,
    String? targetUserId,
    Map<String, String>? data,
  }) async {
    try {
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      if (idToken == null) {
        debugPrint('Cannot send push notification: user not authenticated.');
        return false;
      }

      final response = await http.post(
        Uri.parse(_pushEndpoint),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $idToken',
        },
        body: jsonEncode({
          'title': title,
          'body': body,
          if (token != null && token.trim().isNotEmpty) 'token': token.trim(),
          if (tokens != null && tokens.isNotEmpty) 'tokens': tokens,
          if (topic != null) 'topic': topic,
          if (targetRole != null) 'targetRole': targetRole,
          if (targetUserId != null && targetUserId.trim().isNotEmpty)
            'targetUserId': targetUserId.trim(),
          if (data != null) 'data': data,
        }),
      );

      debugPrint('Vercel push response (${response.statusCode}): ${response.body}');
      return response.statusCode == 200;
    } catch (e) {
      debugPrint('Error calling Vercel push endpoint: $e');
      return false;
    }
  }

  /// Broadcasts to mobile topic subscribers AND all parent tokens fetched via Vercel Admin SDK
  static Future<bool> sendAnnouncementNotification({
    required String title,
    required String body,
    required String announcementId,
  }) async {
    return _sendViaVercel(
      title: title,
      body: body,
      topic: 'announcements',
      targetRole: 'parent',
      data: {
        'click_action': 'FLUTTER_NOTIFICATION_CLICK',
        'type': 'announcement',
        'announcementId': announcementId,
      },
    );
  }

  /// Sends a direct push notification to a parent's devices when a fee challan is issued
  static Future<bool> sendFeeChallanNotification({
    required String parentFcmToken,
    required String childName,
    String? parentId,
  }) async {
    if (parentFcmToken.trim().isEmpty &&
        (parentId == null || parentId.trim().isEmpty)) {
      debugPrint('Fee challan push skipped: missing parentFcmToken and parentId.');
      return false;
    }

    return _sendViaVercel(
      title: 'Fee Challan Issued 💳',
      body: 'Monthly tuition fee challan for $childName is now due.',
      token: parentFcmToken,
      targetUserId: parentId,
      data: {
        'click_action': 'FLUTTER_NOTIFICATION_CLICK',
        'type': 'fee_challan',
      },
    );
  }

  /// Sends a push notification to a parent when a warrior levels up or down
  static Future<bool> sendLevelChangeNotification({
    required String parentId,
    required String childName,
    required String newLevel,
    String? oldLevel,
  }) async {
    final cleanParentId = parentId.trim();
    if (cleanParentId.isEmpty) {
      debugPrint('Level change push skipped: missing parentId.');
      return false;
    }

    final cleanChild = childName.trim().isEmpty ? 'Warrior' : childName.trim();
    final cleanNewLevel = newLevel.trim();
    final cleanOldLevel = (oldLevel ?? '').trim();

    final isLevelUp = _compareLevelRank(cleanOldLevel, cleanNewLevel) >= 0;

    final title = isLevelUp
        ? 'Level Up! $cleanChild reached $cleanNewLevel 🎉'
        : 'Level Update: $cleanChild moved to $cleanNewLevel';

    final body = cleanOldLevel.isNotEmpty
        ? '$cleanChild moved from $cleanOldLevel to $cleanNewLevel.'
        : '$cleanChild is now at $cleanNewLevel.';

    return sendUserNotification(
      targetUserId: cleanParentId,
      title: title,
      body: body,
      data: {
        'click_action': 'FLUTTER_NOTIFICATION_CLICK',
        'type': 'level_change',
        'childName': cleanChild,
        'oldLevel': cleanOldLevel,
        'newLevel': cleanNewLevel,
        'direction': isLevelUp ? 'up' : 'down',
      },
    );
  }

  static int _compareLevelRank(String oldLevel, String newLevel) {
    final oldNum =
        int.tryParse(RegExp(r'\d+').firstMatch(oldLevel)?.group(0) ?? '');
    final newNum =
        int.tryParse(RegExp(r'\d+').firstMatch(newLevel)?.group(0) ?? '');
    if (oldNum != null && newNum != null) {
      return newNum.compareTo(oldNum);
    }
    return 1;
  }

  /// Sends a push notification to a parent when a coach awards a trophy to their warrior
  static Future<bool> sendTrophyAwardedNotification({
    required String parentId,
    required String childName,
    required String trophyName,
    String? childId,
  }) async {
    final cleanParentId = parentId.trim();
    final cleanTrophy = trophyName.trim();
    if (cleanParentId.isEmpty || cleanTrophy.isEmpty) {
      debugPrint('Trophy push skipped: missing parentId or trophyName.');
      return false;
    }

    final cleanChild = childName.trim().isEmpty ? 'Warrior' : childName.trim();

    return sendUserNotification(
      targetUserId: cleanParentId,
      title: 'New Trophy for $cleanChild! 🏆',
      body: '$cleanChild was awarded the "$cleanTrophy" trophy.',
      data: {
        'click_action': 'FLUTTER_NOTIFICATION_CLICK',
        'type': 'trophy_awarded',
        'childName': cleanChild,
        'trophyName': cleanTrophy,
        if (childId != null && childId.trim().isNotEmpty)
          'childId': childId.trim(),
      },
    );
  }

  /// Sends a direct push notification to any user by UID (e.g., level-ups or coach birthdays)
  static Future<bool> sendUserNotification({
    required String targetUserId,
    required String title,
    required String body,
    Map<String, String>? data,
  }) async {
    if (targetUserId.trim().isEmpty) return false;

    return _sendViaVercel(
      title: title,
      body: body,
      targetUserId: targetUserId,
      data: data,
    );
  }
}