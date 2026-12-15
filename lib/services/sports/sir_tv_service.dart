import 'dart:convert';
import 'dart:io';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import 'majed_sport_ad_filter.dart';
import 'majed_sport_service.dart';

/// Sir TV feed adapter. The UI and match/player flow remain the same as Majed;
/// only the upstream match-list and player-page extraction are source-specific.
class SirTvService extends MajedSportService {
  static const String _site = 'https://tvsiiir.co/';
  static const int _maxBytes = 4 * 1024 * 1024;
  static const Duration _cacheLifetime = Duration(minutes: 1);

  static const Set<String> _sourceHosts = <String>{
    'tvsiiir.co',
    'www.tvsiiir.co',
    'w8.siiir.tv',
  };

  static const Map<MajedSportDay, String> _dayPaths = <MajedSportDay, String>{
    MajedSportDay.yesterday: 'yesterday-matches/',
    MajedSportDay.today: 'today-matches/',
    MajedSportDay.tomorrow: 'tomorrow-matches/',
  };

  final Map<MajedSportDay, MajedSportFeed> _cache =
      <MajedSportDay, MajedSportFeed>{};

  static Uri matchesPageUri(MajedSportDay day) =>
      Uri.parse(_site).resolve(_dayPaths[day]!);

  @override
  Future<MajedSportFeed> loadMatches(
    MajedSportDay day, {
    bool forceRefresh = false,
  }) async {
    final cached = _cache[day];
    if (!forceRefresh &&
        cached != null &&
        DateTime.now().difference(cached.fetchedAt) < _cacheLifetime) {
      return MajedSportFeed(
        matches: cached.matches,
        fetchedAt: cached.fetchedAt,
        fromCache: true,
        warning: cached.warning,
      );
    }

    try {
      final pageUri = matchesPageUri(day);
      final page = await _downloadText(pageUri);
      var matches = parseSirMatchList(page, day: day, baseUri: pageUri);
      // A listing can mention finished fixtures that the parser correctly
      // filters out. Their text must not suppress the archive fallback.
      if (matches.isEmpty && day != MajedSportDay.yesterday) {
        try {
          final archiveUri = Uri.parse(_site).resolve('matches/');
          final archiveHtml = await _downloadText(archiveUri);
          matches = parseSirArchiveMatchList(
            archiveHtml,
            day: day,
            baseUri: archiveUri,
          );
        } catch (_) {
          // Empty fixtures or an unavailable fallback should not look like a
          // missing-stream/source failure; the next refresh retries the feed.
        }
      }
      final feed = MajedSportFeed(
        matches: List<MajedSportMatch>.unmodifiable(matches),
        fetchedAt: DateTime.now(),
        fromCache: false,
        warning: null,
      );
      _cache[day] = feed;
      return feed;
    } catch (_) {
      if (cached != null) {
        return MajedSportFeed(
          matches: cached.matches,
          fetchedAt: cached.fetchedAt,
          fromCache: true,
          warning: 'تعذّر تحديث مباريات Sir TV؛ نعرض آخر نسخة محفوظة.',
        );
      }
      rethrow;
    }
  }

  @override
  Future<Uri> loadPlayerUri(MajedSportMatch match) async {
    final html = await _downloadText(match.pageUri);
    return parseSirPlayerUri(html, baseUri: match.pageUri);
  }

