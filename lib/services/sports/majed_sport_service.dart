import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:html/dom.dart' as html_dom;
import 'package:hive_flutter/hive_flutter.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

enum MajedSportDay { yesterday, today, tomorrow }

extension MajedSportDayLabel on MajedSportDay {
  String get label => switch (this) {
    MajedSportDay.yesterday => 'الأمس',
    MajedSportDay.today => 'اليوم',
    MajedSportDay.tomorrow => 'الغد',
  };

  String get path => switch (this) {
    MajedSportDay.yesterday => 'matches-yesterday/',
    MajedSportDay.today => 'matches-today/',
    MajedSportDay.tomorrow => 'matches-tomorrow/',
  };
}

enum MajedSportMatchStatus { live, finished, upcoming }


/// Read-only source configuration delivered through Firestore.
/// The configured hosts are treated as trusted site origins only after the
/// URL has passed strict HTTPS/host validation.
class MajedSportSourceConfig {
  const MajedSportSourceConfig({
    required this.enabled,
    this.primaryUrl,
    this.fallbackUrls = const <Uri>[],
  });

  final bool enabled;
  final Uri? primaryUrl;
  final List<Uri> fallbackUrls;

  List<Uri> get sourceUrls {
    if (!enabled || primaryUrl == null) return const <Uri>[];
    return List<Uri>.unmodifiable(<Uri>[primaryUrl!, ...fallbackUrls]);
  }

  static MajedSportSourceConfig? fromMap(Map<String, dynamic> data) {
    if (data['enabled'] == false) {
      return const MajedSportSourceConfig(enabled: false);
    }

    final primary = _parseBaseUrl(data['primaryUrl']);
    if (primary == null) return null;

    final fallbacks = <Uri>[];
    final rawFallbacks = data['fallbackUrls'];
    if (rawFallbacks is List) {
      for (final raw in rawFallbacks) {
        if (fallbacks.length >= 5) break;
        final candidate = _parseBaseUrl(raw);
        if (candidate == null ||
            candidate == primary ||
            fallbacks.contains(candidate)) {
          continue;
        }
        fallbacks.add(candidate);
      }
    }

    return MajedSportSourceConfig(
      enabled: true,
      primaryUrl: primary,
      fallbackUrls: List<Uri>.unmodifiable(fallbacks),
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
        'enabled': enabled,
        'primaryUrl': primaryUrl?.toString(),
        'fallbackUrls': fallbackUrls.map((uri) => uri.toString()).toList(),
      };

  static Uri? _parseBaseUrl(Object? raw) {
    if (raw is! String || raw.trim().isEmpty) return null;
    final parsed = Uri.tryParse(raw.trim());
    if (parsed == null ||
        !MajedSportService._isSafeSourceUri(parsed) ||
        parsed.hasQuery ||
        parsed.hasFragment) {
      return null;
    }

    final path = parsed.path.isEmpty
        ? '/'
        : parsed.path.endsWith('/')
            ? parsed.path
            : '${parsed.path}/';
    return parsed.replace(path: path);
  }
}

class MajedSportMatch {
  const MajedSportMatch({
    required this.id,
    required this.title,
    required this.pageUri,
    required this.day,
    required this.status,
    required this.kickoffText,
    required this.league,
    this.teamLogoUrls = const <String>[],
  });

  final String id;
  final String title;
  final Uri pageUri;
  final MajedSportDay day;
  final MajedSportMatchStatus status;
  final String? kickoffText;
  final String? league;
  final List<String> teamLogoUrls;

  String get statusLabel => switch (status) {
    MajedSportMatchStatus.live => 'جارية الآن',
    MajedSportMatchStatus.finished => 'انتهت',
    MajedSportMatchStatus.upcoming => 'قادمة',
  };
}

class MajedSportFeed {
  const MajedSportFeed({
    required this.matches,
    required this.fetchedAt,
    required this.fromCache,
    this.warning,
  });

  final List<MajedSportMatch> matches;
  final DateTime fetchedAt;
  final bool fromCache;
  final String? warning;
}

class MajedSportPlayerSource {
  const MajedSportPlayerSource({
    required this.playerUri,
    required this.referrerUri,
  });

