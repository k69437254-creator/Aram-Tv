import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:hive/hive.dart';

import '../assistant/gemini_key_pool.dart';
import 'news_arabic_text.dart';
import 'news_translator.dart';

/// خبر كرة قدم واحد من خلاصة RSS رسمية/عامة لصحيفة رياضية.
/// يُعرض العنوان ومقتطف قصير فقط مع رابط المصدر؛ لا تُنسخ المقالات.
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
    this.translatedTitle,
    this.translatedSummary,
    this.translatedBody,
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

  /// نص الخبر المتاح في الخلاصة (content:encoded) مجرّداً من HTML.
  final String body;
  final String? translatedTitle;
  final String? translatedSummary;
  final String? translatedBody;

  /// شرط ثابت: لا يُعرض نص أجنبي خام أبداً؛ قبل اكتمال الترجمة
  /// يظهر مؤشر عربي، ولا يمر إلا النص العربي أو المترجم.
  /// وبوابة جودة أخيرة عند العرض: أي متن فيه كود/قوائم موقع/رموز
  /// (من كاش ملوث مثلاً) يُحجب ولا يظهر مشوهاً أبداً.
  String get displayTitle =>
      NewsArabicText.cleanIfPasses(translatedTitle, source: title) ??
      (NewsTranslator.isArabic(title) &&
              NewsArabicText.isCleanArticleText(title,
                  allowSingleChromeMarker: true)
          ? NewsArabicText.clean(title)
          : 'جارٍ ترجمة الخبر…');
  String get displaySummary =>
      NewsArabicText.cleanIfPasses(translatedSummary, source: summary) ??
      (NewsTranslator.isArabic(summary) &&
              NewsArabicText.isCleanArticleText(summary,
                  allowSingleChromeMarker: true)
          ? NewsArabicText.clean(summary)
          : '');
  // الأرقام/الجنس يُفحصان وقت الترجمة مقابل النص المرسل بالضبط؛
  // عند العرض تكفي بوابة الكود/القوائم/العربية حتى لا يُحجب متن سليم.
  String get displayBody =>
      (translatedBody?.trim() == 'جارٍ ترجمة الخبر…'
          ? 'جارٍ ترجمة الخبر…'
          : NewsArabicText.cleanIfPasses(translatedBody)) ??
      (NewsTranslator.isArabic(body) &&
              NewsArabicText.isCleanArticleText(body,
                  allowSingleChromeMarker: true)
          ? NewsArabicText.clean(body)
          : '');

  /// ما يقرأه القارئ الداخلي: المتن النظيف المترجم، فإن تعذّر فمقتطف
  /// خلاصة RSS النظيف المترجم، ولا يُعرض متن ملوث أو مشوه أبداً.
  String get displayReaderBody =>
      displayBody.isNotEmpty ? displayBody : displaySummary;
  bool get isTranslated =>
      NewsArabicText.cleanIfPasses(translatedTitle, source: title) != null ||
      NewsTranslator.isArabic(title);
  bool get isRealMadrid => FootballNewsFilter.mentionsRealMadrid(this);
  bool get isBarcelona => FootballNewsFilter.mentionsBarcelona(this);

  FootballNewsItem copyWith({
    String? translatedTitle,
    String? translatedSummary,
    String? translatedBody,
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
        translatedTitle: translatedTitle ?? this.translatedTitle,
        translatedSummary: translatedSummary ?? this.translatedSummary,
        translatedBody: translatedBody ?? this.translatedBody,
      );
}

class FootballNewsSource {
  const FootballNewsSource(this.name, this.feedUrl);
  final String name;
  final String feedUrl;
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
      !isOtherSport(item) && score(item) > 0;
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

  static const sources = <FootballNewsSource>[
    FootballNewsSource(
        'ماركا', 'https://www.marca.com/rss/googlenews/portada.xml'),
    FootballNewsSource(
        'موندو ديبورتيفو', 'https://www.mundodeportivo.com/feed/rss/home/'),
    FootballNewsSource(
        'سبورت', 'https://www.sport.es/es/rss/last-news/news.xml'),
    FootballNewsSource('سكاي سبورتس', 'https://www.skysports.com/rss/12040'),
    FootballNewsSource('الغارديان', 'https://www.theguardian.com/football/rss'),
    FootballNewsSource(
        'بي بي سي سبورت', 'https://feeds.bbci.co.uk/sport/football/rss.xml'),
    FootballNewsSource('ESPN', 'https://www.espn.com/espn/rss/soccer/news'),
  ];

