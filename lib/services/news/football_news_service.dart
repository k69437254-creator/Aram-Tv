import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:hive/hive.dart';

import 'news_arabic_text.dart';

/// خبر كرة قدم عربي واحد من خلاصة RSS رسمية/عامة لصحيفة رياضية عربية.
/// يظهر جاهزاً بالعربية كما نشره المصدر؛ لا ترجمة ولا نص أجنبي خام.
/// يُعرض العنوان ومقتطف مفهوم ومتن محدود مع اسم المصدر وشعاره.
class FootballNewsItem {
  const FootballNewsItem({
    required this.id,
    required this.source,
    required this.title,
    required this.summary,
    required this.link,
    required this.publishedAt,
    this.imageUrl,
    this.imageUrls = const <String>[],
    this.body = '',
  });

  final String id;
  final String source;
  final String title;
  final String summary;
  final String link;
  final DateTime publishedAt;
  final String? imageUrl;

  /// كل مرشحات الصورة مرتبة؛ عند فشل الأولى تُجرَّب التالية.
  final List<String> imageUrls;

  /// مقتطف متن الخبر المتاح في الخلاصة مجرّداً من HTML ومحدود الطول.
  final String body;

  /// شرط ثابت: لا يُعرض إلا عنوان عربي نظيف؛ غير العربي أو الملوث
  /// بكود/قوائم موقع يعيد فراغاً ويُستبعد من القائمة أصلاً.
  String get displayTitle => NewsArabicText.cleanIfPasses(title) ?? '';

  /// خبر مفهوم أسفل العنوان: ملخص الخلاصة النظيف، فإن غاب فمقتطف
  /// من أول فقرات المتن النظيف، ولا يُعرض نص ملوث أو مشوه أبداً.
  String get displaySummary {
    final clean = NewsArabicText.cleanIfPasses(summary);
    if (clean != null && clean.isNotEmpty) return clean;
    return _excerpt(displayBody);
  }

  String get displayBody => NewsArabicText.cleanIfPasses(body) ?? '';

  /// ما يقرأه القارئ الداخلي: المتن النظيف المحدود، فإن تعذّر فملخص
  /// الخلاصة النظيف.
  String get displayReaderBody =>
      displayBody.isNotEmpty ? displayBody : displaySummary;

  /// جاهز للعرض بالعربية فوراً: عنوان عربي نظيف وخبر مفهوم تحته.
  bool get isArabicReady =>
      displayTitle.isNotEmpty && displayReaderBody.length >= 40;

  /// اسم توافق قديم يستعمله المساعد؛ معناه الآن «عربي جاهز للعرض»
  /// لأن المصادر عربية أصلاً ولا توجد ترجمة في مسار الأخبار.
  bool get isTranslated => isArabicReady;

  bool get isRealMadrid => FootballNewsFilter.mentionsRealMadrid(this);
  bool get isBarcelona => FootballNewsFilter.mentionsBarcelona(this);

  static String _excerpt(String body) {
    if (body.isEmpty) return '';
    final first = body.split(RegExp(r'\n{2,}')).first.trim();
    if (first.length <= 320) return first;
    final cut = first.substring(0, 320);
    final lastStop = cut.lastIndexOf(RegExp(r'[.!؟]'));
    if (lastStop > 140) return cut.substring(0, lastStop + 1).trim();
    final lastSpace = cut.lastIndexOf(' ');
    return '${(lastSpace > 140 ? cut.substring(0, lastSpace) : cut).trim()}…';
  }

  FootballNewsItem copyWith({
    String? imageUrl,
    List<String>? imageUrls,
    String? summary,
    String? body,
  }) =>
      FootballNewsItem(
        id: id,
        source: source,
        title: title,
        summary: summary ?? this.summary,
        link: link,
        publishedAt: publishedAt,
        imageUrl: imageUrl ?? this.imageUrl,
        imageUrls: imageUrls ?? this.imageUrls,
        body: body ?? this.body,
      );
}

class FootballNewsSource {
  const FootballNewsSource(this.name, this.feedUrl, this.domain);
  final String name;
  final String feedUrl;

  /// نطاق موقع الصحيفة الرسمي لجلب شعارها بجانب اسمها.
  final String domain;
}

/// ترشيح الأخبار: الدوريات الكبرى فقط مع تركيز مباشر على ريال مدريد وبرشلونة.
class FootballNewsFilter {
  FootballNewsFilter._();

  static const _realKeys = <String>[
    'real madrid',
    'real-madrid',
    'madridista',
    'los blancos',
    'merengue',
    'ريال مدريد',
    'الملكي',
    'الميرينغي',
    'الميرينجي',
    'مدريدستا',
    'سانتياغو برنابيو',
    'فالديبيباس',
  ];
  static const _barcaKeys = <String>[
    'barcelona',
    'barça',
    'barca',
    'blaugrana',
    'culé',
    'cule',
    'برشلونة',
    'البلوغرانا',
    'البارسا',
    'الكتالوني',
    'لاماسيا',
    'كامب نو',
  ];
  static const _majorKeys = <String>[
    'la liga',
    'laliga',
    'premier league',
    'serie a',
    'bundesliga',
    'ligue 1',
    'champions league',
    'europa league',
    'conference league',
    'copa del rey',
    'fa cup',
    'carabao',
    'supercopa',
    'super cup',
    'world cup',
    'euro 202',
    'الدوري الإنجليزي',
    'الدوري الإسباني',
    'الدوري الإيطالي',
    'الدوري الألماني',
    'الدوري الفرنسي',
    'دوري أبطال أوروبا',
    'الليغا',
    'البريميرليغ',
    'البريميرليج',
    'الكالتشيو',
    'البوندسليغا',
    'ليغ 1',
    'دوري الأبطال',
    'الدوري الأوروبي',
    'دوري المؤتمر',
    'كأس ملك إسبانيا',
    'كأس الملك',
    'كأس الاتحاد الإنجليزي',
    'السوبر الإسباني',
    'السوبر الأوروبي',
    'كأس العالم',
    'أمم أوروبا',
    'الكلاسيكو',
  ];
  static const _bigClubs = <String>[
    'manchester city',
    'manchester united',
    'liverpool',
    'arsenal',
    'chelsea',
    'tottenham',
    'newcastle',
    'aston villa',
    'atlético',
    'atletico',
    'sevilla',
    'valencia',
    'villarreal',
    'betis',
    'real sociedad',
    'athletic club',
    'inter',
    'milan',
    'juventus',
    'napoli',
    'roma',
    'bayern',
    'dortmund',
    'leverkusen',
    'leipzig',
    'paris saint',
    'psg',
    'marseille',
    'monaco',
    'porto',
    'benfica',
    'sporting',
    'ajax',
    'psv',
    'celtic',
    'rangers',
    'galatasaray',
    'fenerbahçe',
    'fenerbahce',
    'al-hilal',
    'al nassr',
    'al-nassr',
    'مانشستر سيتي',
    'مانشستر يونايتد',
    'ليفربول',
    'أرسنال',
    'تشيلسي',
    'توتنهام',
    'نيوكاسل',
    'أستون فيلا',
    'أتلتيكو مدريد',
    'إشبيلية',
    'فالنسيا',
    'فياريال',
    'ريال بيتيس',
    'ريال سوسيداد',
    'أتلتيك بلباو',
    'إنتر ميلان',
    'إيه سي ميلان',
    'يوفنتوس',
    'نابولي',
    'روما',
    'بايرن ميونخ',
    'بوروسيا دورتموند',
    'باير ليفركوزن',
    'باريس سان جيرمان',
    'مارسيليا',
    'مرسيليا',
    'موناكو',
    'بورتو',
    'بنفيكا',
    'سبورتينغ',
    'أياكس',
    'غلطة سراي',
    'فنربخشة',
  ];