  final Uri playerUri;
  final Uri referrerUri;
}

class _DownloadedPage {
  const _DownloadedPage({required this.text, required this.uri});

  final String text;
  final Uri uri;
}

class MajedSportService {
  static const _site = 'https://majedsport.lol/';
  static const _initialSiteHosts = <String>{
    'majedsport.lol',
    'www.majedsport.lol',
  };
  static const refreshInterval = Duration(minutes: 1);
  static const _maxBytes = 4 * 1024 * 1024;
  // Football coverage, including stoppage/extra-time allowance. A stale
  // provider 'live' badge must not keep a match listed indefinitely.
  static const Duration _maximumMatchLiveWindow = Duration(hours: 2, minutes: 30);

  // Starts with the current host and learns a replacement only after an HTTPS
  // redirect from an already-known source URL has succeeded.
  final Set<String> _knownSiteHosts = {..._initialSiteHosts};
  final Map<MajedSportDay, MajedSportFeed> _cache = {};

  static const String _sourceConfigCollection = 'app_config';
  static const String _sourceConfigDocument = 'majed_source';
  static const String _sourceConfigCacheKey = 'majed_source_config_v1';
  static const Duration _sourceConfigRefreshInterval = Duration(minutes: 5);
  static const Duration _sourceConfigRequestTimeout = Duration(seconds: 4);

  MajedSportSourceConfig? _sourceConfig;
  DateTime? _sourceConfigCheckedAt;
  Future<MajedSportSourceConfig?>? _sourceConfigPending;

  Future<MajedSportSourceConfig?> _resolveSourceConfig() async {
    final now = DateTime.now();
    final checkedAt = _sourceConfigCheckedAt;
    if (checkedAt != null &&
        now.difference(checkedAt) < _sourceConfigRefreshInterval) {
      return _sourceConfig;
    }

    final pending = _sourceConfigPending;
    if (pending != null) return pending;

    final request = _fetchSourceConfig();
    _sourceConfigPending = request;
    try {
      return await request;
    } finally {
      _sourceConfigPending = null;
    }
  }

  Future<MajedSportSourceConfig?> _fetchSourceConfig() async {
    final cached = _sourceConfig ?? _readCachedSourceConfig();
    _sourceConfig = cached;

    if (Firebase.apps.isEmpty) {
      _sourceConfigCheckedAt = DateTime.now().subtract(
        _sourceConfigRefreshInterval - const Duration(minutes: 1),
      );
      return cached;
    }

    try {
      final snapshot = await FirebaseFirestore.instance
          .collection(_sourceConfigCollection)
          .doc(_sourceConfigDocument)
          .get(const GetOptions(source: Source.server))
          .timeout(_sourceConfigRequestTimeout);
      _sourceConfigCheckedAt = DateTime.now();

      if (!snapshot.exists) return cached;
      final data = snapshot.data();
      if (data == null) return cached;

      final remote = MajedSportSourceConfig.fromMap(data);
      if (remote == null) {
        _sourceConfigCheckedAt = DateTime.now().subtract(
          _sourceConfigRefreshInterval - const Duration(minutes: 1),
        );
        return cached;
      }

      if (!remote.enabled) {
        _sourceConfig = null;
        await _deleteCachedSourceConfig();
        return null;
      }

      _sourceConfig = remote;
      await _writeCachedSourceConfig(remote);
      return remote;
    } catch (_) {
      // Firestore is an optional discovery channel. Keep the last validated
      // local configuration and retry soon; never block the match screen.
      _sourceConfigCheckedAt = DateTime.now().subtract(
        _sourceConfigRefreshInterval - const Duration(minutes: 1),
      );
      return cached;
    }
  }