  static const _channel = MethodChannel('aramtv/news_notifications');
  static const _prefsKey = 'football_news_prefs_v1';
  static const _seenKey = 'football_news_seen_v1';
  // v3: إهمال كاش v2 الملوث بكود صفحات الصحف وقوائم المواقع وترجمات
  // مشوهة؛ لا يُقرأ المفتاح القديم أصلاً وتُعاد الترجمة من متن نظيف.
  static const translationCacheKey = 'football_news_translations_v3';
  static const _translationKey = translationCacheKey;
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
    _timer ??= Timer.periodic(const Duration(minutes: 1), (_) => refresh());
    unawaited(refresh());
  }

  Future<List<FootballNewsItem>> refresh() async {
    if (_loading) return _items;
    _loading = true;
    try {
      final results = await Future.wait(
        sources.map((source) async {
          try {
            final xml = await _fetch(source.feedUrl);
            return parseFeed(xml, source.name);
          } catch (_) {
            return const <FootballNewsItem>[];
          }
        }),
      );
      // خبر واحد مكتمل: نفس القصة من صحف متعددة تُدمج في خبر واحد
      // بأغنى متن وصورة، لا تُقسَّم على عدة أخبار متكررة.
      final merged = <String, FootballNewsItem>{};
      for (final list in results) {
        for (final rawItem in list) {
          if (!FootballNewsFilter.isRelevant(rawItem)) continue;
          // تنقية قبل الدمج: متن ملوث طويل لا يفوز على متن نظيف.
          final item = _sanitized(rawItem);
          final key = storyKey(item);
          final existing = merged[key];
          merged[key] = existing == null ? item : _mergeStory(existing, item);
        }
      }
      // إكمال الصورة والمتن من صفحة الخبر العامة عند نقصهما،
      // ثم أخبار بلا صورة تُتجاهل تماماً: لا قائمة ولا إشعارات.
      final enriched = await _enrich(merged.values.toList());
      merged
        ..clear()
        ..addEntries(enriched
            .where((item) =>
                item.imageUrl != null && item.imageUrl!.startsWith('http'))
            .map((item) => MapEntry(storyKey(item), item)));
      var items = merged.values.toList()
        ..sort((a, b) {
          final byScore = FootballNewsFilter.score(b)
              .compareTo(FootballNewsFilter.score(a));
          if (byScore != 0 &&
              (FootballNewsFilter.score(a) >= 100 ||
                  FootballNewsFilter.score(b) >= 100)) {
            // التركيز على ريال/برشلونة دون دفن الأخبار الأحدث تماماً:
            // داخل نفس الفئة الأحدث أولاً.
            final aFocus = FootballNewsFilter.score(a) >= 100;
            final bFocus = FootballNewsFilter.score(b) >= 100;
            if (aFocus != bFocus) return aFocus ? -1 : 1;
          }
          return b.publishedAt.compareTo(a.publishedAt);
        });
      items = items.take(120).toList(growable: false);
      // عرض فوري بمؤشر ترجمة عربي (لا نص خام)، ثم ترجمة تدريجية
      // تُبث على دفعات حتى يكتمل كل خبر معروض.
      items = _applyCachedTranslations(items);
      final fresh = _detectFresh(items);
      _items = items;
      if (!_controller.isClosed) _controller.add(items);
      items = await _translate(items, onProgress: (updated) {
        _items = updated;
        if (!_controller.isClosed) _controller.add(updated);
      });
      _items = items;
      if (!_controller.isClosed) _controller.add(items);
      await _notifyFresh(
        fresh
            .map((f) => items.firstWhere((e) => e.id == f.id, orElse: () => f))
            .where((e) => e.isTranslated)
            .toList(),
      );
      return items;
    } finally {
      _loading = false;
    }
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
  /// أو دمج أو ترجمة، فلا يتسرب كود صفحة الصحيفة إلى القارئ.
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
          (item.imageUrl == null || item.body.length < 280)) {
        pending.add(item);
      } else {
        output.add(item);
      }
    }
    // دفعات متوازية محدودة حتى لا تُثقل الشبكة كل دقيقة.
    for (var i = 0; i < pending.length && i < 36; i += 6) {
      final batch = pending.skip(i).take(6);
      output.addAll(await Future.wait(batch.map(_enrichOne)));
    }
    if (pending.length > 36) output.addAll(pending.skip(36));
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

  Map<String, dynamic> _translationCache() {
    try {
      final raw = _settings.get(_translationKey);
      if (raw is Map) {
        return raw.map((k, v) => MapEntry(k.toString(), v));
      }
    } catch (_) {}
    return <String, dynamic>{};
  }

  List<FootballNewsItem> _applyCachedTranslations(
      List<FootballNewsItem> items) {
    final cache = _translationCache();
    return items.map((rawItem) {
      final item = _sanitized(rawItem);
      final cached = cache[item.id];
      if (cached is Map) {
        // كاش ملوث (كود/قوائم/ترجمة مشوهة) يُسقط ولا يُعرض؛
        // يُعاد بناؤه من متن نظيف في دورة الترجمة التالية.
        return FootballNewsItem(
          id: item.id,
          source: item.source,
          title: item.title,
          summary: item.summary,
          link: item.link,
          publishedAt: item.publishedAt,
          imageUrl: item.imageUrl,
          imageUrls: item.imageUrls,
          body: item.body,
          translatedTitle: NewsArabicText.cleanIfPasses(cached['t']?.toString(),
              source: item.title),
          translatedSummary: NewsArabicText.cleanIfPasses(
              cached['s']?.toString(),
              source: item.summary),
          translatedBody: NewsArabicText.cleanIfPasses(cached['b']?.toString()),
        );
      }
      return item;
    }).toList(growable: false);
  }

  void _cacheTranslation(FootballNewsItem item) {
    final cache = _translationCache();
    // لا يُحفظ في الكاش إلا ما مرّ ببوابة الجودة؛ الفشل لا يُخزَّن
    // حتى تُعاد المحاولة من متن نظيف في التحديث التالي.
    final previous = cache[item.id];
    String keep(String key, String? value, {String? source}) {
      final clean = NewsArabicText.cleanIfPasses(value, source: source);
      if (clean != null && clean.isNotEmpty) return clean;
      if (previous is Map) {
        return NewsArabicText.cleanIfPasses(previous[key]?.toString(),
                source: source) ??
            '';
      }
      return '';
    }

    cache[item.id] = <String, dynamic>{
      't': keep('t', item.translatedTitle, source: item.title),
      's': keep('s', item.translatedSummary, source: item.summary),
      'b': keep('b', item.translatedBody),
    };
    // كاش محدود حتى لا يتضخم التخزين.
    while (cache.length > 400) {
      cache.remove(cache.keys.first);
    }
    unawaited(_settings.put(_translationKey, cache));
  }

  /// أسلوب ترجمة Gemini الموحد: صحفي دقيق غير حرفي، أسماء عربية،
  /// أرقام/نتائج كما هي، ومراعاة جنس المذكور مذكراً أو مؤنثاً.
  static const _geminiArabicStyle =
      'بصياغة صحفية عربية دقيقة ومترابطة، لا ترجمة حرفية مشوهة ولا كلمات '
      'مبعثرة. اكتب أسماء الفرق واللاعبين والمدربين والملاعب بالعربية فقط '
      '(ريال مدريد، برشلونة، مبابي، كورتوا، أليغري، ديبورتيفو) دون أي كلمة '
      'أجنبية إطلاقاً. حافظ على الأرقام والنتائج والتواريخ والدقائق كما هي '
      'تماماً دون تغيير أو حذف. راعِ جنس المذكور بدقة: اللاعب أو المدرب '
      'المذكر يُوصف ويُخاطب بصيغة المذكر (هو، قال، سجّل، أنتَ) ولا يُخاطب '
      'أبداً بصيغة المؤنث، والمؤنث بصيغته الصحيحة. لا تضف معلومة غير '
      'موجودة، ولا تذكر كوداً أو روابط أو قوائم موقع أو رموزاً برمجية.';

  /// ترجمة عربية إلزامية لكل خبر من متن نظيف فقط: كاش محلي، ثم Gemini
  /// إن حُقنت مفاتيحه تحسيناً، ثم ML Kit على الجهاز دون أي مفتاح.
  /// كل ناتج يمر ببوابة الجودة؛ الفاشل لا يُعرض ولا يُحفظ في الكاش،
  /// ويبقى مؤشر «جارٍ ترجمة الخبر…» بدل النص الخام أو المشوه.
  Future<List<FootballNewsItem>> _translate(
    List<FootballNewsItem> items, {
    void Function(List<FootballNewsItem>)? onProgress,
  }) async {
    var output = _applyCachedTranslations(items);
    if (GeminiKeyPool.instance.hasKeys) {
      output = await _translateWithGemini(output);
      onProgress?.call(output);
    }
    for (var i = 0; i < output.length; i++) {
      final item = output[i];
      final summaryDone = item.summary.isEmpty ||
          NewsTranslator.isArabic(item.summary) ||
          NewsArabicText.cleanIfPasses(item.translatedSummary,
                  source: item.summary) !=
              null;
      if (item.isTranslated && summaryDone) continue;
      // عنوان ملوث بكود/قوائم لا يُترجم أصلاً.
      if (!NewsArabicText.isCleanArticleText(item.title)) continue;
      try {
        String? title = item.translatedTitle;
        if (!item.isTranslated) {
          title = NewsArabicText.cleanIfPasses(
            await NewsTranslator.instance
                .translateToArabic(item.title, item.source),
            source: item.title,
          );
        }
        String? summary = item.translatedSummary;
        if (!summaryDone) {
          summary = NewsArabicText.cleanIfPasses(
            await NewsTranslator.instance
                .translateToArabic(item.summary, item.source),
            source: item.summary,
          );
        }
        if (title == null && summary == null) continue;
        final translated = item.copyWith(
          translatedTitle: title,
          translatedSummary: summary,
        );
        output = <FootballNewsItem>[...output]..[i] = translated;
        _cacheTranslation(translated);
        if (i % 4 == 3) onProgress?.call(output);
      } catch (_) {
        // تعذّرت الترجمة الآن (تنزيل نموذج/شبكة)؛ يبقى المؤشر العربي
        // ويُعاد في التحديث التالي، ولا يُعرض النص الخام أو المشوه.
      }
    }
    return output;
  }

  /// ترجمة متن خبر واحد لقارئ الخبر الداخلي، من المتن النظيف فقط:
  /// Gemini بصياغة صحفية أولاً، ثم ML Kit، وكلاهما ببوابة جودة على
  /// الناتج. عند الفشل مقتطف خلاصة نظيف مترجم أو مؤشر ترجمة،
  /// ولا يُعرض متن مشوه ولا يُحفظ الفشل في الكاش.
  Future<FootballNewsItem> translateBody(FootballNewsItem item) async {
    var current = _applyCachedTranslations(<FootballNewsItem>[item]).first;
    if (current.translatedBody != null && current.translatedBody!.isNotEmpty) {
      return current;
    }
    final cleanBody = cleanArticleBody(current.body);
    final cleanSummary = cleanSnippet(current.summary);
    final sourceText = cleanBody.isNotEmpty ? cleanBody : cleanSummary;
    current = current.copyWith(body: cleanBody, summary: cleanSummary);
    FootballNewsItem fallback() {
      final snippet = NewsArabicText.cleanIfPasses(current.translatedSummary,
          source: cleanSummary);
      return current.copyWith(translatedBody: snippet ?? 'جارٍ ترجمة الخبر…');
    }

    if (sourceText.isEmpty) return fallback();
    if (NewsTranslator.isArabic(sourceText)) {
      final arabic =
          NewsArabicText.cleanIfPasses(sourceText, source: sourceText);
      if (arabic == null) return fallback();
      current = current.copyWith(translatedBody: arabic);
      _cacheTranslation(current);
      return current;
    }
    final minLength = sourceText.length > 120 ? 40 : 10;
    // Gemini أولاً لصياغة صحفية عربية دقيقة بأسماء عربية وجنس صحيح.
    if (GeminiKeyPool.instance.hasKeys) {
      try {
        final reply = await GeminiKeyPool.instance.generateText(
          'ترجم نص خبر كرة القدم التالي كاملاً إلى العربية فقرات مرتبة، '
          '$_geminiArabicStyle\n\n$sourceText',
        );
        final cleaned = NewsArabicText.cleanIfPasses(reply,
            source: sourceText, minLength: minLength);
        if (cleaned != null) {
          current = current.copyWith(translatedBody: cleaned);
          _cacheTranslation(current);
          return current;
        }
      } catch (_) {
        // يكمل ML Kit على الجهاز بنفس بوابة الجودة.
      }
    }
    // ML Kit فقرات منفصلة حتى تبقى الترجمة مقروءة في القارئ،
    // وكل فقرة وناتجها الكلي يمران ببوابة الجودة نفسها.
    try {
      final paragraphs = sourceText
          .split(RegExp(r'\n{2,}'))
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .take(16)
          .toList();
      final translated = <String>[];
      for (final paragraph in paragraphs) {
        final clean = NewsArabicText.cleanIfPasses(
          await NewsTranslator.instance
              .translateToArabic(paragraph, current.source),
          source: paragraph,
        );
        if (clean == null) return fallback();
        translated.add(clean);
      }
      final joined = NewsArabicText.cleanIfPasses(translated.join('\n\n'),
          source: sourceText, minLength: minLength);
      if (joined == null) return fallback();
      current = current.copyWith(translatedBody: joined);
      _cacheTranslation(current);
      return current;
    } catch (_) {
      return fallback();
    }
  }

  Future<List<FootballNewsItem>> _translateWithGemini(
      List<FootballNewsItem> items) async {
    bool needsWork(FootballNewsItem e) =>
        NewsArabicText.isCleanArticleText(e.title) &&
        (!e.isTranslated ||
            (e.summary.isNotEmpty &&
                !NewsTranslator.isArabic(e.summary) &&
                NewsArabicText.cleanIfPasses(e.translatedSummary,
                        source: e.summary) ==
                    null));
    final pending = items.where(needsWork).take(24).toList();
    if (pending.isEmpty) return items;
    try {
      // لا يُرسل إلى Gemini إلا عنوان/مقتطف نظيفان من كود وقوائم.
      final payload = jsonEncode(pending
          .map((e) => <String, String>{
                'id': e.id,
                't': e.title,
                's': cleanSnippet(e.summary),
              })
          .toList());
      final reply = await GeminiKeyPool.instance.generateText(
        'ترجم عناوين ومقتطفات أخبار كرة القدم التالية إلى العربية '
        '$_geminiArabicStyle '
        'أعد JSON فقط: مصفوفة عناصر {"id":"...","t":"العنوان","s":"المقتطف"} '
        'بنفس الترتيب والمعرفات، دون أي نص إضافي.\n$payload',
      );
      final decoded = jsonDecode(_extractJson(reply));
      if (decoded is List) {
        final byId = <String, Map>{};
        for (final entry in decoded) {
          if (entry is Map && entry['id'] != null) {
            byId[entry['id'].toString()] = entry;
          }
        }
        return items.map((item) {
          final translated = byId[item.id];
          if (translated == null) return item;
          // بوابة جودة على كل حقل؛ الفاشل يبقى لبديل ML Kit ولا يُحفظ.
          final title = NewsArabicText.cleanIfPasses(
              translated['t']?.toString(),
              source: item.title);
          final summary = item.summary.isEmpty
              ? null
              : NewsArabicText.cleanIfPasses(translated['s']?.toString(),
                  source: item.summary);
          if (title == null && summary == null) return item;
          final result = item.copyWith(
            translatedTitle: title,
            translatedSummary: summary,
          );
          _cacheTranslation(result);
          return result;
        }).toList(growable: false);
      }
    } catch (_) {
      // Gemini تحسين اختياري؛ ML Kit على الجهاز يكمل الترجمة.
    }
    return items;
  }

  static String _extractJson(String text) {
    final start = text.indexOf('[');
    final end = text.lastIndexOf(']');
    if (start < 0 || end <= start) return '[]';
    return text.substring(start, end + 1);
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
      // يُفرَّغ ولا يُعرض ولا يُترجم.
      final summary = cleanSnippet(_clean(
        _tag(block, 'description').isNotEmpty
            ? _tag(block, 'description')
            : _tag(block, 'summary'),
      ));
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
      var body = cleanArticleBody(_cleanParagraphs(rawBody));
      if (body.length > 6000) body = _capBody(body);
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
        final paragraph = _clean(piece);
        if (paragraph.length <= 2) continue;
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