  /// رياضات أخرى تُستبعد دائماً حتى لو ذكرت ريال مدريد/برشلونة
  /// (كرة سلة الناديين مثلاً)؛ القسم لكرة القدم فقط.
  static const _otherSports = <String>[
    'basketball',
    'baloncesto',
    'nba',
    'euroliga',
    'euroleague',
    'liga endesa',
    'tenis',
    'tennis',
    'fórmula 1',
    'formula 1',
    'formula one',
    'motogp',
    'ciclismo',
    'cycling',
    'tour de france',
    'golf',
    'boxeo',
    'boxing',
    'mma',
    'ufc',
    'rugby',
    'balonmano',
    'handball',
    'voleibol',
    'volleyball',
    'natación',
    'swimming',
    'atletismo',
    'athletics',
    'hockey',
    'béisbol',
    'baseball',
    'nfl',
    'american football',
    'pádel',
    'padel',
    '/baloncesto',
    '/basket',
    '/tenis',
    '/motor',
    '/formula',
    '/golf',
    '/boxeo',
    '/rugby',
    '/ciclismo',
    'كرة السلة',
    'التنس',
    'فورمولا',
    'الملاكمة',
    'الإسكواش',
    'الاسكواش',
    'كرة اليد',
    'الكرة الطائرة',
    'الجولف',
    'سباق الدراجات',
    'المصارعة',
    'الجودو',
    'الكاراتيه',
    'التايكوندو',
    'السباحة',
    'ألعاب القوى',
    'الرغبي',
    'البيسبول',
    'الهوكي',
    'البادل',
    'سباقات السيارات',
    'رفع الأثقال',
    'المبارزة',
    'الفروسية',
    'كرة الصالات',
  ];

  /// عناوين أدلة وجداول لا أخبار: ترتيب/مواعيد/قنوات ناقلة/بث مباشر.
  static const _nonNewsTitles = <String>[
    'جدول الترتيب',
    'ترتيب الدوري',
    'جدول مباريات',
    'مواعيد المباريات',
    'موعد مباراة',
    'القنوات الناقلة',
    'تردد القنوات',
    'بث مباشر',
    'رابط مشاهدة',
    'مشاهدة مباراة',
  ];

  static bool isOtherSport(FootballNewsItem item) =>
      _otherSports.any(_text(item).contains);

  static String _text(FootballNewsItem item) =>
      '${item.title} ${item.summary} ${item.link}'.toLowerCase();

  static bool mentionsRealMadrid(FootballNewsItem item) =>
      _realKeys.any(_text(item).contains);
  static bool mentionsBarcelona(FootballNewsItem item) =>
      _barcaKeys.any(_text(item).contains);

  /// أولوية العرض: ريال/برشلونة أولاً ثم بقية الدوريات الكبرى.
  static int score(FootballNewsItem item) {
    var value = 0;
    if (mentionsRealMadrid(item)) value += 100;
    if (mentionsBarcelona(item)) value += 100;
    final text = _text(item);
    if (_majorKeys.any(text.contains)) value += 30;
    if (_bigClubs.any(text.contains)) value += 20;
    return value;
  }

  static bool isRelevant(FootballNewsItem item) =>
      !isOtherSport(item) &&
      !_nonNewsTitles.any(item.title.contains) &&
      score(item) > 0;

  /// بوابة العرض الكاملة: كرة قدم دوريات كبرى، عربي جاهز، وصورة
  /// إلزامية؛ ما دون ذلك لا قائمة ولا إشعارات.
  static bool isDisplayable(FootballNewsItem item) =>
      isRelevant(item) &&
      item.isArabicReady &&
      item.imageUrl != null &&
      item.imageUrl!.startsWith('http');
}

/// تفضيلات إشعارات الأخبار المحفوظة محلياً.
class FootballNewsPrefs {
  const FootballNewsPrefs({
    this.notificationsEnabled = false,
    this.scope = 'all', // all | real | barca | major
  });

  final bool notificationsEnabled;
  final String scope;

  bool accepts(FootballNewsItem item) {
    if (!notificationsEnabled) return false;
    switch (scope) {
      case 'real':
        return item.isRealMadrid;
      case 'barca':
        return item.isBarcelona;
      case 'major':
        return !item.isRealMadrid && !item.isBarcelona;
      default:
        return true;
    }
  }

  FootballNewsPrefs copyWith({bool? notificationsEnabled, String? scope}) =>
      FootballNewsPrefs(
        notificationsEnabled: notificationsEnabled ?? this.notificationsEnabled,
        scope: scope ?? this.scope,
      );
}

class FootballNewsService {
  FootballNewsService._();

  static final FootballNewsService instance = FootballNewsService._();

  /// مصادر عربية رياضية مثبتة بالفتح المباشر في 2026-12-21:
  /// كووورة (خلاصة FootballCo الرسمية لشبكتها) وهاي كورة (خلاصة
  /// موقعها الرسمية)؛ كلتاهما عربية بصور وملخص/متن في الخلاصة.
  static const sources = <FootballNewsSource>[
    FootballNewsSource(
      'كووورة',
      'https://feeds.footballco.com/kooora/feed/6p5bsxot7te8yick',
      'kooora.com',
    ),
    FootballNewsSource(
      'هاي كورة',
      'https://hihi2.com/feed',
      'hihi2.com',
    ),
  ];

  /// نطاق شعار الصحيفة من بيانات المصدر نفسه؛ الاسم والشعار معاً.
  static String? logoDomainFor(String source) {
    for (final entry in sources) {
      if (entry.name == source) return entry.domain;
    }
    return null;
  }

  static const _channel = MethodChannel('aramtv/news_notifications');
  static const _prefsKey = 'football_news_prefs_v1';
  static const _seenKey = 'football_news_seen_v1';

  /// كاش محلي للأخبار العربية الجاهزة للعرض فقط، لتخفيف الثقل
  /// وعرض فوري عند الفتح قبل اكتمال الجلب الشبكي.
  static const arabicCacheKey = 'football_news_arabic_cache_v1';
  static const _likedKey = 'football_news_liked_v1';