  /// Reads only actual match/watch links; it never substitutes the site home
  /// page when the upstream markup does not expose a match destination.
  static List<MajedSportMatch> parseSirMatchList(
    String html, {
    required MajedSportDay day,
    Uri? baseUri,
  }) {
    final base = baseUri ?? Uri.parse(_site);
    final document = html_parser.parse(html);
    final found = <String, MajedSportMatch>{};

    // Cover the common card patterns used by Sir and WordPress-based sports
    // feeds. The broad class scan is limited to single-card-like containers.
    for (final element in document.querySelectorAll(
      '[class], [onclick], [data-match-id], [data-match-url], [data-match-link]',
    )) {
      final classText = element.classes.join(' ');
      if (RegExp(
        r'(?:matches?|fixtures?|events?|games?)[-_]?(?:list|grid|container|wrapper|section)|(?:list|grid|container|wrapper|section)[-_]?(?:matches?|fixtures?|events?|games?)',
        caseSensitive: false,
      ).hasMatch(classText)) {
        continue;
      }
      final isCard = RegExp(
        r'(^|[-_])(?:match|fixture|event|game)(?:[-_]|$)',
        caseSensitive: false,
      ).hasMatch(classText) ||
          element.attributes.containsKey('data-match-id') ||
          element.attributes.containsKey('data-match-url') ||
          element.attributes.containsKey('data-match-link') ||
          element.attributes.containsKey('onclick');
      if (!isCard) continue;

      final anchors = element.querySelectorAll('a[href]');
      if (anchors.length > 8) continue;
      final pageUri = _findMatchPageUri(element, base);
      if (pageUri == null) continue;
      _addMatch(found, element, pageUri, day);
    }

    // Some themes do not use recognizable card classes. Recover the same
    // result from explicit match/watch links and inspect their nearby wrapper.
    for (final anchor in document.querySelectorAll('a[href]')) {
      final raw = anchor.attributes['href']?.trim();
      if (raw == null || raw.isEmpty) continue;
      final pageUri = _resolveMatchPageUri(raw, base);
      if (pageUri == null) continue;

      dom.Element card = anchor;
      for (var depth = 0; depth < 5; depth++) {
        final parent = card.parent;
        if (parent == null) break;
        final isArticleBoundary = parent.localName == 'article' ||
            parent.localName == 'li' ||
            RegExp(r'^h[1-4]$').hasMatch(parent.localName ?? '');
        if (isArticleBoundary) {
          card = parent;
          break;
        }
        final count = parent.querySelectorAll('a[href]').length;
        if (count > 8) break;
        card = parent;
        final classes = card.classes.join(' ');
        final isMatchCard = RegExp(
          r'(^|[-_])(?:match|fixture|event|game)(?:[-_]|$)',
          caseSensitive: false,
        ).hasMatch(classes);
        if (isMatchCard) break;
      }
      _addMatch(found, card, pageUri, day);
    }

    return List<MajedSportMatch>.unmodifiable(found.values);
  }

  /// Uses the verified /matches/ archive when a day listing does not expose
  /// match-specific hrefs. Match links must contain the selected local date.
  static List<MajedSportMatch> parseSirArchiveMatchList(
    String html, {
    required MajedSportDay day,
    Uri? baseUri,
    DateTime? now,
  }) {
    if (day == MajedSportDay.yesterday) return const <MajedSportMatch>[];
    final base = baseUri ?? Uri.parse(_site).resolve('matches/');
    final expectedDate = _dateKeyForDay(day, now: now);
    final candidates = parseSirMatchList(html, day: day, baseUri: base);
    return List<MajedSportMatch>.unmodifiable(
      candidates.where((match) => _dateKeyFromMatchUri(match.pageUri) == expectedDate),
    );
  }

  static String _dateKeyForDay(MajedSportDay day, {DateTime? now}) {
    final current = now ?? DateTime.now();
    final offset = switch (day) {
      MajedSportDay.yesterday => -1,
      MajedSportDay.today => 0,
      MajedSportDay.tomorrow => 1,
    };
    final date = DateTime(current.year, current.month, current.day + offset);
    return '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
  }

  static String? _dateKeyFromMatchUri(Uri uri) {
    final segments = uri.pathSegments.where((segment) => segment.isNotEmpty).toList();
    if (segments.isEmpty) return null;
    final match = RegExp(r'(20\d{2})-(\d{1,2})-(\d{1,2})$').firstMatch(segments.last);
    if (match == null) return null;
    return '${match.group(1)}-${match.group(2)!.padLeft(2, '0')}-${match.group(3)!.padLeft(2, '0')}';
  }

