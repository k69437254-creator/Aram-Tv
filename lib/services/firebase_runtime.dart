import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../presentation/announcements/announcements_screen.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp();
    }
    debugPrint('ARAM_TV_BACKGROUND_MESSAGE: ${message.messageId ?? 'no-id'}');
  } catch (error) {
    // Notifications with a notification payload are displayed by Android.
    // A missing Play Services/Firebase setup must not affect app startup.
    debugPrint('ARAM_TV_BACKGROUND_FCM_UNAVAILABLE: $error');
  }
}

class FirebaseRuntime {
  FirebaseRuntime._();

  static const String publicTopic = 'aram_tv_all';
  static const String matchAlertsTopic = 'aram_tv_match_channels';

  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();
  static final GlobalKey<ScaffoldMessengerState> scaffoldMessengerKey =
      GlobalKey<ScaffoldMessengerState>();

  static Future<void>? _initialization;
  static bool _available = false;
  static bool _messagingAvailable = false;
  static bool _messageListenersAttached = false;

  static bool get isAvailable => _available;
  static bool get isMessagingAvailable => _messagingAvailable;

  /// Cloud setup is shared so the launch gate can await an in-progress init.
  static Future<void> initialize() => _initialization ??= _initialize();

  static Future<void> _initialize() async {
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp().timeout(const Duration(seconds: 8));
      }
      _available = true;
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
      await _configureMessaging();
      unawaited(_checkForUpdateAfterFirstFrame());
    } catch (error, stackTrace) {
      _available = false;
      debugPrint('ARAM_TV_FIREBASE_UNAVAILABLE: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  static bool _isNotificationAuthorized(NotificationSettings settings) {
    return settings.authorizationStatus == AuthorizationStatus.authorized ||
        settings.authorizationStatus == AuthorizationStatus.provisional;
  }

  /// Checks permission without opening the system dialog.
  static Future<bool> notificationsAllowed() async {
    await initialize();
    if (!_available) return false;
    try {
      final settings = await FirebaseMessaging.instance
          .getNotificationSettings()
          .timeout(const Duration(seconds: 8));
      _messagingAvailable = true;
      final allowed = _isNotificationAuthorized(settings);
      if (allowed) {
        try {
          await _subscribeTopicsAndListen(FirebaseMessaging.instance);
        } catch (error) {
          debugPrint('ARAM_TV_TOPIC_SUBSCRIPTION_FAILED: $error');
        }
      }
      return allowed;
    } catch (error) {
      _messagingAvailable = false;
      debugPrint('ARAM_TV_NOTIFICATION_STATUS_FAILED: $error');
      return false;
    }
  }

  /// Called from the visible phone gate, not the startup splash.
  static Future<bool> requestNotificationsPermission() async {
    await initialize();
    if (!_available) return false;
    try {
      final messaging = FirebaseMessaging.instance;
      var settings = await messaging
          .getNotificationSettings()
          .timeout(const Duration(seconds: 8));
      _messagingAvailable = true;
      if (!_isNotificationAuthorized(settings)) {
        settings = await messaging
            .requestPermission(alert: true, badge: true, sound: true)
            .timeout(const Duration(seconds: 8));
      }
      if (!_isNotificationAuthorized(settings)) {
        debugPrint('ARAM_TV_NOTIFICATIONS_NOT_AUTHORIZED');
        return false;
      }
      try {
        await _subscribeTopicsAndListen(messaging);
      } catch (error) {
        debugPrint('ARAM_TV_TOPIC_SUBSCRIPTION_FAILED: $error');
      }
      return true;
    } catch (error) {
      _messagingAvailable = false;
      debugPrint('ARAM_TV_NOTIFICATION_REQUEST_FAILED: $error');
      return false;
    }
  }

  static Future<void> _configureMessaging() async {
    try {
      final settings = await FirebaseMessaging.instance
          .getNotificationSettings()
          .timeout(const Duration(seconds: 8));
      _messagingAvailable = true;
      if (_isNotificationAuthorized(settings)) {
        await _subscribeTopicsAndListen(FirebaseMessaging.instance);
      }
    } catch (error) {
      _messagingAvailable = false;
      debugPrint('ARAM_TV_FCM_UNAVAILABLE: $error');
    }
  }

  static Future<void> _subscribeTopicsAndListen(
    FirebaseMessaging messaging,
  ) async {
    if (!_messageListenersAttached) {
      _messageListenersAttached = true;
      FirebaseMessaging.onMessage.listen(_handleForegroundMessage);
      FirebaseMessaging.onMessageOpenedApp.listen(_openMessageDestination);
      unawaited(_handleInitialMessage(messaging));
    }
    // Topic updates run in the background and must never delay local browsing.
    unawaited(_subscribeTopicSafely(messaging, publicTopic));
    unawaited(_subscribeTopicSafely(messaging, matchAlertsTopic));
  }

  static Future<void> _subscribeTopicSafely(
    FirebaseMessaging messaging,
    String topic,
  ) async {
    try {
      await messaging.subscribeToTopic(topic).timeout(
            const Duration(seconds: 8),
          );
    } catch (error) {
      debugPrint('ARAM_TV_TOPIC_SUBSCRIPTION_FAILED ($topic): $error');
    }
  }

  static Future<void> _handleInitialMessage(FirebaseMessaging messaging) async {
    try {
      final initialMessage = await messaging.getInitialMessage();
      if (initialMessage != null) {
        unawaited(_openMessageDestination(initialMessage));
      }
    } catch (error) {
      debugPrint('ARAM_TV_INITIAL_MESSAGE_FAILED: $error');
    }
  }

  /// Retained for API compatibility; match alerts are not user-toggleable.
  static Future<bool> matchAlertsEnabled() async => true;

  /// Retained for API compatibility; passing false cannot disable alerts.
  static Future<void> setMatchAlertsEnabled(bool enabled) async {
    if (!enabled) debugPrint('ARAM_TV_MATCH_ALERTS_ARE_MANDATORY');
    if (await notificationsAllowed()) {
      await FirebaseMessaging.instance.subscribeToTopic(matchAlertsTopic);
    }
  }

  static void _handleForegroundMessage(RemoteMessage message) {
    final title = message.notification?.title ?? message.data['title']?.toString();
    final body = message.notification?.body ?? message.data['body']?.toString();
    if ((title == null || title.isEmpty) && (body == null || body.isEmpty)) {
      return;
    }
    scaffoldMessengerKey.currentState?.showSnackBar(
      SnackBar(
        content: Text(
          [if (title != null && title.isNotEmpty) title,
            if (body != null && body.isNotEmpty) body]
              .join('\n'),
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
        ),
        duration: const Duration(seconds: 6),
        action: SnackBarAction(
          label: 'عرض',
          onPressed: () => unawaited(_openMessageDestination(message)),
        ),
      ),
    );
  }

  static Future<void> _openMessageDestination(RemoteMessage message) async {
    final rawUrl = message.data['actionUrl']?.toString() ??
        message.data['url']?.toString();
    final uri = rawUrl == null ? null : Uri.tryParse(rawUrl);
    if (uri != null &&
        (uri.scheme == 'https' || uri.scheme == 'http') &&
        await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      return;
    }
    navigatorKey.currentState?.push<void>(
      MaterialPageRoute<void>(builder: (_) => const AnnouncementsScreen()),
    );
  }

  static Future<void> _checkForUpdateAfterFirstFrame() async {
    await Future<void>.delayed(const Duration(seconds: 2));
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('app_config')
          .doc('current_update')
          .get()
          .timeout(const Duration(seconds: 6));
      if (!snapshot.exists) return;
      final data = snapshot.data();
      if (data == null) return;

      final package = await PackageInfo.fromPlatform();
      final installedCode = int.tryParse(package.buildNumber) ?? 0;
      final latestCode = _readInt(data['latestVersionCode']);
      final minimumCode = _readInt(data['minimumVersionCode']);
      final forceUpdate = data['forceUpdate'] == true;
      final hasNewerVersion = latestCode > installedCode;
      final belowMinimum = minimumCode > 0 && installedCode < minimumCode;
      if (!hasNewerVersion && !belowMinimum) return;

      final rawUrl = (data['apkUrl'] ?? data['downloadUrl'] ??
              data['apkDownloadUrl'])
          ?.toString();
      final uri = rawUrl == null ? null : Uri.tryParse(rawUrl);
      final validDownload = uri != null &&
          (uri.scheme == 'https' || uri.scheme == 'http') &&
          uri.host.isNotEmpty;
      final versionName = data['latestVersionName']?.toString();
      final changeNotes = _readChangeNotes(data);
      final context = navigatorKey.currentContext;
      if (context == null || !context.mounted) return;

      await showDialog<void>(
        context: context,
        barrierDismissible: !(forceUpdate || belowMinimum) || !validDownload,
        builder: (dialogContext) => PopScope<void>(
          canPop: !(forceUpdate || belowMinimum) || !validDownload,
          child: AlertDialog(
            title: Text(belowMinimum || forceUpdate
                ? 'تحديث مطلوب'
                : 'يتوفر تحديث جديد'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (versionName != null && versionName.isNotEmpty)
                    Text('الإصدار $versionName'),
                  if (latestCode > 0) Text('رقم الإصدار: $latestCode'),
                  if (changeNotes.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(changeNotes),
                  ],
                  if (!validDownload) ...[
                    const SizedBox(height: 12),
                    const Text(
                      'رابط التنزيل غير متاح حاليًا. يمكنك متابعة استخدام التطبيق.',
                    ),
                  ],
                  if ((forceUpdate || belowMinimum) && validDownload) ...[
                    const SizedBox(height: 12),
                    const Text(
                      'نزّل ملف APK ثم افتحه وأكمل التثبيت يدويًا. لا يثبّت التطبيق التحديث تلقائيًا.',
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              if (!(forceUpdate || belowMinimum) || !validDownload)
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('لاحقًا'),
                ),
              if (validDownload)
                FilledButton.icon(
                  onPressed: () async {
                    await launchUrl(uri!, mode: LaunchMode.externalApplication);
                  },
                  icon: const Icon(Icons.download_rounded),
                  label: const Text('تنزيل التحديث'),
                ),
            ],
          ),
        ),
      );
    } catch (error) {
      // Offline, missing config, or a temporary Firebase failure is not a
      // startup failure and never blocks access to local application data.
      debugPrint('ARAM_TV_UPDATE_CHECK_SKIPPED: $error');
    }
  }

  static int _readInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  static String _readChangeNotes(Map<String, dynamic> data) {
    final value = data['changes'] ?? data['releaseNotes'] ?? data['changelog'];
    if (value is List) {
      return value.map((item) => '• $item').join('\n');
    }
    return value?.toString() ?? '';
  }
}
