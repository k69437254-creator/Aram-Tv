import 'cinema_catalog_connectors.dart';
import 'cinema_models.dart';

/// Runtime capability, not merely a provider URL. A source is supported only
/// when a real Dart connector is present in CinemaCatalogConnectors.
enum CinemaSourceStatus {
  supported,
  temporarilyUnavailable,
  incomplete,
  unsupported,
}

extension CinemaSourceStatusLabel on CinemaSourceStatus {
  String get labelAr => switch (this) {
    CinemaSourceStatus.supported => 'مدعوم بموصل أصلي',
    CinemaSourceStatus.temporarilyUnavailable => 'متوقف مؤقتًا',
    CinemaSourceStatus.incomplete => 'غير مكتمل',
    CinemaSourceStatus.unsupported => 'غير مدعوم',
  };
}

class CinemaSourceRegistration {
  const CinemaSourceRegistration({
    required this.provider,
    required this.status,
    required this.technicalNote,
    this.connector,
  });

  final CinemaProvider provider;
  final CinemaSourceStatus status;
  final String technicalNote;
  final CinemaCatalogConnector? connector;

  String get id => provider.id;
  String get name => provider.name;
  Set<CinemaCategory> get categories => provider.categories;
  bool get isSupported =>
      status == CinemaSourceStatus.supported && connector != null;
}

class CinemaSourceRegistry {
  CinemaSourceRegistry._();

  static const Map<String, String> _technicalNotes = <String, String>{
    'akwam': 'موصل Dart فعلي للبحث والقوائم والتفاصيل والمواسم والحلقات وصفحات المشاهدة؛ قد يمرر رابط البث كمرشح غير مؤكد عندما يمنع الخادم فحص Range.',
    'dima-toon': 'موصل Dart فعلي لقوائم الكرتون والبحث والتفاصيل والحلقات وقراءة video/source.',
    'animerift': 'الإضافة الأصلية تعتمد API خاصًا؛ يلزم توثيق الوصول والمصادقة قبل كتابة موصل أصلي.',
    'egywatch': 'الإضافة الأصلية تعتمد API وفيها مفاتيح نائبة؛ لا يمكن إعلان دعمها من دون اتصال API صالح ومصرح به.',
    'cee': 'التنفيذ الأصلي يستخدم واجهات JSON تحت /api/android؛ يحتاج موصل API مستقلًا مع اختبار قيد الشبكة.',
    'cinemana': 'التنفيذ الأصلي يستخدم API خاصًا بالتطبيق ويذكر قيد الشبكة؛ لا يوجد موصل Dart حاليًا.',
    'viu': 'الإضافة الأصلية تستخدم بوابة API ورمز مصادقة وواجهة playback؛ يلزم تنفيذ مستقل متوافق مع شروط الخدمة.',
    'youtube': 'مصدر فيديو عام وليس كتالوجًا سينمائيًا أصليًا؛ لا يوجد موصل Dart متكامل هنا.',
    '5tv': 'الإضافة الأصلية تستخدم User-Agent وReferer وCookies وحل تحدٍّ عبر WebView؛ دعم Dart غير مكتمل.',
    'anime3rb': 'الإضافة الأصلية تحتاج CSRF وLivewire POST مع Cookies؛ محلل HTML عام لا يكفي.',
    'anime-phoenix': 'الإضافة الأصلية تستخدم Cookies وReferer وعمليات GET/POST وحل تحدي حماية.',
    'anime4up': 'الإضافة الأصلية تستخدم Cookies وحل تحدي ومستخرجات خارجية.',
    'cimalight': 'الإضافة الأصلية تستخدم Cookies وReferer وحل تحدي حماية.',
    'egydead': 'الإضافة الأصلية تستخدم Cookies وUser-Agent وحل تحدٍ ومستخرجًا خارجيًا.',
    'elif': 'الإضافة الأصلية تحتوي مسارًا خاصًا لتحديات الحماية وتطبيق Cookies.',
    'faselhd': 'الإضافة الأصلية تستخدم CookieJar وUser-Agent متغيرًا وإعادة محاولة للحماية.',
    'wecima': 'الإضافة الأصلية تستخدم CloudflareKiller وCookie cf_clearance.',
    'witanime': 'الإضافة الأصلية تستخدم CookieJar ومحللات Videa/Mega وحل تحدٍ.',
    'krmzy': 'الإضافة الأصلية تستخدم CloudflareKiller؛ لم ينقل تنفيذ البحث والتفاصيل والمشغلات إلى Dart.',
    'topcinema': 'الإضافة الأصلية تعتمد CloudflareKiller وطلبات GET/POST مخصصة.',
    'vodu': 'ملاحظة المشروع الأصلية تشير إلى قيد شبكة/منطقة؛ لا يوجد موصل Dart.',
  };

  static const Set<String> _incompleteIds = <String>{
    'animerift', 'egywatch', 'cee', 'cinemana', 'viu', 'youtube',
    '5tv', 'anime3rb', 'anime-phoenix', 'anime4up', 'cimalight',
    'egydead', 'elif', 'faselhd', 'wecima', 'witanime', 'krmzy',
    'topcinema', 'vodu',
  };

  static final List<CinemaSourceRegistration> all =
      List<CinemaSourceRegistration>.unmodifiable(
        cinemaProviders.map((provider) {
          CinemaCatalogConnector? connector;
          for (final candidate in CinemaCatalogConnectors.all) {
            if (candidate.id == provider.id) {
              connector = candidate;
              break;
            }
          }
          final status = connector != null
              ? CinemaSourceStatus.supported
              : _incompleteIds.contains(provider.id)
                  ? CinemaSourceStatus.incomplete
                  : CinemaSourceStatus.unsupported;
          final note = _technicalNotes[provider.id] ??
              (connector != null
                  ? 'تم ربط المصدر بموصل Dart مسجل.'
                  : provider.apiOnly
                      ? 'يعتمد على API خاص ولا يوجد موصل Dart حاليًا.'
                      : 'لم يُنقل تنفيذ الإضافة الأصلية إلى موصل Dart؛ لا يُعرض كمصدر مدعوم.');
          return CinemaSourceRegistration(
            provider: provider,
            connector: connector,
            status: status,
            technicalNote: note,
          );
        }).toList(),
      );

  static CinemaSourceRegistration? byId(String? id) {
    if (id == null) return null;
    for (final entry in all) {
      if (entry.id == id) return entry;
    }
    return null;
  }

  static List<CinemaSourceRegistration> forCategory(CinemaCategory category) =>
      all.where((source) => source.categories.contains(category)).toList();

  static List<CinemaSourceRegistration> get supported =>
      all.where((source) => source.isSupported).toList();

  static bool isSupported(String? id) => byId(id)?.isSupported ?? false;
}