  static void _addMatch(
    Map<String, MajedSportMatch> found,
    dom.Element card,
    Uri pageUri,
    MajedSportDay day,
  ) {
    final key = pageUri.toString();
    if (found.containsKey(key)) return;

    final text = _normalizedText(card.text);
    final status = _statusFor(card, text);
    if (status == MajedSportMatchStatus.finished) return;

    final names = _teamNames(card);
    final title = names.length >= 2
        ? '${names[0]} × ${names[1]}'
        : _titleFromCardText(text) ?? _titleFromUri(pageUri);
    final kickoff = RegExp(
      r'\b(?:[01]?\d|2[0-3]):[0-5]\d(?:\s*(?:AM|PM))?\b',
      caseSensitive: false,
    ).firstMatch(text)?.group(0)?.trim();
    final league = _leagueFrom(card);

    found[key] = MajedSportMatch(
      id: key,
      title: title,
      pageUri: pageUri,
      day: day,
      status: status,
      kickoffText: kickoff,
      league: league,
    );
  }

  static Uri? _findMatchPageUri(dom.Element element, Uri base) {
    const routeAttributes = <String>[
      'data-match-url',
      'data-match-link',
      'data-url',
      'data-href',
      'data-link',
      'data-watch-url',
      'data-permalink',
      'data-target',
      'data-game-url',
    ];
    for (final name in routeAttributes) {
      final raw = element.attributes[name]?.trim();
      if (raw == null || raw.isEmpty) continue;
      final uri = _resolveMatchPageUri(raw, base);
      if (uri != null) return uri;
    }

    final onclick = element.attributes['onclick'] ?? '';
    // Read string literals from common click handlers (location.href,
    // location.assign, window.open, or a small wrapper around these calls).
    for (final literal in RegExp(r"""['"]([^'"]+)['"]""").allMatches(onclick)) {
      final raw = literal.group(1);
      if (raw == null) continue;
      final uri = _resolveMatchPageUri(raw, base);
      if (uri != null) return uri;
    }

    for (final anchor in element.querySelectorAll('a[href]')) {
      final raw = anchor.attributes['href']?.trim();
      if (raw == null || raw.isEmpty) continue;
      final uri = _resolveMatchPageUri(raw, base);
      if (uri != null) return uri;
    }
    return null;
  }

  static Uri? _resolveMatchPageUri(String raw, Uri base) {
    if (raw.isEmpty || raw.startsWith('#') || raw.toLowerCase().startsWith('javascript:')) {
      return null;
    }
    try {
      final uri = base.resolve(raw);
      if (uri.scheme != 'https' || !_isSourceHost(uri.host)) return null;
      if (!_looksLikeMatchPage(uri)) return null;
      return uri;
    } on FormatException {
      return null;
    }
  }

