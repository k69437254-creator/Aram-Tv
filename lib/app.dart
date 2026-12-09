import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'core/platform/device_profile.dart';
import 'core/theme/app_theme.dart';
import 'core/utils/constants.dart';
import 'presentation/phone/phone_shell.dart';
import 'presentation/tv/tv_shell.dart';

class AramTvApp extends StatelessWidget {
  const AramTvApp({super.key, required this.deviceProfile});
  final DeviceProfile deviceProfile;

  @override
  Widget build(BuildContext context) {
    return DeviceProfileScope(
      profile: deviceProfile,
      child: MaterialApp(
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
        home: deviceProfile.isTv ? const TvShell() : const PhoneShell(),
      ),
    );
  }
}