  final StreamController<List<FootballNewsItem>> _controller =
      StreamController<List<FootballNewsItem>>.broadcast();
  List<FootballNewsItem> _items = const <FootballNewsItem>[];
  Timer? _timer;
  bool _loading = false;
  bool _seededSeen = false;

  Stream<List<FootballNewsItem>> get stream => _controller.stream;
  List<FootballNewsItem> get items => _items;

  Box<dynamic> get _settings => Hive.box<dynamic>('app_settings');

  FootballNewsPrefs get prefs {
    try {
      final raw = _settings.get(_prefsKey);
      if (raw is Map) {
        return FootballNewsPrefs(
          notificationsEnabled: raw['enabled'] == true,
          scope: (raw['scope'] ?? 'all').toString(),
        );
      }
    } catch (_) {}
    return const FootballNewsPrefs();
  }

  Future<void> savePrefs(FootballNewsPrefs value) async {
    await _settings.put(_prefsKey, <String, dynamic>{
      'enabled': value.notificationsEnabled,
      'scope': value.scope,
    });
  }

  /// إعجاب المستخدم بالخبر (قلب) محفوظ محلياً لكل خبر.
  Set<String> get likedIds {
    try {
      final raw = _settings.get(_likedKey);
      if (raw is List) return raw.map((e) => e.toString()).toSet();
    } catch (_) {}
    return <String>{};
  }

  bool isLiked(FootballNewsItem item) => likedIds.contains(item.id);

  Future<bool> toggleLike(FootballNewsItem item) async {
    final liked = likedIds;
    final nowLiked = !liked.contains(item.id);
    if (nowLiked) {
      liked.add(item.id);
    } else {
      liked.remove(item.id);
    }
    await _settings.put(_likedKey, liked.toList());
    return nowLiked;
  }

  /// بدء التحديث كل دقيقة ما دام التطبيق يعمل.
  void start() {
    if (_items.isEmpty) {
      final cached = _loadCachedItems();
      if (cached.isNotEmpty) {
        _items = cached;
        if (!_controller.isClosed) _controller.add(cached);
      }
    }
    _timer ??= Timer.periodic(const Duration(minutes: 1), (_) => refresh());
    unawaited(refresh());
  }

  Future<List<FootballNewsItem>> refresh() async {
    if (_loading) return _items;
    _loading = true;
    try {
      // جلب المصادر بحد تزامن صريح؛ فشل مصدر لا يسقط البقية.
      final results =
          await _mapLimited<FootballNewsSource, List<FootballNewsItem>>(
              sources, 2, (source) async {
        try {
          final xml = await _fetch(source.feedUrl);
          return parseFeed(xml, source.name);
        } catch (_) {
          return const <FootballNewsItem>[];
        }
      });
      // خبر واحد مكتمل: نفس القصة من مصدرين تُدمج في خبر واحد
      // بأغنى متن وصورة، لا تُقسَّم على خبرين متكررين.
      final merged = <String, FootballNewsItem>{};
      for (final list in results) {
        for (final rawItem in list) {
          if (!FootballNewsFilter.isRelevant(rawItem)) continue;
          // عربي جاهز فقط من المصدر؛ لا ترجمة ولا نص أجنبي خام.
          if (rawItem.displayTitle.isEmpty) continue;
          final item = _sanitized(rawItem);
          final key = storyKey(item);
          final existing = merged[key];
          merged[key] = existing == null ? item : _mergeStory(existing, item);
        }
      }
      // إكمال الصورة/المتن من صفحة الخبر العامة عند نقصهما فقط،
      // ثم بوابة العرض: صورة إلزامية وخبر عربي مفهوم.
      final enriched = await _enrich(merged.values.toList());
      var items = enriched.where(FootballNewsFilter.isDisplayable).toList()
        ..sort((a, b) {
          final aFocus = FootballNewsFilter.score(a) >= 100;
          final bFocus = FootballNewsFilter.score(b) >= 100;
          if (aFocus != bFocus) return aFocus ? -1 : 1;
          return b.publishedAt.compareTo(a.publishedAt);
        });
      items = items.take(120).toList(growable: false);
      if (items.isEmpty) {
        // الشبكة/المصادر تعذرت الآن: يبقى الكاش العربي المعروض.
        return _items;
      }
      final fresh = _detectFresh(items);
      _items = items;
      if (!_controller.isClosed) _controller.add(items);
      _saveCachedItems(items);
      await _notifyFresh(fresh);
      return items;
    } finally {
      _loading = false;
    }
  }

  /// تنفيذ بحد تزامن صريح مع الحفاظ على ترتيب النتائج.
  static Future<List<R>> _mapLimited<T, R>(
    List<T> input,
    int limit,
    Future<R> Function(T) run,
  ) async {
    final output = List<R?>.filled(input.length, null);
    var next = 0;
    Future<void> worker() async {
      while (next < input.length) {
        final index = next++;
        output[index] = await run(input[index]);
      }
    }

    final workers = limit < input.length ? limit : input.length;
    await Future.wait(List<Future<void>>.generate(workers, (_) => worker()));
    return output.cast<R>();
  }