  static bool _looksLikeMatchPage(Uri uri) {
    final path = uri.path.toLowerCase();
    if (path.startsWith('/wp-content/') ||
        path.startsWith('/wp-includes/') ||
        path.startsWith('/wp-json/') ||
        path.endsWith('.jpg') ||
        path.endsWith('.jpeg') ||
        path.endsWith('.png') ||
        path.endsWith('.webp') ||
        path.endsWith('.gif') ||
        path.endsWith('.css') ||
        path.endsWith('.js')) {
      return false;
    }

    final cleanPath = path.length > 1 && path.endsWith('/')
        ? path.substring(0, path.length - 1)
        : path;
    final queryKeys = uri.queryParameters.keys.map((key) => key.toLowerCase()).toSet();
    final hasMatchQuery = queryKeys.any(
      (key) => <String>{'match', 'match_id', 'game', 'game_id', 'event', 'fixture', 'fixture_id', 'id'}.contains(key),
    ) ||
        (queryKeys.contains('m') && queryKeys.contains('p'));
    const listingPaths = <String>{
      '/',
      '/today-matches',
      '/yesterday-matches',
      '/tomorrow-matches',
      '/matches-today',
      '/matches-yesterday',
      '/matches-tomorrow',
      '/matches',
      '/live-hd',
    };
    if (listingPaths.contains(cleanPath) && !hasMatchQuery) return false;

    final hasMatchPath = RegExp(
      r'/(?:matches?|watch|live|stream|embed|player|fixture|event|game)(?:/|-|_|$)',
      caseSensitive: false,
    ).hasMatch(path) ||
        path.contains('مشاهدة');
    final hasVersusSlug = RegExp(
      r'(?:^|[-_/])(?:vs|v)(?:[-_/]|$)',
      caseSensitive: false,
    ).hasMatch(path) ||
        RegExp(r'-(?:و|ضد)-').hasMatch(path);
    if (uri.host.toLowerCase() == 'w8.siiir.tv' &&
        (cleanPath != '/' || hasMatchQuery)) {
      return true;
    }
    return hasMatchPath || hasVersusSlug || hasMatchQuery;
  }

  static List<String> _teamNames(dom.Element card) {
    final names = <String>[];
    for (final image in card.querySelectorAll('img[alt]')) {
      final name = _cleanName(image.attributes['alt'] ?? '');
      if (_isUsefulTeamName(name) && !names.contains(name)) names.add(name);
      if (names.length == 2) return names;
    }

    for (final element in card.querySelectorAll(
      '[class*="team-name"], [class*="team_name"], [class*="teamName"], .home-team, .away-team',
    )) {
      final name = _cleanName(element.text);
      if (_isUsefulTeamName(name) && !names.contains(name)) names.add(name);
      if (names.length == 2) return names;
    }
    return names;
  }

  static bool _isUsefulTeamName(String name) {
    if (name.length < 2 || name.length > 70) return false;
    if (RegExp(r'^\d+(?:[:\-]\d+)*$').hasMatch(name)) return false;
    return !RegExp(
      r'^(?:logo|image|sir tv|live|home|away|team|score|time|شعار|صورة|مباشر|سير تيفي)$',
      caseSensitive: false,
    ).hasMatch(name);
  }

  static String _cleanName(String value) => value
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceFirst(RegExp(r'^image\s*:\s*', caseSensitive: false), '')
      .replaceFirst(RegExp(r'\s+(?:logo|شعار)$', caseSensitive: false), '')
      .trim();

  static MajedSportMatchStatus _statusFor(dom.Element card, String text) {
    final classes = card.classes.join(' ').toLowerCase();
    if (RegExp(
      r'انتهت|انتهى|مكتملة|finished|ended|full\s*time|complete',
      caseSensitive: false,
    ).hasMatch('$classes $text')) {
      return MajedSportMatchStatus.finished;
    }
    if (RegExp(
      r'جارية|مباشر|\blive\b|الشوط\s*الأول|الشوط\s*الثاني',
      caseSensitive: false,
    ).hasMatch('$classes $text')) {
      return MajedSportMatchStatus.live;
    }
    return MajedSportMatchStatus.upcoming;
  }

  static String? _leagueFrom(dom.Element card) {
    for (final element in card.querySelectorAll('[class]')) {
      final classes = element.classes.join(' ');
      if (!RegExp(r'league|competition|tournament', caseSensitive: false).hasMatch(classes)) {
        continue;
      }
      final value = _normalizedText(element.text);
      if (value.isNotEmpty && value.length <= 90) return value;
    }
    return null;
  }

  static String? _titleFromCardText(String text) {
    final match = RegExp(
      r'(?:تفاصيل\s+وموعد\s+مباراة|تفاصيل\s+مباراة|مشاهدة\s+مباراة|مباراة)\s+(.+?)\s+(?:بتاريخ|في\s+دوري|في\s+بطولة|تاريخ\s+المباراة)',
      caseSensitive: false,
    ).firstMatch(text);
    if (match == null) return null;
    final title = _normalizedText(
      match.group(1)!.replaceAll(
        RegExp(r'\s+(?:و|ضد|vs\.?)\s+', caseSensitive: false),
        ' × ',
      ),
    );
    return title.isEmpty ? null : title;
  }