  MajedSportSourceConfig? _readCachedSourceConfig() {
    try {
      if (!Hive.isBoxOpen('app_settings')) return null;
      final raw = Hive.box<dynamic>('app_settings').get(_sourceConfigCacheKey);
      if (raw is! Map) return null;
      return MajedSportSourceConfig.fromMap(Map<String, dynamic>.from(raw));
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeCachedSourceConfig(
    MajedSportSourceConfig config,
  ) async {
    try {
      if (!Hive.isBoxOpen('app_settings')) return;
      await Hive.box<dynamic>('app_settings').put(
        _sourceConfigCacheKey,
        config.toMap(),
      );
    } catch (_) {
      // A cache-write failure must not interrupt live match discovery.
    }
  }

  Future<void> _deleteCachedSourceConfig() async {
    try {
      if (!Hive.isBoxOpen('app_settings')) return;
      await Hive.box<dynamic>('app_settings').delete(_sourceConfigCacheKey);
    } catch (_) {
      // Firestore's explicit disable flag still applies for this session.
    }
  }

  /// Remote sources are tried in their configured order. The currently
  /// shipped Majed host remains the final recovery option if every remote
  /// entry is stale, unavailable, or misconfigured.
  static List<Uri> sourceOrderForConfig(MajedSportSourceConfig? config) {
    final ordered = <Uri>[];
    for (final source in config?.sourceUrls ?? const <Uri>[]) {
      if (!ordered.contains(source)) ordered.add(source);
    }
    final builtIn = Uri.parse(_site);
    if (!ordered.contains(builtIn)) ordered.add(builtIn);
    return List<Uri>.unmodifiable(ordered);
  }

  void _applyKnownSourceHosts(List<Uri> sources) {
    _knownSiteHosts
      ..clear()
      ..addAll(_initialSiteHosts)
      ..addAll(sources.map((uri) => uri.host.toLowerCase()));
  }

  Future<MajedSportFeed> loadMatches(
    MajedSportDay day, {
    bool forceRefresh = false,
  }) async {
    final cached = _cache[day];
    if (!forceRefresh &&
        cached != null &&
        DateTime.now().difference(cached.fetchedAt) < refreshInterval) {
      return MajedSportFeed(
        matches: cached.matches,
        fetchedAt: cached.fetchedAt,
        fromCache: true,
        warning: cached.warning,
      );
    }

    try {
      final config = await _resolveSourceConfig();
      final sources = sourceOrderForConfig(config);
      _applyKnownSourceHosts(sources);

      MajedSportFeed? firstEmptyFeed;
      Object? lastError;
      for (final source in sources) {
        try {
          final uri = source.resolve(day.path);
          final page = await _downloadPage(
            uri,
            allowedRedirectHosts: Set<String>.of(_knownSiteHosts),
          );
          final matches = parseMatchList(
            page.text,
            day: day,
            baseUri: page.uri,
            allowedSiteHosts: _knownSiteHosts,
          );
          final feed = MajedSportFeed(
            matches: List<MajedSportMatch>.unmodifiable(matches),
            fetchedAt: DateTime.now(),
            fromCache: false,
          );

          if (matches.isNotEmpty) {
            _cache[day] = feed;
            return feed;
          }
          firstEmptyFeed ??= feed;
        } catch (error) {
          lastError = error;
        }
      }

      if (firstEmptyFeed != null) {
        // An empty parse can mean there are genuinely no matches, but it can
        // also mean the provider markup changed temporarily. Preserve a
        // previously known non-empty feed rather than replacing it with an
        // unverified empty result. If no useful cache exists, return the empty
        // feed without persisting it as the new cache value.
        if (cached != null && cached.matches.isNotEmpty) {
          return MajedSportFeed(
            matches: cached.matches,
            fetchedAt: cached.fetchedAt,
            fromCache: true,
            warning: 'تعذّر التحقق من قائمة المباريات الحالية؛ عُرضت آخر بيانات محفوظة.',
          );
        }
        return firstEmptyFeed;
      }
      if (lastError != null) throw lastError;
      throw const FormatException('لم يتم العثور على مصدر صالح لقائمة المباريات.');
    } catch (_) {
      if (cached != null) {
        return MajedSportFeed(
          matches: cached.matches,
          fetchedAt: cached.fetchedAt,
          fromCache: true,
          warning: 'تعذّر تحديث المباريات؛ نعرض آخر نسخة محفوظة.',
        );
      }
      rethrow;
    }
  }

  Future<Uri> loadPlayerUri(MajedSportMatch match) async {
    return (await loadPlayerSource(match)).playerUri;
  }

  Future<MajedSportPlayerSource> loadPlayerSource(
    MajedSportMatch match,
  ) async {
    final page = await _downloadPage(
      match.pageUri,
      // Match pages may redirect between known aliases or a site domain
      // already learned from the match-list page, but may not silently jump
      // to an unrelated public host.
      allowedRedirectHosts: Set<String>.of(_knownSiteHosts),
    );
    // Prefer a statically advertised iframe. If the provider creates its
    // player with JavaScript, load the validated match page itself in WebView
    // so the page scripts can build the player at runtime.
    final playerUri = parsePlayerUri(
      page.text,
      baseUri: page.uri,
    );
    // Do not promote a host seen only after a match-page redirect to the
    // canonical site allowlist. Canonical hosts are learned from a redirected
    // match-list page only after real match cards have been parsed.
    return MajedSportPlayerSource(
      playerUri: playerUri,
      referrerUri: page.uri,
    );
  }

  static List<MajedSportMatch> parseMatchList(
    String html, {
    required MajedSportDay day,
    Uri? baseUri,
    DateTime? nowInMecca,
    Set<String> allowedSiteHosts = const {
      'majedsport.lol',
      'www.majedsport.lol',
    },
  }) {
    _ensureTimeZoneDatabase();
    final cairo = tz.getLocation('Africa/Cairo');
    final riyadh = tz.getLocation('Asia/Riyadh');
    final nowAtMecca = nowInMecca == null
        ? tz.TZDateTime.now(riyadh)
        : tz.TZDateTime.from(nowInMecca, riyadh);
    final nowAtCairo = tz.TZDateTime.from(nowAtMecca, cairo);
    final base = baseUri ?? Uri.parse(_site);
    final document = html_parser.parse(html);
    final seen = <String>{};
    final result = <MajedSportMatch>[];

    for (final card in document.querySelectorAll('.AY_Match')) {
      final href = card.querySelector('a[href]')?.attributes['href']?.trim();
      if (href == null || href.isEmpty) continue;

      final pageUri = base.resolve(href);
      final pageHost = pageUri.host.toLowerCase();
      if (pageUri.scheme != 'https' ||
          (pageHost != base.host.toLowerCase() &&
              !allowedSiteHosts.contains(pageHost)) ||
          !seen.add(pageUri.toString())) {
        continue;
      }

      final classes = card.classes.map((value) => value.toLowerCase()).toSet();
      final text = card.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      // The source often emits adjacent HTML spans without spaces, e.g.
      // Team A04:25 PM0 - 0. Word boundaries can therefore hide a valid time.
      final sourceTime = RegExp(
        r'\d{1,2}:\d{2}\s*(?:AM|PM)|(?:AM|PM)\s*\d{1,2}:\d{2}',
        caseSensitive: false,
      ).firstMatch(text)?.group(0)?.trim();
      final dayOffset = switch (day) {
        MajedSportDay.yesterday => -1,
        MajedSportDay.today => 0,
        MajedSportDay.tomorrow => 1,
      };
      final eventDateInCairo = tz.TZDateTime(
        cairo,
        nowAtCairo.year,
        nowAtCairo.month,
        nowAtCairo.day + dayOffset,
      );
      final kickoffAtMecca = sourceTime == null
          ? null
          : _parseEgyptTimeInMecca(sourceTime, dateInCairo: eventDateInCairo);
      final time = kickoffAtMecca == null
          ? sourceTime
          : _formatMeccaTime(kickoffAtMecca);

      final explicitFinished =
          classes.any((value) => value.contains('finish') || value.contains('ended') || value.contains('complete')) ||
          RegExp(r'\b(?:finished|ended|full\s*time|completed)\b|انتهت|اكتملت|مكتملة', caseSensitive: false).hasMatch(text);
      final sourceSaysLive = classes.any((value) => value == 'live' || value.contains('live'));

      final MajedSportMatchStatus status;
      if (explicitFinished) {
        status = MajedSportMatchStatus.finished;
      } else if (kickoffAtMecca != null) {
        final elapsed = nowAtMecca.difference(kickoffAtMecca);
        if (elapsed.isNegative) {
          // The site's live badge can be stale; a kickoff still in the future
          // in Mecca time is shown as upcoming instead.
          status = MajedSportMatchStatus.upcoming;
        } else if (elapsed >= _maximumMatchLiveWindow) {
          status = MajedSportMatchStatus.finished;
        } else {
          status = MajedSportMatchStatus.live;
        }
      } else {
        // If the source provides no time at all, keep its explicit live status;
        // a missing time is not enough evidence to infer a finished match.
        status = sourceSaysLive
            ? MajedSportMatchStatus.live
            : MajedSportMatchStatus.upcoming;
      }
      if (status == MajedSportMatchStatus.finished) continue;

      final parts = text.split(',');
      final league = parts.length > 1 ? parts.last.trim() : null;

      result.add(
        MajedSportMatch(
          id: pageUri.path,
          title: _titleFromUri(pageUri),
          pageUri: pageUri,
          day: day,
          status: status,
          kickoffText: time,
          league: league == null || league.isEmpty ? null : league,
          teamLogoUrls: _teamLogoUrlsFromCard(card, base),
        ),
      );
    }

    return List.unmodifiable(result);
  }

  /// Reads only labelled team images already embedded in this site's match card.
  /// It does not query another service or affect the match/player URLs.
  static List<String> _teamLogoUrlsFromCard(
    html_dom.Element card,
    Uri baseUri,
  ) {
    final seenLabels = <String>{};
    final seenUrls = <String>{};
    final urls = <String>[];

    for (final image in card.querySelectorAll('img')) {
      final label = <String?>[
        image.attributes['alt'],
        image.attributes['title'],
        image.attributes['data-team'],
        image.attributes['aria-label'],
      ].map((value) => (value ?? '').replaceAll(RegExp(r'\s+'), ' ').trim())
          .firstWhere((value) => value.isNotEmpty, orElse: () => '');
      if (label.isEmpty) continue;

      final normalisedLabel = label.toLowerCase();
      const genericLabels = <String>{
        'logo', 'image', 'team', 'team logo', 'club', 'club logo',
        'crest', 'badge', 'league logo', 'competition logo',
      };
      if (genericLabels.contains(normalisedLabel) ||
          RegExp(r'^(?:team|club)\s*\d+$', caseSensitive: false)
              .hasMatch(label) ||
          RegExp(r'^(?:league|competition)\s+(?:logo|badge|crest)$', caseSensitive: false)
              .hasMatch(label)) {
        continue;
      }

      final rawSource = <String?>[
        image.attributes['data-src'],
        image.attributes['data-lazy-src'],
        image.attributes['data-original'],
        image.attributes['data-original-src'],
        image.attributes['src'],
      ].map((value) => value?.trim() ?? '').firstWhere(
            (value) => value.isNotEmpty && value != 'about:blank',
            orElse: () {
              final srcSet = image.attributes['srcset']?.trim() ?? '';
              if (srcSet.isEmpty) return '';
              return srcSet.split(',').first.trim().split(RegExp(r'\s+')).first;
            },
          );
      if (rawSource.isEmpty) continue;

      final parsedSource = Uri.tryParse(rawSource);
      if (parsedSource == null) continue;
      final imageUri = baseUri.resolveUri(parsedSource);
      if (!_isSafePublicHttpsUri(imageUri) ||
          _isAdvertisingHost(imageUri.host)) {
        continue;
      }

      final labelKey = normalisedLabel;
      final url = imageUri.toString();
      if (!seenLabels.add(labelKey) || !seenUrls.add(url)) continue;
      urls.add(url);
      if (urls.length == 2) break;
    }

    // Match cards use RTL team order; this mirrors source two's visual order.
    return List<String>.unmodifiable(urls.reversed);
  }

  static bool _timeZoneDatabaseInitialized = false;

  static void _ensureTimeZoneDatabase() {
    if (_timeZoneDatabaseInitialized) return;
    tzdata.initializeTimeZones();
    _timeZoneDatabaseInitialized = true;
  }

  static tz.TZDateTime? _parseEgyptTimeInMecca(
    String sourceTime, {
    required DateTime dateInCairo,
  }) {
    _ensureTimeZoneDatabase();
    final match = RegExp(
      r'\b(\d{1,2}):(\d{2})\s*(AM|PM)\b|\b(AM|PM)\s*(\d{1,2}):(\d{2})\b',
      caseSensitive: false,
    ).firstMatch(sourceTime);
    if (match == null) return null;

    final hour12 = int.parse(match.group(1) ?? match.group(5)!);
    final minute = int.parse(match.group(2) ?? match.group(6)!);
    final period = (match.group(3) ?? match.group(4)!).toUpperCase();
    if (hour12 < 1 || hour12 > 12 || minute < 0 || minute > 59) return null;

    final hour24 = (hour12 % 12) + (period == 'PM' ? 12 : 0);
    final cairo = tz.getLocation('Africa/Cairo');
    final riyadh = tz.getLocation('Asia/Riyadh');
    final cairoDateTime = tz.TZDateTime(
      cairo,
      dateInCairo.year,
      dateInCairo.month,
      dateInCairo.day,
      hour24,
      minute,
    );
    return tz.TZDateTime.from(cairoDateTime, riyadh);
  }

  static String _formatMeccaTime(DateTime dateTime) {
    _ensureTimeZoneDatabase();
    final mecca = tz.TZDateTime.from(dateTime, tz.getLocation('Asia/Riyadh'));
    final displayHour = mecca.hour % 12 == 0 ? 12 : mecca.hour % 12;
    final displayPeriod = mecca.hour < 12 ? 'AM' : 'PM';
    return '${displayHour.toString().padLeft(2, '0')}:${mecca.minute.toString().padLeft(2, '0')} $displayPeriod';
  }

  /// Converts a 12-hour Egypt time to Mecca using timezone rules for that date.
  /// Public so seasonal offset and midnight rollover remain testable.
  static String convertEgyptTimeToMecca(
    String sourceTime, {
    required DateTime dateInCairo,
  }) {
    final converted = _parseEgyptTimeInMecca(sourceTime, dateInCairo: dateInCairo);
    return converted == null ? sourceTime : _formatMeccaTime(converted);
  }

  static const _knownAdvertisingHostSuffixes = <String>{
    'doubleclick.net',
    'googlesyndication.com',
    'googleadservices.com',
    'adservice.google.com',
    'popads.net',
    'popcash.net',
    'propellerads.com',
    'exoclick.com',
    'onclickalgo.com',
    'juicyads.com',
    'trafficjunky.net',
    'adsterra.com',
    'ad-maven.com',
    'hilltopads.net',
    'adcash.com',
    'bidvertiser.com',
    'taboola.com',
    'outbrain.com',
    'mgid.com',
    'revcontent.com',
    'zemanta.com',
    'criteo.com',
    'scorecardresearch.com',
  };

  static final RegExp _playerSignal = RegExp(
    r'(?:player|embed(?:ding)?|stream|video|watch|live|match|sport|source|playback|m3u8|hls)',
    caseSensitive: false,
  );

  static bool _isSafePublicHttpsUri(Uri uri) {
    if (uri.scheme.toLowerCase() != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return false;
    }
    final host = uri.host.toLowerCase();
    final publicDnsHost = RegExp(
      r'^(?=.{1,253}$)(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$',
      caseSensitive: false,
    );
    if (!publicDnsHost.hasMatch(host) ||
        InternetAddress.tryParse(host) != null ||
        host == 'localhost' ||
        host.endsWith('.localhost') ||
        host.endsWith('.local') ||
        host.endsWith('.internal') ||
        (uri.hasPort && uri.port != 443)) {
      return false;
    }
    return true;
  }

  static bool _isSafeSourceUri(Uri uri) =>
      _isSafePublicHttpsUri(uri) && (!uri.hasPort || uri.port == 443);

  static bool _isAdvertisingHost(String rawHost) {
    final host = rawHost.toLowerCase().replaceFirst(RegExp(r'\.$'), '');
    for (final domain in _knownAdvertisingHostSuffixes) {
      if (host == domain || host.endsWith('.$domain')) return true;
    }
    return RegExp(
      r'(^|[.-])(ads?|advert|advertising|tracker|tracking|popunder|popup|banner)([.-]|$)',
      caseSensitive: false,
    ).hasMatch(host);
  }

  static int _playerFrameScore(html_dom.Element frame, Uri uri) {
    final metadata = frame.attributes.entries
        .map((entry) => '${entry.key} ${entry.value}')
        .join(' ');
    final route = '${uri.path} ${uri.query}';
    var score = 0;
    if (_playerSignal.hasMatch(metadata)) score += 4;
    if (_playerSignal.hasMatch(route)) score += 3;
    const semanticAttributes = {
      'data-player',
      'data-embed',
      'data-video',
      'data-stream',
    };
    if (semanticAttributes.any(
      (key) => (frame.attributes[key] ?? '').trim().isNotEmpty,
    )) {
      score += 3;
    }
    if (frame.attributes.containsKey('data-src')) score += 1;
    return score;
  }

  static Uri parsePlayerUri(String html, {required Uri baseUri}) {
    final document = html_parser.parse(html);
    final frames = document.querySelectorAll(
      'iframe[src],iframe[data-src],iframe[data-lazy-src],iframe[data-url],'
      'iframe[data-embed],iframe[data-player],iframe[data-video],'
      'iframe[data-iframe],iframe[data-player-url],iframe[data-stream],'
      'iframe[data-embed-url]',
    );
    if (frames.isEmpty) {
      throw const FormatException('لم يتم العثور على مشغل للمباراة.');
    }

    // Discover players by their embedding semantics instead of requiring a
    // fixed provider hostname. Known ad networks and local/private targets are
    // rejected before a candidate can be selected.
    final candidates = <({Uri uri, int score, int frameIndex})>[];
    final seenUris = <String>{};
    for (var frameIndex = 0; frameIndex < frames.length; frameIndex++) {
      final frame = frames[frameIndex];
      final rawUrls = <String?>[
        frame.attributes['data-src'],
        frame.attributes['data-lazy-src'],
        frame.attributes['data-iframe'],
        frame.attributes['data-player-url'],
        frame.attributes['data-stream'],
        frame.attributes['data-embed-url'],
        frame.attributes['src'],
        frame.attributes['data-url'],
        frame.attributes['data-embed'],
        frame.attributes['data-player'],
        frame.attributes['data-video'],
      ];
      for (final rawValue in rawUrls) {
        final raw = rawValue?.trim();
        if (raw == null || raw.isEmpty) continue;
        Uri uri;
        try {
          uri = baseUri.resolve(raw);
        } catch (_) {
          continue;
        }
        if (!_isSafePublicHttpsUri(uri) || _isAdvertisingHost(uri.host)) {
          continue;
        }
        final score = _playerFrameScore(frame, uri);
        if (score < 3 || !seenUris.add(uri.toString())) continue;
        candidates.add((uri: uri, score: score, frameIndex: frameIndex));
      }
    }

    if (candidates.isEmpty) {
      throw const FormatException(
        'لم يُعثر على رابط مشغّل HTTPS واضح في صفحة المباراة؛ تم رفض الإطارات غير المعرّفة أو الإعلانية.',
      );
    }
    candidates.sort((a, b) {
      final scoreOrder = b.score.compareTo(a.score);
      return scoreOrder != 0
          ? scoreOrder
          : b.frameIndex.compareTo(a.frameIndex);
    });
    return candidates.first.uri;
  }

  /// Returns only a validated embedded player URL. A match-page URL is never
  /// accepted as a player; JavaScript-created frames are resolved in a covered
  /// WebView session by the source-one screen.
  static Uri parsePlayerUriOrMatchPage(
    String html, {
    required Uri pageUri,
  }) =>
      parsePlayerUri(html, baseUri: pageUri);

  static String _titleFromUri(Uri uri) {
    // WordPress permalinks end with '/', leaving an empty final segment.
    final segments = uri.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList(growable: false);
    if (segments.isEmpty) return 'مباراة';
    // Uri.pathSegments already returns percent-decoded path segments.
    var slug = segments.last;
    slug = slug.replaceFirst(RegExp(r'^مشاهدة-مباراة-?'), '');
    slug = slug.replaceFirst(RegExp(r'-(?:بث|مباشر|ماجد|اليوم).*$'), '');
    slug = slug.replaceAll('-و-', ' × ');
    slug = slug.replaceAll('-', ' ');
    slug = slug.replaceAll(RegExp(r'\s+'), ' ').trim();
    return slug.isEmpty ? 'مباراة' : slug;
  }

  /// True only when a match-page redirect stays on a site host that was
  /// already established by the match-list discovery flow.
  static bool isKnownSiteRedirectTarget(Uri uri, Set<String> knownSiteHosts) =>
      _isSafeSourceUri(uri) &&
      knownSiteHosts.contains(uri.host.toLowerCase());

  /// Checks the currently configured and verified source hosts.
  bool isKnownSourceUri(Uri uri) =>
      _isSafeSourceUri(uri) && _knownSiteHosts.contains(uri.host.toLowerCase());

  /// Safe HTTPS destinations for hidden player-frame resolution.
  static bool isSafePlayerUri(Uri uri) =>
      _isSafePublicHttpsUri(uri) && !_isAdvertisingHost(uri.host);

  /// True only for a safe external URL that identifies itself as a player page.
  static bool isPlayerPageUri(Uri uri) =>
      isSafePlayerUri(uri) &&
      _playerSignal.hasMatch('${uri.host} ${uri.path} ${uri.query}');

  Future<_DownloadedPage> _downloadPage(
    Uri uri, {
    Set<String>? allowedRedirectHosts,
  }) async {
    if (!_isSafeSourceUri(uri) ||
        !_knownSiteHosts.contains(uri.host.toLowerCase())) {
      throw const FormatException('رابط مصدر المباريات غير صالح أو غير معروف.');
    }

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..maxConnectionsPerHost = 2;

    try {
      var effectiveUri = uri;
      late HttpClientResponse response;
      // Validate every redirect target before making a request to it. Relying
      // on automatic redirects would contact the destination before this code
      // had a chance to reject a private, literal-IP, or non-HTTPS URL.
      for (var redirectCount = 0; ; redirectCount++) {
        final request = await client
            .getUrl(effectiveUri)
            .timeout(const Duration(seconds: 20));
        request.followRedirects = false;
        request.headers
          ..set(HttpHeaders.userAgentHeader, 'AramTv-MajedSport/2.0')
          ..set(HttpHeaders.acceptHeader, 'text/html,application/xhtml+xml');

        response = await request.close().timeout(
          const Duration(seconds: 20),
        );
        final status = response.statusCode;
        if (status >= 300 && status < 400) {
          final location = response.headers.value(HttpHeaders.locationHeader);
          await response.drain<void>().timeout(const Duration(seconds: 20));
          if (location == null || location.trim().isEmpty || redirectCount >= 5) {
            throw const FormatException(
              'تم رفض تحويل المصدر: عنوان التحويل مفقود أو تجاوز الحد المسموح.',
            );
          }
          final nextUri = effectiveUri.resolve(location.trim());
          final redirectAllowed = allowedRedirectHosts == null
              ? _isSafeSourceUri(nextUri)
              : isKnownSiteRedirectTarget(nextUri, allowedRedirectHosts);
          if (!redirectAllowed) {
            throw FormatException(
              allowedRedirectHosts == null
                  ? 'تم رفض تحويل صفحة المصدر إلى عنوان غير آمن.'
                  : 'تم رفض تحويل صفحة المباراة إلى نطاق غير معروف.',
            );
          }
          effectiveUri = nextUri;
          continue;
        }

        if (status < 200 || status >= 300) {
          throw HttpException(
            'تعذّر تحميل صفحة المصدر (HTTP $status).',
            uri: effectiveUri,
          );
        }
        break;
      }

      final bytes = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 20))) {
        if (bytes.length + chunk.length > _maxBytes) {
          throw const FormatException('صفحة المصدر أكبر من الحد المسموح.');
        }
        bytes.addAll(chunk);
      }
      return _DownloadedPage(
        text: utf8.decode(bytes, allowMalformed: true),
        uri: effectiveUri,
      );
    } finally {
      client.close(force: true);
    }
  }
}
