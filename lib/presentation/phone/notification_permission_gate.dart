import 'dart:async';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/theme/app_theme.dart';
import '../../services/firebase_runtime.dart';

/// Requires notification access so developer announcements and
/// match-channel alerts can reach the user. If Firebase itself is unavailable,
/// the local-first app remains usable rather than being permanently blocked.
class NotificationPermissionGate extends StatefulWidget {
  const NotificationPermissionGate({super.key, required this.child});

  final Widget child;

  @override
  State<NotificationPermissionGate> createState() =>
      _NotificationPermissionGateState();
}

class _NotificationPermissionGateState extends State<NotificationPermissionGate>
    with WidgetsBindingObserver {
  bool _allowed = false;
  bool _loading = true;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_requestOrCheck());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_allowed) {
      unawaited(_requestOrCheck(requestIfDenied: false));
    }
  }

  Future<void> _requestOrCheck({bool requestIfDenied = true}) async {
    if (_checking) return;
    _checking = true;
    if (mounted) setState(() => _loading = true);
    var allowed = false;
    try {
      await FirebaseRuntime.initialize();
      if (!FirebaseRuntime.isAvailable) {
        // Push delivery cannot be required when the cloud service cannot init.
        allowed = true;
      } else {
        allowed = await FirebaseRuntime.notificationsAllowed();
        if (!allowed && !FirebaseRuntime.isMessagingAvailable) {
          // Some TV/vendor builds do not implement FCM even when Firebase Core
          // initializes. Do not lock users out when the OS API is unavailable.
          allowed = true;
        }
        if (!allowed && requestIfDenied) {
          allowed = await FirebaseRuntime.requestNotificationsPermission();
          if (!allowed && !FirebaseRuntime.isMessagingAvailable) allowed = true;
        }
      }
    } catch (error) {
      debugPrint('ARAM_TV_NOTIFICATION_GATE_FAILED: $error');
      allowed = !FirebaseRuntime.isAvailable;
    } finally {
      _checking = false;
      if (mounted) {
        setState(() {
          _allowed = allowed;
          _loading = false;
        });
      }
    }
  }

  Future<void> _openSettings() async {
    await openAppSettings();
  }

  @override
  Widget build(BuildContext context) {
    if (_allowed) return widget.child;

    return Scaffold(
      backgroundColor: AppColors.backgroundDeep,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.notifications_active_rounded,
                    size: 68,
                    color: AppColors.accentPrimary,
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'فعّل الإشعارات للمتابعة',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 23,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'إشعارات المطوّر الضرورية وتنبيهات القنوات الناقلة للمباريات تصل عبر الإشعارات. فعّل إذن الإشعارات من أندرويد للمتابعة.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      height: 1.6,
                    ),
                  ),
                  const SizedBox(height: 22),
                  if (_loading)
                    const CircularProgressIndicator(
                      color: AppColors.accentPrimary,
                    )
                  else ...[
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: () => unawaited(_requestOrCheck()),
                        icon: const Icon(Icons.notifications_active_rounded),
                        label: const Text('تفعيل الإشعارات'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: _openSettings,
                        icon: const Icon(Icons.settings_outlined),
                        label: const Text('فتح إعدادات التطبيق'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: () =>
                          unawaited(_requestOrCheck(requestIfDenied: false)),
                      child: const Text('تحقّق من الإذن مرة أخرى'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