  static String _titleFromUri(Uri uri) {
    final segments = uri.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList(growable: false);
    var title = segments.isEmpty ? '' : segments.last;
    title = title.replaceFirst(
      RegExp(r'^(?:matches?[-/]|watch[-/]|live[-/]|مشاهدة[-/]?مباراة[-/]?)', caseSensitive: false),
      '',
    );
    title = title.replaceFirst(RegExp(r'-\d{4}-\d{1,2}-\d{1,2}$'), '');
    title = title.replaceAll(RegExp(r'-(?:بث|مباشر|today|live).*$'), '');
    title = title.replaceAll(RegExp(r'-(?:vs|v)-', caseSensitive: false), ' × ');
    title = title.replaceAll(RegExp(r'-(?:و|ضد)-'), ' × ');
    title = title.replaceAll('-', ' ').replaceAll('_', ' ');
    title = _normalizedText(title);
    return title.isEmpty ? 'مباراة' : title;
  }

  static String _normalizedText(String value) =>
      value.replaceAll(RegExp(r'\s+'), ' ').trim();

  static bool _isSourceHost(String host) =>
      _sourceHosts.contains(host.toLowerCase());

  /// Finds the specific player/embed URL on a selected match page. Ad frames,
  /// image links, the main listing, and the same match article are not used as
  /// playback destinations.
  static Uri parseSirPlayerUri(String html, {required Uri baseUri}) {
    final document = html_parser.parse(html);
    final adFilter = MajedSportAdFilter.instance;
    final directMedia = <Uri>[];
    final playerFrames = <Uri>[];

    for (final element in document.querySelectorAll(
      'video[src], video source[src], source[src], iframe[src], iframe[data-src], iframe[data-lazy-src], [data-player-url], [data-stream-url]',
    )) {
      final raws = <String?>[
        element.attributes['src'],
        element.attributes['data-src'],
        element.attributes['data-lazy-src'],
        element.attributes['data-player-url'],
        element.attributes['data-stream-url'],
      ];
      for (final rawValue in raws) {
        final raw = rawValue?.trim();
        if (raw == null || raw.isEmpty) continue;
        final uri = _resolveSafePlayerUri(raw, baseUri, adFilter);
        if (uri == null) continue;
        final tag = (element.localName ?? '').toLowerCase();
        final hints = '${element.attributes['id'] ?? ''} '
            '${element.attributes['data-player-url'] ?? ''} '
            '${element.attributes['data-stream-url'] ?? ''} '
            '${element.classes.join(' ')} ${uri.path} ${uri.host}';
        if (tag == 'video' || tag == 'source') {
          if (!directMedia.contains(uri)) directMedia.add(uri);
        } else if ((element.attributes['data-player-url']?.trim().isNotEmpty ?? false) ||
            (element.attributes['data-stream-url']?.trim().isNotEmpty ?? false) ||
            RegExp(
              r'player|stream|embed|video|live|watch|match-player',
              caseSensitive: false,
            ).hasMatch(hints) ||
            _looksLikePlayerUrl(uri)) {
          if (!playerFrames.contains(uri)) playerFrames.add(uri);
        }
      }
    }

    if (directMedia.isNotEmpty) return directMedia.first;
    if (playerFrames.isNotEmpty) return playerFrames.first;

    // Some providers expose their player as a clearly labeled link rather than
    // an iframe. Only consider those explicit player/stream controls.
    for (final anchor in document.querySelectorAll('a[href]')) {
      final hint = '${anchor.attributes['id'] ?? ''} '
          '${anchor.classes.join(' ')} ${anchor.text}';
      if (!RegExp(r'player|stream|watch|مشاهدة|بث', caseSensitive: false)
          .hasMatch(hint)) {
        continue;
      }
      final raw = anchor.attributes['href']?.trim();
      if (raw == null || raw.isEmpty) continue;
      final uri = _resolveSafePlayerUri(raw, baseUri, adFilter);
      if (uri != null && _looksLikePlayerUrl(uri)) return uri;
    }

    throw const FormatException(
      'لم ينشر Sir TV رابط المشغّل لهذه المباراة بعد، أو لم يبدأ البث بعد. أعد المحاولة قرب موعد المباراة.',
    );
  }

