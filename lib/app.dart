import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'core/platform/device_profile.dart';
import 'core/theme/app_theme.dart';
import 'services/update_service.dart';
import 'core/utils/constants.dart';
import 'presentation/phone/phone_shell.dart';
import 'presentation/phone/notification_permission_gate.dart';
import 'presentation/tv/tv_shell.dart';
import 'services/firebase_runtime.dart';
import 'presentation/licensing/license_gate.dart';

class AramTvApp extends StatelessWidget {
  const AramTvApp({super.key, required this.deviceProfile});
  final DeviceProfile deviceProfile;

  @override
  Widget build(BuildContext context) {
    final app = MaterialApp(
        navigatorKey: FirebaseRuntime.navigatorKey,
        navigatorObservers: <NavigatorObserver>[aramRouteObserver],
        scaffoldMessengerKey: FirebaseRuntime.scaffoldMessengerKey,
        title: AppConstants.appNameAr,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.dark(),
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        builder: (context, child) {
          // فرض اتجاه RTL للعربية بشكل صريح بغضّ النظر عن لغة النظام.
          return Directionality(textDirection: TextDirection.rtl, child: child!);
        },
        home: UpdateBootstrap(child: LicenseGate(
          child: NotificationPermissionGate(
            child: deviceProfile.isTv ? const TvShell() : const PhoneShell(),
          ),
        )),
    );

    // Some TV firmwares send the center/OK key as Select rather than Enter.
    // Map it to Flutter's standard activation action for InkWell and buttons
    // in the TV navigation rail, while leaving phone interaction unchanged.
    final Widget inputAwareApp = deviceProfile.isTv
        ? Shortcuts(
            shortcuts: const <ShortcutActivator, Intent>{
              SingleActivator(LogicalKeyboardKey.select): ActivateIntent(),
              SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
              SingleActivator(LogicalKeyboardKey.numpadEnter): ActivateIntent(),
            },
            child: app,
          )
        : app;

    return DeviceProfileScope(
      profile: deviceProfile,
      child: inputAwareApp,
    );
  }
}
