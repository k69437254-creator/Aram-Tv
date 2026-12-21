import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:hive/hive.dart';

import '../assistant/gemini_key_pool.dart';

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
    this.translatedTitle,
    this.translatedSummary,
  });

  final String id;
  final String source;
  final String title;
  final String summary;
  final String link;
  final DateTime publishedAt;
  final String? imageUrl;
  final String? translatedTitle;
  final String? translatedSummary;

  String get displayTitle => translatedTitle ?? title;
  String get displaySummary => translatedSummary ?? summary;
  bool get isRealMadrid => FootballNewsFilter.mentionsRealMadrid(this);
  bool get isBarcelona => FootballNewsFilter.mentionsBarcelona(this);

  FootballNewsItem copyWith(
          {String? translatedTitle, String? translatedSummary}) =>
      FootballNewsItem(
        id: id,
        source: source,
        title: title,
        summary: summary,
        link: link,
        publishedAt: publishedAt,
        imageUrl: imageUrl,
        translatedTitle: translatedTitle ?? this.translatedTitle,
        translatedSummary: translatedSummary ?? this.translatedSummary,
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
    'transfer',
    'fichaje',
    'mercado',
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

  static bool isRelevant(FootballNewsItem item) => score(item) > 0;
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
  static const _translationKey = 'football_news_translations_v1';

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
      final merged = <String, FootballNewsItem>{};
      for (final list in results) {
        for (final item in list) {
          if (FootballNewsFilter.isRelevant(item)) {
            merged.putIfAbsent(item.id, () => item);
          }
        }
      }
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
      items = await _translate(items);
      final fresh = _detectFresh(items);
      _items = items;
      if (!_controller.isClosed) _controller.add(items);
      await _notifyFresh(fresh);
      return items;
    } finally {
      _loading = false;
    }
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

  /// ترجمة العناوين والمقتطفات عبر مجمّع مفاتيح Gemini إن وُجدت، مع كاش محلي.
  /// بلا مفاتيح تبقى النصوص الأصلية كما نشرها المصدر دون اختلاق ترجمة.
  Future<List<FootballNewsItem>> _translate(
      List<FootballNewsItem> items) async {
    if (!GeminiKeyPool.instance.hasKeys || items.isEmpty) return items;
    Map<String, dynamic> cache;
    try {
      final raw = _settings.get(_translationKey);
      cache = raw is Map
          ? raw.map((k, v) => MapEntry(k.toString(), v))
          : <String, dynamic>{};
    } catch (_) {
      cache = <String, dynamic>{};
    }
    final pending = <FootballNewsItem>[];
    final output = <FootballNewsItem>[];
    for (final item in items) {
      final cached = cache[item.id];
      if (cached is Map) {
        output.add(item.copyWith(
          translatedTitle: cached['t']?.toString(),
          translatedSummary: cached['s']?.toString(),
        ));
      } else {
        output.add(item);
        if (pending.length < 24) pending.add(item);
      }
    }
    if (pending.isEmpty) return output;
    try {
      final payload = jsonEncode(pending
          .map(
              (e) => <String, String>{'id': e.id, 't': e.title, 's': e.summary})
          .toList());
      final reply = await GeminiKeyPool.instance.generateText(
        'ترجم عناوين ومقتطفات أخبار كرة القدم التالية إلى عربية فصيحة موجزة، '
        'مع الحفاظ على أسماء الفرق واللاعبين بصيغتها العربية الشائعة. '
        'أعد JSON فقط: مصفوفة عناصر {"id":"...","t":"العنوان","s":"المقتطف"} '
        'بنفس الترتيب والمعرفات، دون أي نص إضافي.\n$payload',
      );
      final decoded = jsonDecode(_extractJson(reply));
      if (decoded is List) {
        final byId = <String, Map>{};
        for (final entry in decoded) {
          if (entry is Map && entry['id'] != null) {
            byId[entry['id'].toString()] = entry;
            cache[entry['id'].toString()] = <String, dynamic>{
              't': entry['t']?.toString() ?? '',
              's': entry['s']?.toString() ?? '',
            };
          }
        }
        unawaited(_settings.put(_translationKey, cache));
        return output.map((item) {
          final translated = byId[item.id];
          if (translated == null) return item;
          return item.copyWith(
            translatedTitle: translated['t']?.toString(),
            translatedSummary: translated['s']?.toString(),
          );
        }).toList(growable: false);
      }
    } catch (_) {
      // فشل الترجمة لا يوقف الأخبار؛ تظهر بالنص الأصلي من المصدر.
    }
    return output;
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
      final image =
          RegExp(r'<(?:media:content|media:thumbnail|enclosure)[^>]*url="([^"]+\.(?:jpg|jpeg|png|webp)[^"]*)"',
                      caseSensitive: false)
                  .firstMatch(block)
                  ?.group(1) ??
              RegExp(r'<img[^>]*src="([^"]+)"', caseSensitive: false)
                  .firstMatch(block)
                  ?.group(1);
      final guid = _clean(_tag(block, 'guid'));
      items.add(FootballNewsItem(
        id: guid.isNotEmpty
            ? guid
            : (link.isNotEmpty ? link : '$source|$title'),
        source: source,
        title: title,
        summary:
            summary.length > 320 ? '${summary.substring(0, 320)}…' : summary,
        link: link,
        publishedAt: _parseDate(dateText) ?? DateTime.now(),
        imageUrl: image,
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

  static String _clean(String raw) {
    var text = raw
        .replaceAll(RegExp(r'<!\[CDATA\[|\]\]>'), '')
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&nbsp;', ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return text;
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
