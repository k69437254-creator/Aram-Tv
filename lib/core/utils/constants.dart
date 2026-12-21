class AppConstants {
  AppConstants._();

  static const String appNameAr = 'Aram Tv';
  static const String appNameEn = 'Aram Tv';

  static const String pairingServicePort = '41820';
  static const String mdnsServiceType = '_aramtv._tcp';

  // مدة انتهاء صلاحية كود الاقتران المكوّن من 6 أرقام.
  static const Duration pairingCodeTtl = Duration(minutes: 5);

  static const Duration defaultSleepTimer = Duration(minutes: 45);
}

/// نصوص الواجهة (عربي/إنجليزي) بدون الاعتماد على حزمة intl/l10n كاملة،
/// لتبسيط المشروع. يمكن لاحقاً نقلها إلى ملفات ARB عبر flutter_localizations.
class Strings {
  Strings._();

  static const Map<String, Map<String, String>> _dict = {
    'home': {'ar': 'الرئيسية', 'en': 'Home'},
    'live_broadcasts': {'ar': 'بث مباشر', 'en': 'Live TV'},
    'sports': {'ar': 'رياضة', 'en': 'Sports'},
    'assistant': {'ar': 'المساعد', 'en': 'Assistant'},
    'cinema': {'ar': 'سينما', 'en': 'Cinema'},
    'shabakaty': {'ar': 'شبكتي', 'en': 'Shabakaty'},
    'open_channels': {'ar': 'القنوات المفتوحة', 'en': 'Open Channels'},
    'match_schedule': {'ar': 'جدول المباريات', 'en': 'Match Schedule'},
    'vip': {'ar': 'VIP', 'en': 'VIP'},
    'matches': {'ar': 'المباريات', 'en': 'Matches'},
    'majed_sport': {'ar': 'قنوات آرام', 'en': 'Aram Channels'},
    'studio': {'ar': 'الاستوديو', 'en': 'Studio'},
    'pairing': {'ar': 'الربط بالتلفاز', 'en': 'Pair TV'},
    'settings': {'ar': 'الإعدادات', 'en': 'Settings'},
    'announcements': {'ar': 'الإعلانات', 'en': 'News'},
    'satellites': {'ar': 'الأقمار الصناعية', 'en': 'Satellites'},
    'transponders': {'ar': 'الترددات', 'en': 'Transponders'},
    'channels': {'ar': 'القنوات', 'en': 'Channels'},
    'import_export': {'ar': 'استيراد وتصدير', 'en': 'Import / Export'},
    'now_next': {'ar': 'الآن / القادم', 'en': 'Now / Next'},
    'cast_to_tv': {'ar': 'بث إلى التلفاز', 'en': 'Cast to TV'},
    'scan_qr': {'ar': 'مسح رمز QR', 'en': 'Scan QR'},
    'pairing_code': {'ar': 'كود الاقتران', 'en': 'Pairing Code'},
    'fta': {'ar': 'مفتوحة', 'en': 'FTA'},
    'favorites': {'ar': 'المفضلة', 'en': 'Favorites'},
  };

  static String of(String key, {String lang = 'ar'}) {
    return _dict[key]?[lang] ?? key;
  }
}
