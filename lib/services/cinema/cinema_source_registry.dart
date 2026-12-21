import 'cinema_catalog_connectors.dart';
import 'cinema_models.dart';
import 'cinema_provider_profiles.dart';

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
    'cinemabox': 'إضافة CloudStream أصلية .cs3: تصفح وبحث وتفاصيل وروابط استخراج عبر مشغّل Aram؛ قيد الاختبار داخل جديدي.',
    'meowtv': 'إضافة CloudStream أصلية .cs3: تصفح وبحث وتفاصيل وروابط استخراج عبر مشغّل Aram؛ قيد الاختبار داخل جديدي.',
    'cinemaplus': 'إضافة CloudStream أصلية .cs3: تصفح وبحث وتفاصيل وروابط استخراج عبر مشغّل Aram؛ قيد الاختبار داخل جديدي.',
    'cartoondub': 'إضافة CloudStream أصلية .cs3 للكرتون والأنمي؛ قيد الاختبار داخل جديدي.',
    'cimacloud': 'إضافة CloudStream أصلية .cs3: تصفح وبحث وتفاصيل وروابط استخراج عبر مشغّل Aram؛ قيد الاختبار داخل جديدي.',
    'moviebox': 'إضافة CloudStream أصلية .cs3 للأفلام والمسلسلات؛ قيد الاختبار داخل جديدي.',
    'stardima': 'إضافة CloudStream أصلية .cs3 للأفلام والمسلسلات والأنمي والكرتون؛ قيد الاختبار داخل جديدي.',
    'animeslayer': 'إضافة CloudStream أصلية .cs3 للأنمي والأفلام؛ قيد الاختبار داخل جديدي.',
    'arabseed': 'إضافة CloudStream أصلية .cs3؛ قيد الاختبار داخل جديدي.',
    'viola': 'إضافة CloudStream أصلية .cs3 للأفلام والمسلسلات؛ قيد الاختبار داخل جديدي.',
    'streamplay': 'إضافة CloudStream أصلية .cs3 للأفلام والمسلسلات؛ قيد الاختبار داخل جديدي.',
    'animeday': 'إضافة CloudStream أصلية .cs3 للأنمي والكرتون؛ قيد الاختبار داخل جديدي.',
    'dramaworld': 'إضافة CloudStream أصلية .cs3 للأفلام والمسلسلات فقط في هذا القسم؛ قيد الاختبار داخل جديدي.',
    'akwam': 'موصل Dart فعلي للبحث والقوائم والتفاصيل والمواسم والحلقات وصفحات المشاهدة؛ قد يمرر رابط البث كمرشح غير مؤكد عندما يمنع الخادم فحص Range.',
    'dima-toon': 'موصل Dart فعلي لقوائم الكرتون والبحث والتفاصيل والحلقات وقراءة video/source.',
    'animerift': 'تم تسجيل موصل منفصل؛ API الأصلي يتطلب تسجيل جهاز ورموز جلسة وترويسات خاصة لم يتم اصطناعها أو تجاوزها.',
    'egywatch': 'تم تسجيل الموصل، لكن نسخة الإضافة المتاحة تحتوي مفاتيح API نائبة؛ يلزم مفتاح صالح من مزود الخدمة.',
    'cee': 'تم ربط واجهة API V2 للقوائم والبحث والتفاصيل والحلقات وروابط الفيديو؛ قد يقيّد المصدر الطلبات بحسب المنطقة أو الشبكة.',
    'cinemana': 'تم ربط واجهة API V2 للقوائم والبحث والتفاصيل وروابط الفيديو؛ المصدر يذكر قيد شبكة داخل العراق.',
    'viu': 'استخراج بث VIU يعتمد بوابة API ومصادقة وتوفرًا حسب المنطقة؛ موصل HTML لا يضمن روابط تشغيل.',
    'youtube': 'يمكن محاولة قراءة نتائج البحث العامة، لكن تشغيل الفيديو قد يحتاج توقيع player/cipher لا يعالجه المحلل العام بالكامل.',
    '5tv': 'موصل HTML مضاف؛ بعض صفحات المصدر تتطلب Cookies أو تحدي حماية في WebView الأصلي.',
    'anime3rb': 'موصل profile مضاف؛ البحث/المحتوى الذي يتطلب CSRF وLivewire POST قد لا يظهر بالمحلل العام.',
    'anime-phoenix': 'موصل profile مضاف؛ Cookies وطلبات POST وتحديات الحماية ما زالت تعتمد على استجابة الموقع.',
    'anime4up': 'موصل profile مضاف؛ بعض روابط الفيديو تتطلب Cookies أو مستخرجًا خاصًا بالخادم.',
    'cimalight':
        'موصل profile مضاف؛ الوصول يعتمد على Cookies وReferer وتحديات الحماية.',
    'egydead': 'موصل profile مضاف؛ قد تتوقف الصفحات عند تحدي حماية أو روابط مستخرجات خاصة.',
    'elif': 'موصل profile مضاف؛ نجاح القائمة والتشغيل يتوقف على قبول Cookies وعدم إظهار صفحة حماية.',
    'faselhd': 'موصل profile مضاف؛ بعض نسخ الموقع تحتاج CookieJar وتغييرات User-Agent لتجاوز الصفحة العامة فقط.',
    'wecima':
        'موصل profile مضاف؛ لا يجتاز تحدي Cloudflare أو ينشئ cf_clearance.',
    'witanime': 'موصل profile مضاف؛ بعض السيرفرات تستخدم مستخرجات Videa/Mega أو Cookies وتحديات حماية.',
    'krmzy': 'موصل profile مضاف؛ قد يكون البحث غير متاح من جهة المصدر، ولا يجتاز الموصل تحدي Cloudflare.',
    'topcinema': 'موصل profile مضاف؛ صفحات GET/POST المخصصة وتحدي Cloudflare قد تمنع بعض النتائج.',
    'vodu':
        'موصل profile مضاف؛ يظل تقييد الشبكة/المنطقة المحتمل خاضعًا للموقع.',
  };

  // These connectors are registered and attempted, but their upstream source
  // has a known API/authentication/anti-bot/region limitation that requires
  // real-device or provider-side verification before claiming reliability.
  static const Set<String> _incompleteIds = <String>{
    'animerift',
    'egywatch',
    'viu',
    'youtube',
    'anime3rb',
    'anime-phoenix',
    'anime4up',
    'animerco',
    'animewitcher',
    '5tv',
    'carateen',
    'cimalight',
    'egydead',
    'elif',
    'faselhd',
    'wecima',
    'witanime',
    'krmzy',
    'topcinema',
    'vodu',
    'shahid4u',
  };

  static final List<CinemaSourceRegistration>
  all = List<CinemaSourceRegistration>.unmodifiable(
    cinemaProviders.map((provider) {
      CinemaCatalogConnector? connector;
      for (final candidate in CinemaCatalogConnectors.all) {
        if (candidate.id == provider.id) {
          connector = candidate;
          break;
        }
      }
      final status = _incompleteIds.contains(provider.id)
          ? CinemaSourceStatus.incomplete
          : connector != null
          ? CinemaSourceStatus.supported
          : CinemaSourceStatus.unsupported;
      final profileNote = cinemaProviderProfiles[provider.id]?.limitation ?? '';
      final note =
          _technicalNotes[provider.id] ??
          (profileNote.isNotEmpty
              ? profileNote
              : connector != null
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
