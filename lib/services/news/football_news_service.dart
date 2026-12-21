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
  String get displayTitle => NewsArabicText.clean(translatedTitle ??
      (NewsTranslator.isArabic(title) ? title : 'جارٍ ترجمة الخبر…'));
  String get displaySummary => NewsArabicText.clean(
      translatedSummary ?? (NewsTranslator.isArabic(summary) ? summary : ''));
  String get displayBody => NewsArabicText.clean(
      translatedBody ?? (NewsTranslator.isArabic(body) ? body : ''));
  bool get isTranslated =>
      translatedTitle != null || NewsTranslator.isArabic(title);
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
  // v2: إهمال ترجمات قديمة مبعثرة الأسماء وإعادة ترجمتها بصياغة سليمة.
  static const _translationKey = 'football_news_translations_v2';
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
        for (final item in list) {
          if (!FootballNewsFilter.isRelevant(item)) continue;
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

  static FootballNewsItem _mergeStory(FootballNewsItem a, FootballNewsItem b) {
    final richer =
        (b.body.length + b.summary.length) > (a.body.length + a.summary.length)
            ? b
            : a;
    final other = identical(richer, a) ? b : a;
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

  /// جلب og:image ومقتطف متن من صفحة الخبر العامة عند نقص الصورة
  /// أو قصر المتن، بحدود صارمة ودون تجاوز أي حاجز دفع.
  Future<List<FootballNewsItem>> _enrich(List<FootballNewsItem> items) async {
    final output = <FootballNewsItem>[];
    final pending = <FootballNewsItem>[];
    for (final item in items) {
      final cached = _enrichedCache[item.id];
      if (cached != null) {
        output.add(cached);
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

  Future<FootballNewsItem> _enrichOne(FootballNewsItem item) async {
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
        final paragraphs =
            RegExp(r'<p[^>]*>([\s\S]*?)</p>', caseSensitive: false)
                .allMatches(html)
                .map((m) => _clean(m.group(1)!))
                .where((t) => t.length > 60)
                .take(8)
                .toList();
        final joined = paragraphs.join('\n\n');
        if (joined.length > body.length) {
          body = joined.length > 3200 ? joined.substring(0, 3200) : joined;
        }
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
    return items.map((item) {
      final cached = cache[item.id];
      if (cached is Map) {
        return item.copyWith(
          translatedTitle: cached['t']?.toString(),
          translatedSummary: cached['s']?.toString(),
          translatedBody: cached['b']?.toString(),
        );
      }
      return item;
    }).toList(growable: false);
  }

  void _cacheTranslation(FootballNewsItem item) {
    final cache = _translationCache();
    cache[item.id] = <String, dynamic>{
      't': item.translatedTitle ?? '',
      's': item.translatedSummary ?? '',
      'b': item.translatedBody ?? '',
    };
    // كاش محدود حتى لا يتضخم التخزين.
    while (cache.length > 400) {
      cache.remove(cache.keys.first);
    }
    unawaited(_settings.put(_translationKey, cache));
  }

  /// ترجمة عربية إلزامية لكل خبر: كاش محلي، ثم Gemini إن حُقنت مفاتيحه
  /// تحسيناً، ثم ترجمة على الجهاز ML Kit دون أي مفتاح. ما لم يُترجم بعد
  /// يبقى بمؤشر «جارٍ ترجمة الخبر…» ولا يظهر نصه الأجنبي الخام أبداً.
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
      if (item.isTranslated &&
          (item.translatedSummary != null ||
              item.summary.isEmpty ||
              NewsTranslator.isArabic(item.summary))) {
        continue;
      }
      try {
        final title = item.isTranslated
            ? item.translatedTitle
            : await NewsTranslator.instance
                .translateToArabic(item.title, item.source);
        final summary = item.summary.isEmpty
            ? ''
            : await NewsTranslator.instance
                .translateToArabic(item.summary, item.source);
        final translated = item.copyWith(
          translatedTitle: title == null ? null : NewsArabicText.clean(title),
          translatedSummary: NewsArabicText.clean(summary),
        );
        output = <FootballNewsItem>[...output]..[i] = translated;
        _cacheTranslation(translated);
        if (i % 4 == 3) onProgress?.call(output);
      } catch (_) {
        // تعذّرت الترجمة الآن (تنزيل نموذج/شبكة)؛ يبقى المؤشر العربي
        // ويُعاد في التحديث التالي، ولا يُعرض النص الخام.
      }
    }
    return output;
  }

  /// ترجمة نص خبر واحد كاملاً لقارئ الخبر الداخلي.
  Future<FootballNewsItem> translateBody(FootballNewsItem item) async {
    var current = _applyCachedTranslations(<FootballNewsItem>[item]).first;
    if (current.translatedBody != null && current.translatedBody!.isNotEmpty) {
      return current;
    }
    final sourceText = current.body.isNotEmpty ? current.body : current.summary;
    if (sourceText.isEmpty || NewsTranslator.isArabic(sourceText)) {
      return current.copyWith(translatedBody: sourceText);
    }
    // Gemini أولاً لصياغة عربية مفهومة بأسماء عربية، وML Kit بديل.
    if (GeminiKeyPool.instance.hasKeys) {
      try {
        final reply = await GeminiKeyPool.instance.generateText(
          'ترجم نص خبر كرة القدم التالي كاملاً إلى عربية فصيحة واضحة ومفهومة، '
          'فقرات مرتبة، واكتب أسماء الفرق واللاعبين والمدربين بالعربية فقط '
          '(مثل ريال مدريد، مبابي، كورتوا، أليغري) دون أي كلمة أجنبية. '
          'لا تضف معلومة غير موجودة ولا تختصر إخلالاً بالمعنى.\n\n$sourceText',
        );
        final cleaned = NewsArabicText.clean(reply);
        if (cleaned.length > 40 && NewsArabicText.arabicRatio(cleaned) > 0.9) {
          current = current.copyWith(translatedBody: cleaned);
          _cacheTranslation(current);
          return current;
        }
      } catch (_) {
        // يكمل ML Kit على الجهاز.
      }
    }
    // فقرات منفصلة حتى تبقى الترجمة مقروءة في القارئ.
    final paragraphs = sourceText
        .split(RegExp(r'\n{2,}'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .take(16)
        .toList();
    final translated = <String>[];
    for (final paragraph in paragraphs) {
      translated.add(NewsArabicText.clean(await NewsTranslator.instance
          .translateToArabic(paragraph, current.source)));
    }
    current = current.copyWith(translatedBody: translated.join('\n\n'));
    _cacheTranslation(current);
    return current;
  }

  Future<List<FootballNewsItem>> _translateWithGemini(
      List<FootballNewsItem> items) async {
    bool needsWork(FootballNewsItem e) =>
        !e.isTranslated ||
        NewsArabicText.hasLatin(e.translatedTitle ?? '') ||
        NewsArabicText.hasLatin(e.translatedSummary ?? '');
    final pending = items.where(needsWork).take(24).toList();
    if (pending.isEmpty) return items;
    try {
      final payload = jsonEncode(pending
          .map(
              (e) => <String, String>{'id': e.id, 't': e.title, 's': e.summary})
          .toList());
      final reply = await GeminiKeyPool.instance.generateText(
        'ترجم عناوين ومقتطفات أخبار كرة القدم التالية إلى عربية فصيحة واضحة '
        'ومفهومة ومترابطة، لا ترجمة حرفية مبعثرة. اكتب أسماء الفرق واللاعبين '
        'والمدربين بالعربية فقط (ريال مدريد، برشلونة، مبابي، كورتوا، أليغري، '
        'ديبورتيفو) دون أي كلمة أجنبية إطلاقاً. '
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
          final result = item.copyWith(
            translatedTitle:
                NewsArabicText.clean(translated['t']?.toString() ?? ''),
            translatedSummary:
                NewsArabicText.clean(translated['s']?.toString() ?? ''),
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
      var link = _clean(_tag(block, 'link'));
      if (link.isEmpty || !link.startsWith('http')) {
        link = RegExp(r'<link[^>]*href="([^"]+)"', caseSensitive: false)
                .firstMatch(block)
                ?.group(1) ??
            '';
      }
      final summary = _clean(
        _tag(block, 'description').isNotEmpty
            ? _tag(block, 'description')
            : _tag(block, 'summary'),
      );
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
      var body = _cleanParagraphs(rawBody);
      if (body.length > 6000) body = body.substring(0, 6000);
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
    // جولتان: وسوم حقيقية، ثم وسوم ظهرت بعد فك الكيانات.
    text = text.replaceAll(RegExp(r'<[^>]+>'), ' ');
    text = _decodeEntities(text).replaceAll(RegExp(r'<[^>]+>'), ' ');
    return text
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAllMapped(RegExp(r'\s+([.,!?;:])'), (m) => m.group(1)!)
        .trim();
  }

  /// تجريد HTML مع الحفاظ على فواصل الفقرات لقارئ الخبر.
  static String _cleanParagraphs(String raw) {
    var text = _decodeEntities(raw)
        .replaceAll(
            RegExp(r'</p>|</div>|<br\s*/?>', caseSensitive: false), '\n\n')
        .replaceAll(RegExp(r'<[^>]+>'), ' ');
    text = _decodeEntities(text).replaceAll(RegExp(r'<[^>]+>'), ' ');
    return text
        .split(RegExp(r'\n{2,}'))
        .map((e) => e
            .replaceAll(RegExp(r'\s+'), ' ')
            .replaceAllMapped(RegExp(r'\s+([.,!?;:])'), (m) => m.group(1)!)
            .trim())
        .where((e) => e.length > 2)
        .join('\n\n')
        .trim();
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