  static Uri? _resolveSafePlayerUri(
    String raw,
    Uri baseUri,
    MajedSportAdFilter adFilter,
  ) {
    try {
      final uri = baseUri.resolve(raw);
      if (uri.scheme != 'https' || uri.host.isEmpty) return null;
      if (uri == baseUri || _isObviousAdUri(uri) || adFilter.shouldBlock(uri)) {
        return null;
      }
      // Do not mistake an ordinary page on the listing domain for a player.
      if (_isSourceHost(uri.host) && !_looksLikePlayerUrl(uri)) return null;
      return uri;
    } on FormatException {
      return null;
    }
  }

  static bool _looksLikePlayerUrl(Uri uri) {
    final path = uri.path.toLowerCase();
    final queryKeys = uri.queryParameters.keys.map((key) => key.toLowerCase()).toSet();
    final hasPlayerRoute = RegExp(
      r'/(?:player|stream|embed|watch|live|video|iframe)(?:/|-|_|$)',
      caseSensitive: false,
    ).hasMatch(path);
    // A generic `?id=` query is common in unrelated widgets and trackers.
    // Accept it only on Sir's known portal; elsewhere require player-specific
    // query names, a recognizable player path, or explicit player markup.
    final hasPlayerQuery = queryKeys.any(
      (key) => <String>{'player', 'stream', 'embed', 'match', 'match_id', 'game', 'game_id'}.contains(key),
    );
    final isMatchSpecificPortalPage = uri.host.toLowerCase() == 'w8.siiir.tv' &&
        (path != '/' ||
            queryKeys.contains('m') ||
            queryKeys.contains('p') ||
            queryKeys.contains('id') ||
            hasPlayerQuery);
    return hasPlayerRoute || hasPlayerQuery || isMatchSpecificPortalPage;
  }

  static bool _isObviousAdUri(Uri uri) {
    final hostAndPath = '${uri.host}${uri.path}'.toLowerCase();
    return RegExp(
      r'(^|[.\-/])(?:ads?|adserver|advert|banner|promo|popunder|tracker|analytics|doubleclick)([.\-/]|$)',
      caseSensitive: false,
    ).hasMatch(hostAndPath);
  }

  Future<String> _downloadText(Uri uri) async {
    if (uri.scheme != 'https' || !_isSourceHost(uri.host)) {
      throw const FormatException('رابط صفحة Sir TV غير صالح.');
    }

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..maxConnectionsPerHost = 2;
    try {
      final request = await client.getUrl(uri).timeout(const Duration(seconds: 20));
      request.headers
        ..set(HttpHeaders.userAgentHeader, 'AramTv-SirTV/1.0')
        ..set(HttpHeaders.acceptHeader, 'text/html,application/xhtml+xml');

      final response = await request.close().timeout(const Duration(seconds: 20));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          'تعذّر تحميل صفحة Sir TV (HTTP ${response.statusCode}).',
          uri: uri,
        );
      }

      final bytes = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 20))) {
        if (bytes.length + chunk.length > _maxBytes) {
          throw const FormatException('صفحة Sir TV أكبر من الحد المسموح.');
        }
        bytes.addAll(chunk);
      }
      return utf8.decode(bytes, allowMalformed: true);
    } finally {
      client.close(force: true);
    }
  }
}