  /// مفتاح قصة واحد: كيانات معروفة وأرقام العنوان، لدمج نفس الخبر
  /// القادم من صحف متعددة في خبر واحد مكتمل.
  static String storyKey(FootballNewsItem item) {
    final text = '${item.title} ${item.summary}'.toLowerCase();
    const entities = <String>[
      'real madrid',
      'barcelona',
      'barça',
      'atlético',
      'atletico',
      'manchester city',
      'manchester united',
      'liverpool',
      'arsenal',
      'chelsea',
      'tottenham',
      'newcastle',
      'inter',
      'milan',
      'juventus',
      'napoli',
      'bayern',
      'dortmund',
      'paris saint',
      'psg',
      'mbappé',
      'mbappe',
      'yamal',
      'lewandowski',
      'haaland',
      'salah',
      'kane',
      'mourinho',
      'allegri',
      'deportivo',
      'ريال مدريد',
      'برشلونة',
      'أتلتيكو مدريد',
      'مانشستر سيتي',
      'مانشستر يونايتد',
      'ليفربول',
      'أرسنال',
      'تشيلسي',
      'يوفنتوس',
      'بايرن ميونخ',
      'باريس سان جيرمان',
      'مبابي',
      'يامال',
      'ليفاندوفسكي',
      'هالاند',
      'صلاح',
      'مورينيو',
    ];
    final found = entities.where(text.contains).toList()..sort();
    final numbers = RegExp(r'\d+')
        .allMatches(item.title)
        .map((m) => m.group(0))
        .toList()
      ..sort();
    if (found.isEmpty) {
      return item.title
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9\u0600-\u06FF]+'), ' ')
          .trim();
    }
    final day = item.publishedAt.toIso8601String().substring(0, 10);
    return '$day|${found.join(',')}|${numbers.join(',')}';
  }

  /// متن نظيف فقط أو فراغ: يمرّر النص على تنقية الفقرات وبوابة الجودة،
  /// فإن كان كوداً/قوائم موقع رُفض كاملاً ليحل محله مقتطف الخلاصة.
  static String cleanArticleBody(String raw) {
    if (raw.trim().isEmpty) return '';
    final paragraphs = raw
        .split(RegExp(r'\n{2,}'))
        .map((paragraph) => paragraph.trim())
        .where(NewsArabicText.isCleanParagraph)
        .toList();
    final joined = paragraphs.join('\n\n');
    return NewsArabicText.isCleanArticleText(joined) ? joined : '';
  }

  /// مقتطف خلاصة نظيف فقط أو فراغ (بديل المتن المرفوض).
  static String cleanSnippet(String raw) {
    final trimmed = raw.trim();
    final sentenceLike = trimmed.split(RegExp(r'\s+')).length >= 8 &&
        RegExp(r'[.!?؟]').hasMatch(trimmed);
    return NewsArabicText.isCleanArticleText(trimmed,
            allowSingleChromeMarker: sentenceLike)
        ? trimmed
        : '';
  }

  /// نسخة منقّاة من الخبر: متن/مقتطف ملوثان يُفرَّغان قبل أي عرض
  /// أو دمج، فلا يتسرب كود صفحة الصحيفة إلى القارئ.
  static FootballNewsItem _sanitized(FootballNewsItem item) {
    final body = cleanArticleBody(item.body);
    final summary = cleanSnippet(item.summary);
    if (body == item.body && summary == item.summary) return item;
    return item.copyWith(body: body, summary: summary);
  }

  static FootballNewsItem _mergeStory(FootballNewsItem a, FootballNewsItem b) {
    final cleanA = _sanitized(a);
    final cleanB = _sanitized(b);
    final richer = (cleanB.body.length + cleanB.summary.length) >
            (cleanA.body.length + cleanA.summary.length)
        ? cleanB
        : cleanA;
    final other = identical(richer, cleanA) ? cleanB : cleanA;
    final images = <String>{
      ...richer.imageUrls,
      if (richer.imageUrl != null) richer.imageUrl!,
      ...other.imageUrls,
      if (other.imageUrl != null) other.imageUrl!,
    }.toList();
    return richer.copyWith(
      imageUrl: images.isEmpty ? null : images.first,
      imageUrls: images,
      summary: richer.summary.length >= other.summary.length
          ? richer.summary
          : other.summary,
      body: richer.body.length >= other.body.length ? richer.body : other.body,
    );
  }

  final Map<String, FootballNewsItem> _enrichedCache =
      <String, FootballNewsItem>{};

  /// جلب og:image ومتن مقال حقيقي من صفحة الخبر العامة عند نقص الصورة
  /// أو قصر المتن النظيف، بحدود صارمة ودون تجاوز أي حاجز دفع:
  /// JSON-LD ثم article/main فقط، وبوابة جودة قبل قبول أي متن.
  Future<List<FootballNewsItem>> _enrich(List<FootballNewsItem> items) async {
    final output = <FootballNewsItem>[];
    final pending = <FootballNewsItem>[];
    for (final rawItem in items) {
      final item = _sanitized(rawItem);
      final cached = _enrichedCache[item.id];
      if (cached != null) {
        // كاش الإثراء نفسه يمر بالتنقية؛ الملوث يُعاد جلبه لا يُعرض.
        final cleanCached = _sanitized(cached);
        if (cleanCached.body == cached.body) {
          output.add(cleanCached);
        } else if (item.link.startsWith('http')) {
          pending.add(item);
        } else {
          output.add(item);
        }
      } else if (item.link.startsWith('http') &&
          (item.imageUrl == null ||
              (item.body.length < 160 && item.summary.length < 80))) {
        pending.add(item);
      } else {
        output.add(item);
      }
    }
    // دفعات متوازية محدودة حتى لا تُثقل الشبكة كل دقيقة؛
    // متن القارئ الناقص يُستكمل عند فتح الخبر نفسه.
    for (var i = 0; i < pending.length && i < 18; i += 4) {
      final batch = pending.skip(i).take(4);
      output.addAll(await Future.wait(batch.map(_enrichOne)));
    }
    if (pending.length > 18) output.addAll(pending.skip(18));
    return output;
  }

  Future<FootballNewsItem> _enrichOne(FootballNewsItem rawItem) async {
    final item = _sanitized(rawItem);
    try {
      final html = await _fetchPage(item.link);
      if (html == null) return item;
      final ogImage =
          _metaContent(html, 'og:image') ?? _metaContent(html, 'twitter:image');
      final images = <String>{
        ...item.imageUrls,
        if (item.imageUrl != null) item.imageUrl!,
        if (ogImage != null) _resolveUrl(ogImage, item.link),
      }.where((u) => u.startsWith('http')).toList();
      var body = item.body;
      if (body.length < 280) {
        // متن مقال حقيقي فقط (JSON-LD/article/main) بعد حذف
        // script/nav والقوائم؛ لا جمع لكل <p> في الصفحة كاملة.
        // إن رفضته بوابة الجودة بقي المتن فارغاً وحلّ مقتطف RSS النظيف.
        final extracted = extractArticleBody(html);
        if (extracted.length > body.length) body = extracted;
      }
      final result = item.copyWith(
        imageUrl: images.isEmpty ? null : images.first,
        imageUrls: images,
        body: body,
      );
      _enrichedCache[item.id] = result;
      return result;
    } catch (_) {
      return item;
    }
  }

  /// استخراج متن مقال حقيقي من HTML صفحة صحيفة:
  /// 1) JSON-LD ‏articleBody أولاً (ما لم يكن خلف حاجز دفع)،
  /// 2) فقرات <p> الحقيقية داخل article/main فقط،
  /// بعد حذف script/style/nav/header/footer/aside/form والقوائم والكود.
  /// أي متن ترفضه بوابة الجودة يعود فارغاً فيُستخدم مقتطف RSS النظيف.
  /// لا تجاوز paywall ولا نسخ مقال محمي: سقف طول صارم ومصدر عام فقط.
  static String extractArticleBody(String html) {
    if (html.trim().isEmpty) return '';
    final fromJsonLd = _jsonLdArticleBody(html);
    if (fromJsonLd != null) return fromJsonLd;
    final stripped = _stripChromeContainers(html);
    final scope = _articleScope(stripped);
    if (scope == null) return '';
    final paragraphs = _realParagraphs(scope);
    final joined = _capBody(paragraphs.join('\n\n'));
    return NewsArabicText.isCleanArticleText(joined, minLength: 120)
        ? joined
        : '';
  }

  static String _capBody(String body) {
    if (body.length <= 3200) return body;
    final cut = body.substring(0, 3200);
    final lastBreak = cut.lastIndexOf('\n\n');
    return (lastBreak > 1200 ? cut.substring(0, lastBreak) : cut).trim();
  }

  /// articleBody من JSON-LD؛ null إن غاب أو لم يمر بالبوابة (فتُجرَّب
  /// فقرات article/main)، وفراغ إن كان خلف حاجز دفع فلا يُلتف عليه.
  static String? _jsonLdArticleBody(String html) {
    final scripts = RegExp(
      r'''<script[^>]*type=["']application/ld\+json["'][^>]*>([\s\S]*?)</script>''',
      caseSensitive: false,
    ).allMatches(html);
    for (final script in scripts) {
      Object? decoded;
      try {
        decoded = jsonDecode(script.group(1)!.trim());
      } catch (_) {
        continue;
      }
      for (final node in _jsonLdNodes(decoded)) {
        final rawBody = node['articleBody'];
        if (rawBody is! String || rawBody.trim().isEmpty) continue;
        if (_isPaywalled(node)) return '';
        final cleaned = _capBody(_cleanParagraphs(rawBody));
        final paragraphs = cleaned
            .split(RegExp(r'\n{2,}'))
            .where(
                (paragraph) => NewsArabicText.chromeMarkerCount(paragraph) == 0)
            .join('\n\n');
        // متن JSON-LD قصير/ملوث لا يمنع تجربة فقرات article/main
        // الحقيقية؛ بوابة الجودة نفسها تحكم الناتج النهائي.
        if (NewsArabicText.isCleanArticleText(paragraphs, minLength: 120)) {
          return paragraphs;
        }
        continue;
      }
    }
    return null;
  }

  static Iterable<Map<String, dynamic>> _jsonLdNodes(Object? value) sync* {
    if (value is Map) {
      final map = value.map((key, entry) => MapEntry(key.toString(), entry));
      yield map;
      for (final entry in map.values) {
        yield* _jsonLdNodes(entry);
      }
    } else if (value is List) {
      for (final entry in value) {
        yield* _jsonLdNodes(entry);
      }
    }
  }

  static bool _isPaywalled(Map<String, dynamic> node) {
    if (node['isAccessibleForFree'] == false ||
        node['isAccessibleForFree'] == 'False') {
      return true;
    }
    final parts = node['hasPart'];
    if (parts is Map && parts['isAccessibleForFree'] == false) return true;
    if (parts is List) {
      return parts
          .any((part) => part is Map && part['isAccessibleForFree'] == false);
    }
    return false;
  }

  /// حذف حاويات الكود وواجهة الموقع قبل أي استخراج فقرات:
  /// script/style/nav/header/footer/aside/form والقوائم والجداول
  /// والعناصر ذات class/id يدل على قائمة/اشتراك/إعلان/طقس/يانصيب.
  static String _stripChromeContainers(String html) {
    var text = html;
    const containers = <String>[
      'script',
      'style',
      'noscript',
      'iframe',
      'svg',
      'nav',
      'header',
      'footer',
      'aside',
      'form',
      'button',
      'select',
      'textarea',
      'ul',
      'ol',
      'table',
      'figure',
    ];
    for (final tag in containers) {
      text = text.replaceAll(
        RegExp('<$tag\\b[^>]*>[\\s\\S]*?</$tag\\s*>', caseSensitive: false),
        ' ',
      );
      // وسم مفتوح بلا إغلاق (صفحة مقطوعة عند سقف الجلب): احذف ذيله.
      text = text.replaceAll(
        RegExp('<$tag\\b[^>]*>[\\s\\S]*\$', caseSensitive: false),
        ' ',
      );
    }
    text = text.replaceAll(
        RegExp(r'<(?:input|link|meta)\b[^>]*>', caseSensitive: false), ' ');
    return _removeChromeAttrElements(text);
  }

  static const List<String> _chromeAttrHints = <String>[
    'menu',
    'nav',
    'sidebar',
    'footer',
    'header',
    'cookie',
    'newsletter',
    'subscribe',
    'subscription',
    'paywall',
    'advert',
    'promo',
    'related',
    'most-read',
    'most_read',
    'social',
    'share',
    'weather',
    'lottery',
    'breadcrumb',
    'pagination',
    'toolbar',
    'popup',
    'modal',
    'banner',
  ];

  /// حذف عناصر div/section ذات class/id لواجهة الموقع مع موازنة
  /// الوسوم المتداخلة من نفس النوع حتى لا يُبتلع المقال أو يبقى ذيل قائمة.
  static String _removeChromeAttrElements(String html) {
    var text = html;
    for (final tag in const <String>['div', 'section']) {
      var guard = 0;
      while (guard++ < 200) {
        final opening = RegExp('<$tag\\b[^>]*>', caseSensitive: false)
            .allMatches(text)
            .firstWhere(
          (match) {
            final attrs = match.group(0)!.toLowerCase();
            final classOrId = RegExp(r'''(?:class|id)=["']([^"']*)["']''')
                .firstMatch(attrs)
                ?.group(1);
            if (classOrId == null) return false;
            // حاوية متن مقال صريحة لا تُحذف ولو حملت كلمة عابرة.
            if (classOrId.contains('article-body') ||
                classOrId.contains('article__body') ||
                classOrId.contains('story-body') ||
                classOrId.contains('entry-content') ||
                classOrId.contains('post-content')) {
              return false;
            }
            return _isChromeAttr(classOrId);
          },
          orElse: () => RegExp('').firstMatch('')!,
        );
        if (opening.group(0)!.isEmpty) break;
        final end = _matchingCloseEnd(text, tag, opening.end);
        if (end == null) break;
        text = text.replaceRange(opening.start, end, ' ');
      }
    }
    return text;
  }

  static bool _isChromeAttr(String classOrId) {
    final tokens = classOrId.split(RegExp(r'[-_\s]+')).toSet();
    for (final hint in _chromeAttrHints) {
      if (hint == 'nav') {
        if (tokens.contains('nav') ||
            tokens.contains('subnav') ||
            tokens.contains('navbar') ||
            classOrId.contains('nav-') ||
            classOrId.contains('-nav')) {
          return true;
        }
      } else if (hint == 'share') {
        // «shared-content» حاوية مقال محتملة، لا زر مشاركة.
        if (tokens.contains('share') ||
            tokens.contains('sharing') ||
            classOrId.contains('share-')) {
          return true;
        }
      } else if (classOrId.contains(hint)) {
        return true;
      }
    }
    return false;
  }

  /// نهاية وسم الإغلاق الموازن لوسم فتح بدأ محتواه عند [contentStart].
  static int? _matchingCloseEnd(String html, String tag, int contentStart) {
    final pattern = RegExp('<(/?)$tag\\b[^>]*>', caseSensitive: false);
    var depth = 1;
    for (final match in pattern.allMatches(html, contentStart)) {
      final isClose = match.group(1) == '/';
      final selfClosing = match.group(0)!.endsWith('/>');
      if (isClose) {
        depth--;
        if (depth == 0) return match.end;
      } else if (!selfClosing) {
        depth++;
      }
    }
    return null;
  }

  /// نطاق المقال: أغنى <article> فقراتٍ، ثم <main>، ثم حاوية متن
  /// صريحة (itemprop/class)؛ لا نطاق = لا متن (مقتطف RSS هو البديل).
  static String? _articleScope(String html) {
    String? richest(String tag) {
      String? best;
      var bestLength = 0;
      for (final opening
          in RegExp('<$tag\\b[^>]*>', caseSensitive: false).allMatches(html)) {
        final end = _matchingCloseEnd(html, tag, opening.end);
        if (end == null) continue;
        final inner = html.substring(opening.end, end);
        final paragraphLength = _realParagraphs(inner)
            .fold<int>(0, (sum, paragraph) => sum + paragraph.length);
        if (paragraphLength > bestLength) {
          bestLength = paragraphLength;
          best = inner;
        }
      }
      return bestLength >= 120 ? best : null;
    }

    final article = richest('article');
    if (article != null) return article;
    final main = richest('main');
    if (main != null) return main;
    for (final tag in const <String>['div', 'section']) {
      for (final opening
          in RegExp('<$tag\\b[^>]*>', caseSensitive: false).allMatches(html)) {
        final attrs = opening.group(0)!.toLowerCase();
        final isBodyContainer = attrs.contains('itemprop="articlebody"') ||
            attrs.contains("itemprop='articlebody'") ||
            RegExp(r'''(?:class|id)=["'][^"']*(?:article-body|article__body|story-body|entry-content|post-content)[^"']*["']''')
                .hasMatch(attrs);
        if (!isBodyContainer) continue;
        final end = _matchingCloseEnd(html, tag, opening.end);
        if (end != null) return html.substring(opening.end, end);
      }
    }
    return null;
  }

  /// فقرات حقيقية فقط داخل النطاق: طويلة بما يكفي، جُمل لا قوائم،
  /// بلا كود ولا عبارات واجهة موقع، وبلا تكرار.
  static List<String> _realParagraphs(String scopeHtml) {
    final seen = <String>{};
    final paragraphs = <String>[];
    for (final match
        in RegExp(r'<p\b[^>]*>([\s\S]*?)</p\s*>', caseSensitive: false)
            .allMatches(scopeHtml)) {
      final paragraph = _clean(match.group(1)!);
      if (paragraph.length < 55) continue;
      if (paragraph.split(RegExp(r'\s+')).length < 9) continue;
      if (NewsArabicText.chromeMarkerCount(paragraph) > 0) continue;
      if (!NewsArabicText.isCleanParagraph(paragraph)) continue;
      // توقيع/مصدر صورة/تاريخ وحده ليس فقرة مقال.
      final lower = paragraph.toLowerCase();
      if (lower.startsWith('photograph:') ||
          lower.startsWith('photo:') ||
          lower.startsWith('image:') ||
          lower.startsWith('credit:')) {
        continue;
      }
      if (!seen.add(paragraph)) continue;
      paragraphs.add(paragraph);
      if (paragraphs.length >= 10) break;
    }
    return paragraphs;
  }

  Future<String?> _fetchPage(String url) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 6)
      ..userAgent =
          'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/120 Mobile Safari/537.36';
    try {
      final request = await client.getUrl(Uri.parse(url));
      request.headers.set(HttpHeaders.acceptHeader, 'text/html');
      final response =
          await request.close().timeout(const Duration(seconds: 9));
      if (response.statusCode < 200 || response.statusCode >= 400) {
        await response.drain<void>().catchError((_) {});
        return null;
      }
      final bytes = <int>[];
      await for (final chunk in response) {
        bytes.addAll(chunk);
        if (bytes.length > 900 * 1024) break;
      }
      return utf8.decode(bytes, allowMalformed: true);
    } finally {
      client.close(force: true);
    }
  }

  static String? _metaContent(String html, String property) {
    final patterns = <RegExp>[
      RegExp(
          '<meta[^>]*(?:property|name)=["\']$property["\'][^>]*content=["\']([^"\']+)["\']',
          caseSensitive: false),
      RegExp(
          '<meta[^>]*content=["\']([^"\']+)["\'][^>]*(?:property|name)=["\']$property["\']',
          caseSensitive: false),
    ];
    for (final pattern in patterns) {
      final match = pattern.firstMatch(html);
      if (match != null) return _decodeEntities(match.group(1)!);
    }
    return null;
  }

  static String _resolveUrl(String url, String base) {
    final trimmed = _decodeEntities(url).trim();
    if (trimmed.startsWith('//')) return 'https:$trimmed';
    final parsed = Uri.tryParse(trimmed);
    if (parsed != null && parsed.hasScheme) return trimmed;
    final baseUri = Uri.tryParse(base);
    if (baseUri == null) return trimmed;
    return baseUri.resolve(trimmed).toString();
  }

  List<FootballNewsItem> _detectFresh(List<FootballNewsItem> items) {
    Set<String> seen;
    try {
      final raw = _settings.get(_seenKey);
      seen = raw is List ? raw.map((e) => e.toString()).toSet() : <String>{};
    } catch (_) {
      seen = <String>{};
    }
    final fresh = items.where((item) => !seen.contains(item.id)).toList();
    final updated = <String>{...seen, ...items.map((e) => e.id)}.toList();
    unawaited(_settings.put(
        _seenKey,
        updated.length > 600
            ? updated.sublist(updated.length - 600)
            : updated));
    if (!_seededSeen) {
      // أول جلب يبذر المعروف حتى لا تنهال إشعارات عن أخبار قديمة.
      _seededSeen = true;
      return const <FootballNewsItem>[];
    }
    return fresh;
  }

  Future<void> _notifyFresh(List<FootballNewsItem> fresh) async {
    final current = prefs;
    if (!current.notificationsEnabled) return;
    for (final item in fresh.where(current.accepts).take(5)) {
      try {
        await _channel
            .invokeMethod<bool>('showNewsNotification', <String, dynamic>{
          'id': item.id.hashCode & 0x7fffffff,
          'title': '${item.source} • أخبار كرة القدم',
          'body': item.displayTitle,
        });
      } catch (_) {
        // المنصة قد لا تدعم القناة (تلفاز/اختبار)؛ الخبر يبقى في القسم.
      }
    }
  }

  Future<String> _fetch(String url) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8)
      ..userAgent = 'AramTV-News/1.0';
    try {
      final request = await client.getUrl(Uri.parse(url));
      request.headers.set(HttpHeaders.acceptHeader,
          'application/rss+xml, application/atom+xml, application/xml, text/xml');
      final response =
          await request.close().timeout(const Duration(seconds: 12));
      if (response.statusCode < 200 || response.statusCode >= 400) {
        await response.drain<void>().catchError((_) {});
        throw HttpException('HTTP ${response.statusCode}');
      }
      final bytes = <int>[];
      await for (final chunk in response) {
        bytes.addAll(chunk);
        if (bytes.length > 2 * 1024 * 1024) break;
      }
      return utf8.decode(bytes, allowMalformed: true);
    } finally {
      client.close(force: true);
    }
  }

  /// ترميز خبر عربي جاهز للكاش المحلي؛ المتن المحفوظ مقتطف محدود
  /// لا مقال كامل، والصور/العنوان/الملخص كما ستُعرض.
  static Map<String, dynamic> encodeCacheEntry(FootballNewsItem item) =>
      <String, dynamic>{
        'id': item.id,
        'source': item.source,
        'title': item.title,
        'summary': item.summary,
        'link': item.link,
        'publishedAt': item.publishedAt.toIso8601String(),
        'imageUrl': item.imageUrl,
        'imageUrls': item.imageUrls,
        'body':
            item.body.length > 1600 ? item.body.substring(0, 1600) : item.body,
      };

  /// فك خبر من الكاش؛ أي مدخل ناقص/ملوث/غير عربي/بلا صورة يُرفض
  /// فلا يعرض الكاش ما ترفضه بوابة العرض الشبكية نفسها.
  static FootballNewsItem? decodeCacheEntry(Object? raw) {
    if (raw is! Map) return null;
    try {
      final item = FootballNewsItem(
        id: (raw['id'] ?? '').toString(),
        source: (raw['source'] ?? '').toString(),
        title: (raw['title'] ?? '').toString(),
        summary: (raw['summary'] ?? '').toString(),
        link: (raw['link'] ?? '').toString(),
        publishedAt: DateTime.tryParse((raw['publishedAt'] ?? '').toString()) ??
            DateTime.now(),
        imageUrl: raw['imageUrl']?.toString(),
        imageUrls: raw['imageUrls'] is List
            ? (raw['imageUrls'] as List).map((e) => e.toString()).toList()
            : const <String>[],
        body: (raw['body'] ?? '').toString(),
      );
      if (item.id.isEmpty || item.source.isEmpty) return null;
      if (FootballNewsService.logoDomainFor(item.source) == null) return null;
      return FootballNewsFilter.isDisplayable(item) ? item : null;
    } catch (_) {
      return null;
    }
  }

  List<FootballNewsItem> _loadCachedItems() {
    try {
      final raw = _settings.get(arabicCacheKey);
      if (raw is List) {
        return raw
            .map(decodeCacheEntry)
            .whereType<FootballNewsItem>()
            .take(80)
            .toList(growable: false);
      }
    } catch (_) {}
    return const <FootballNewsItem>[];
  }

  void _saveCachedItems(List<FootballNewsItem> items) {
    try {
      unawaited(_settings.put(
        arabicCacheKey,
        items.take(80).map(encodeCacheEntry).toList(growable: false),
      ));
    } catch (_) {}
  }

  /// استكمال متن القارئ الداخلي عند الحاجة فقط: متن الخلاصة العربي
  /// النظيف يكفي غالباً؛ إن قصر جُلب مقتطف نظيف محدود من صفحة الخبر
  /// العامة ببوابة النظافة نفسها، دون متصفح خارجي ودون تجاوز حاجز دفع.
  /// عند الفشل يبقى ملخص الخلاصة الجاهز.
  Future<FootballNewsItem> loadReaderBody(FootballNewsItem item) async {
    final clean = _sanitized(item);
    if (clean.body.length >= 280 || !clean.link.startsWith('http')) {
      return clean;
    }
    final enriched = await _enrichOne(clean);
    return enriched.body.length > clean.body.length ? enriched : clean;
  }

  /// تحليل RSS 2.0 وAtom دون اعتماديات خارجية.
  static List<FootballNewsItem> parseFeed(String xml, String source) {
    final items = <FootballNewsItem>[];
    final blocks = <String>[
      ...RegExp(r'<item[\s>][\s\S]*?</item>', caseSensitive: false)
          .allMatches(xml)
          .map((m) => m.group(0)!),
      ...RegExp(r'<entry[\s>][\s\S]*?</entry>', caseSensitive: false)
          .allMatches(xml)
          .map((m) => m.group(0)!),
    ];
    for (final block in blocks) {
      final title = _clean(_tag(block, 'title'));
      if (title.isEmpty) continue;
      var link = _decodeEntities(_tag(block, 'link')).trim();
      if (link.isEmpty || !link.startsWith('http')) {
        link = RegExp(r'<link[^>]*href="([^"]+)"', caseSensitive: false)
                .firstMatch(block)
                ?.group(1) ??
            '';
      }
      // مقتطف الخلاصة هو البديل النظيف؛ إن كان ملوثاً بكود/قوائم
      // يُفرَّغ ولا يُعرض.
      final summary = cleanSnippet(_stripSourcePrefix(_clean(
        _tag(block, 'description').isNotEmpty
            ? _tag(block, 'description')
            : _tag(block, 'summary'),
      )));
      final dateText = _tag(block, 'pubDate').isNotEmpty
          ? _tag(block, 'pubDate')
          : (_tag(block, 'published').isNotEmpty
              ? _tag(block, 'published')
              : _tag(block, 'updated'));
      // كل مرشحات الصورة: media/enclosure وimg بـsrc/srcset/data-src،
      // بعلامتي اقتباس، مع حل الروابط النسبية على رابط الخبر.
      final decodedBlock = _decodeEntities(block);
      final imageCandidates = <String>{};
      void addCandidate(String? raw) {
        if (raw == null || raw.trim().isEmpty) return;
        final resolved = _resolveUrl(raw.trim(), link);
        if (resolved.startsWith('http')) imageCandidates.add(resolved);
      }

      for (final m in RegExp(
              "<(?:media:content|media:thumbnail|enclosure)[^>]*url=[\"']([^\"']+)[\"']",
              caseSensitive: false)
          .allMatches(block)) {
        addCandidate(m.group(1));
      }
      for (final m in RegExp(
              "<img[^>]*(?:data-src|data-original|src)=[\"']([^\"']+)[\"']",
              caseSensitive: false)
          .allMatches(decodedBlock)) {
        addCandidate(m.group(1));
      }
      for (final m in RegExp("srcset=[\"']([^\"']+)[\"']", caseSensitive: false)
          .allMatches(decodedBlock)) {
        final parts = m.group(1)!.split(',');
        if (parts.isNotEmpty) {
          addCandidate(parts.last.trim().split(RegExp(r'\s+')).first);
          addCandidate(parts.first.trim().split(RegExp(r'\s+')).first);
        }
      }
      final images = imageCandidates.toList();
      // نص الخبر المتاح في الخلاصة نفسها لقارئ داخلي، دون جلب مقال
      // كامل محمي أو تجاوز أي حاجز دفع.
      final rawBody = _tag(block, 'content:encoded').isNotEmpty
          ? _tag(block, 'content:encoded')
          : _tag(block, 'content');
      // تنقية وبوابة جودة على متن content:encoded نفسه؛ الملوث
      // يُرفض كاملاً ويبقى مقتطف الخلاصة النظيف بديلاً في القارئ.
      // مقتطف محدود دائماً لا نسخ مقال محمي كامل.
      final body = _capBody(cleanArticleBody(_cleanParagraphs(rawBody)));
      final guid = _clean(_tag(block, 'guid'));
      items.add(FootballNewsItem(
        id: guid.isNotEmpty
            ? guid
            : (link.isNotEmpty ? link : '$source|$title'),
        source: source,
        title: title,
        summary: summary.length > 900 ? summary.substring(0, 900) : summary,
        link: link,
        publishedAt: _parseDate(dateText) ?? DateTime.now(),
        imageUrl: images.isEmpty ? null : images.first,
        imageUrls: images,
        body: body,
      ));
    }
    return items;
  }

  /// حذف توقيع المصدر من أول الملخص («هاي كورة :»/«كووورة :»)
  /// فالاسم والشعار ظاهران أصلاً بجانب الخبر.
  static String _stripSourcePrefix(String text) {
    var result = text.trim();
    result = result.replaceFirst(
      RegExp(
          r'^(?:هاي كورة|كووورة|مدريد|برشلونة)\s*[:：]\s*(?:«\s*(?:هاي كورة|كووورة)\s*»\s*)?'),
      '',
    );
    result = result.replaceFirst(
      RegExp(r'^«\s*(?:هاي كورة|كووورة)\s*»\s*[:：-]?\s*'),
      '',
    );
    return result.trim();
  }

  static String _tag(String block, String name) {
    final match =
        RegExp('<$name(?:\\s[^>]*)?>([\\s\\S]*?)</$name>', caseSensitive: false)
            .firstMatch(block);
    return match?.group(1) ?? '';
  }

  /// فك كيانات HTML أولاً ثم تجريد الوسوم، حتى لا تظهر وسوم مشفرة
  /// مثل &lt;b&gt; كنص مرئي في الخبر.
  static String _decodeEntities(String raw) {
    var text = raw
        .replaceAll(RegExp(r'<!\[CDATA\[|\]\]>'), '')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>');
    text = text.replaceAllMapped(
      RegExp(r'&#(\d+);'),
      (m) => String.fromCharCode(int.tryParse(m.group(1)!) ?? 32),
    );
    text = text.replaceAllMapped(
      RegExp(r'&#x([0-9a-fA-F]+);'),
      (m) => String.fromCharCode(int.tryParse(m.group(1)!, radix: 16) ?? 32),
    );
    return text.replaceAll('&amp;', '&');
  }

  static String _clean(String raw) {
    var text = _decodeEntities(raw);
    // حذف محتوى script/style/nav والقوائم أولاً، لا وسومها فقط؛
    // فكود الصفحة وقوائمها لا يتحولان إلى «نص خبر».
    text = _stripChromeContainers(text);
    // جولتان: وسوم حقيقية، ثم وسوم ظهرت بعد فك الكيانات.
    text = text.replaceAll(RegExp(r'<[^>]+>'), ' ');
    text = _decodeEntities(text);
    text = _stripChromeContainers(text).replaceAll(RegExp(r'<[^>]+>'), ' ');
    return text
        .replaceAll(RegExp(r'https?://\S+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAllMapped(RegExp(r'\s+([.,!?;:])'), (m) => m.group(1)!)
        .trim();
  }

  /// تجريد HTML مع الحفاظ على فواصل الفقرات لقارئ الخبر.
  /// تُطبَّق على content:encoded أيضاً: حذف script/nav والقوائم قبل
  /// أي استخراج، وحذف كل فقرة ملوثة بكود/قوائم موقع وحدها.
  static String _cleanParagraphs(String raw) {
    var text = _stripChromeContainers(_decodeEntities(raw));
    // إن وُجدت فقرات <p> فهي المتن؛ ما خارجها (قوائم/روابط) يُهمل.
    final paragraphTags =
        RegExp(r'<p\b[^>]*>([\s\S]*?)</p\s*>', caseSensitive: false)
            .allMatches(text)
            .map((match) => match.group(1)!)
            .toList();
    final chunks = paragraphTags.isNotEmpty
        ? paragraphTags
        : <String>[
            text.replaceAll(
                RegExp(r'</div>|<br\s*/?>', caseSensitive: false), '\n\n')
          ];
    final paragraphs = <String>[];
    for (final chunk in chunks) {
      for (final piece in chunk.split(RegExp(r'\n{2,}'))) {
        var paragraph = _stripSourcePrefix(_clean(piece));
        // عناوين أقسام داخل المتن («الموجز:»/«التفاصيل:») لا خبر.
        paragraph = paragraph
            .replaceFirst(RegExp(r'^(?:الموجز|التفاصيل)\s*[:：]\s*'), '')
            .trim();
        if (paragraph.length <= 2) continue;
        if (paragraph == 'الموجز' || paragraph == 'التفاصيل') continue;
        if (!NewsArabicText.isCleanParagraph(paragraph)) continue;
        paragraphs.add(paragraph);
      }
    }
    return paragraphs.join('\n\n').trim();
  }

  static DateTime? _parseDate(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return null;
    final iso = DateTime.tryParse(text);
    if (iso != null) return iso.toLocal();
    // RFC 822: Mon, 21 Dec 2026 03:00:00 GMT / +0300
    final match = RegExp(
            r'(\d{1,2})\s+(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)\s+(\d{4})\s+(\d{1,2}):(\d{2})(?::(\d{2}))?\s*([+-]\d{4}|GMT|UTC)?')
        .firstMatch(text);
    if (match == null) return null;
    const months = <String, int>{
      'Jan': 1,
      'Feb': 2,
      'Mar': 3,
      'Apr': 4,
      'May': 5,
      'Jun': 6,
      'Jul': 7,
      'Aug': 8,
      'Sep': 9,
      'Oct': 10,
      'Nov': 11,
      'Dec': 12,
    };
    var offset = Duration.zero;
    final zone = match.group(7) ?? 'GMT';
    if (zone.startsWith('+') || zone.startsWith('-')) {
      final sign = zone.startsWith('-') ? -1 : 1;
      offset = Duration(
        hours: sign * int.parse(zone.substring(1, 3)),
        minutes: sign * int.parse(zone.substring(3, 5)),
      );
    }
    return DateTime.utc(
      int.parse(match.group(3)!),
      months[match.group(2)]!,
      int.parse(match.group(1)!),
      int.parse(match.group(4)!),
      int.parse(match.group(5)!),
      int.parse(match.group(6) ?? '0'),
    ).subtract(offset).toLocal();
  }
}
