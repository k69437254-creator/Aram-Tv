import 'package:hive/hive.dart';

/// استقطاب الإشارة.
enum Polarization { horizontal, vertical, leftCircular, rightCircular }

extension PolarizationLabel on Polarization {
  String get shortCode {
    switch (this) {
      case Polarization.horizontal:
        return 'H';
      case Polarization.vertical:
        return 'V';
      case Polarization.leftCircular:
        return 'L';
      case Polarization.rightCircular:
        return 'R';
    }
  }
}

enum BroadcastStandard { dvbS, dvbS2, dvbS2x }

enum ChannelCategory {
  news,
  sports,
  movies,
  documentary,
  kids,
  religious,
  entertainment,
  music,
  uhd4k,
  general,
}

extension ChannelCategoryLabel on ChannelCategory {
  String get labelAr {
    switch (this) {
      case ChannelCategory.news:
        return 'أخبار';
      case ChannelCategory.sports:
        return 'رياضي';
      case ChannelCategory.movies:
        return 'أفلام';
      case ChannelCategory.documentary:
        return 'وثائقيات';
      case ChannelCategory.kids:
        return 'أطفال';
      case ChannelCategory.religious:
        return 'دينية';
      case ChannelCategory.entertainment:
        return 'منوعات';
      case ChannelCategory.music:
        return 'موسيقى';
      case ChannelCategory.uhd4k:
        return '4K / UHD';
      case ChannelCategory.general:
        return 'عامة';
    }
  }
}

/// قمر صناعي (مثل نايل سات، هوت بيرد...).
class Satellite extends HiveObject {
  Satellite({
    required this.id,
    required this.name,
    required this.orbitalPosition,
    this.isEnabled = true,
    this.isBuiltIn = false,
  });

  final String id;
  String name;
  String get displayName => id == 'sat_iptv_internet' ? 'قائمة إضافية' : name;

  /// الموقع المداري كدرجة موقّعة: شرق موجب، غرب سالب (مثال: 7.0W = -7.0).
  double orbitalPosition;
  bool isEnabled;
  bool isBuiltIn;

  String get orbitalLabel {
    // عنصر افتراضي لتجميع البث عبر الإنترنت، وليس قمراً صناعياً حقيقياً.
    if (id == 'sat_iptv_internet') return '—';
    final dir = orbitalPosition >= 0 ? 'E' : 'W';
    return '${orbitalPosition.abs().toStringAsFixed(1)}°$dir';
  }
}

/// تردد / قناة ترانسبوندر على قمر صناعي معيّن.
class Transponder extends HiveObject {
  Transponder({
    required this.id,
    required this.satelliteId,
    required this.frequencyMhz,
    required this.polarization,
    required this.symbolRateKs,
    required this.fec,
    required this.standard,
    this.label,
  });

  final String id;
  final String satelliteId;
  int frequencyMhz;
  Polarization polarization;
  int symbolRateKs;
  String fec; // مثال: "3/4", "5/6"
  BroadcastStandard standard;
  String? label;

  String get displayCode {
    if (id == 'tp_iptv_internet') return 'قائمة إضافية';
    if (id.startsWith('tp_sport_')) return 'قائمة رياضية';
    return '$frequencyMhz ${polarization.shortCode} / $symbolRateKs';
  }
}

/// قناة بث — مفتوحة (FTA) فقط. لا توجد حقول لمفاتيح فك تشفير أو وصول غير
/// مصرح به؛ هذا التطبيق مخصص حصراً للقنوات المفتوحة المجانية.
class Channel extends HiveObject {
  Channel({
    required this.id,
    required this.name,
    required this.transponderId,
    required this.category,
    required this.streamUrl,
    this.logoUrl,
    this.epgChannelId,
    this.isFavorite = false,
    this.parentalPin,
    this.userAgent,
    this.sortOrder = 0,
  });

  final String id;
  String name;
  String transponderId;
  ChannelCategory category;

  /// رابط البث المباشر — يجب أن يكون رابطاً مشروعاً تملك حق استخدامه
  /// (قناة مفتوحة فعلياً أو مصدر اختباري). التطبيق لا يحتوي على أي آلية
  /// لفك تشفير قنوات مدفوعة.
  String streamUrl;
  String? logoUrl;
  String? epgChannelId;
  bool isFavorite;

  /// رمز قفل أبوي اختياري (4 أرقام) — غير متعلق بتشفير البث، بل بتقييد
  /// الوصول داخل التطبيق فقط (رقابة أبوية).
  String? parentalPin;
  String? userAgent;
  int sortOrder;
}

/// حلقة في دليل البرامج (EPG).
class EpgProgram extends HiveObject {
  EpgProgram({
    required this.id,
    required this.channelId,
    required this.title,
    required this.start,
    required this.end,
    this.description,
  });

  final String id;
  final String channelId;
  String title;
  DateTime start;
  DateTime end;
  String? description;

  bool isLiveAt(DateTime time) => time.isAfter(start) && time.isBefore(end);

  double progressAt(DateTime time) {
    final total = end.difference(start).inSeconds;
    if (total <= 0) return 0;
    final elapsed = time.difference(start).inSeconds;
    return (elapsed / total).clamp(0, 1).toDouble();
  }
}

enum PairedRole { phone, tv }

/// جهاز مقترن عبر نظام الربط المباشر (هاتف ↔ تلفاز).
class PairedDevice extends HiveObject {
  PairedDevice({
    required this.id,
    required this.displayName,
    required this.role,
    required this.ipAddress,
    required this.port,
    required this.pairedAt,
  });

  final String id;
  String displayName;
  PairedRole role;
  String ipAddress;
  int port;
  DateTime pairedAt;
}
