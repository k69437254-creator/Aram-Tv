import 'dart:convert';
import 'dart:io';

import 'package:hive/hive.dart';
import 'package:html/parser.dart' as html_parser;

import '../../data/models/models.dart';

class TvEventsMatch {
  const TvEventsMatch({
    required this.id,
    required this.homeTeam,
    required this.awayTeam,
    required this.league,
    required this.kickoffUtc,
    required this.status,
    required this.tvChannels,
    this.country = '',
    this.matchPageUrl,
    this.scoreText,
  });

  final String id;
  final String homeTeam;
  final String awayTeam;
  final String league;
  final DateTime kickoffUtc;
  final String status;
  final List<String> tvChannels;
  final String country;
  final String? matchPageUrl;
  final String? scoreText;

  factory TvEventsMatch.fromJson(Map<String, dynamic> json) {
    final home = (json['home_team'] ?? '').toString().trim();
    final away = (json['away_team'] ?? '').toString().trim();
    final kickoff = DateTime.tryParse((json['kickoff_utc'] ?? '').toString());

    if (home.isEmpty || away.isEmpty || kickoff == null) {
      throw const FormatException('Invalid TVEvents match record.');
    }

    final rawScore = json['score'];
    final scoreText = rawScore is Map ? _extractScore(rawScore) : null;
    final matchPageUrl = (json['match_url'] ?? '').toString().trim();
    final country = (json['country'] ?? '').toString().trim();

    final rawChannels = json['tv_channels'];
    final channels = rawChannels is List
        ? rawChannels
            .map((value) => value.toString().trim())
            .where((value) => value.isNotEmpty)
            .toSet()
            .toList()
        : <String>[];

    return TvEventsMatch(
      id: (json['id'] ?? '${home}_$away').toString(),
      homeTeam: home,
      awayTeam: away,
      league: (json['league'] ?? '').toString().trim(),
      kickoffUtc: kickoff.toUtc(),
      status: _normalizeStatus((json['status'] ?? 'prematch').toString()),
      tvChannels: List.unmodifiable(channels),
      country: country,
      matchPageUrl: matchPageUrl.isEmpty ? null : matchPageUrl,
      scoreText: scoreText,
    );
  }
}

String? _extractScore(Map score) {
  final finalScore = (score['final'] ?? '').toString().trim();
  if (finalScore.isNotEmpty && finalScore.toLowerCase() != 'null') {
    return finalScore;
  }
  final live = score['live'];
  if (live is String &&
      live.trim().isNotEmpty &&
      live.toLowerCase() != 'null') {
    return live.trim();
  }
  if (live is Map) {
    final home = (live['home'] ?? live['home_score'] ?? '').toString().trim();
    final away = (live['away'] ?? live['away_score'] ?? '').toString().trim();
    if (home.isNotEmpty && away.isNotEmpty) return '$home:$away';
  }
  return null;
}

String _normalizeStatus(String raw) {
  final value = raw.trim().toLowerCase();
  if (const {
    'live',
    'inprogress',
    'in_progress',
    '1h',
    '2h',
    'ht',
  }.contains(value)) return 'live';
  if (const {
    'finished',
    'ft',
    'aet',
    'pen',
    'full_time',
    'ended',
  }.contains(value)) return 'finished';
  if (const {'postponed', 'pst', 'delayed'}.contains(value)) return 'postponed';
  if (const {'cancelled', 'canceled', 'canc'}.contains(value))
    return 'cancelled';
  return 'prematch';
}

class TvEventsFeed {
  const TvEventsFeed({
    required this.matches,
    required this.generatedAtUtc,
    required this.savedAt,
    required this.isFromCache,
    this.warning,
  });

  final List<TvEventsMatch> matches;
  final DateTime? generatedAtUtc;
  final DateTime savedAt;
  final bool isFromCache;
  final String? warning;

  TvEventsFeed asCached() => TvEventsFeed(
        matches: matches,
        generatedAtUtc: generatedAtUtc,
        savedAt: savedAt,
        isFromCache: true,
        warning: null,
      );
}

class TvEventsTeamLogos {
  const TvEventsTeamLogos({this.homeUrl, this.awayUrl});
  final String? homeUrl;
  final String? awayUrl;
}

class _TeamLogoCandidate {
  const _TeamLogoCandidate(this.url, this.altKey, this.fileKey);
  final String url;
  final String altKey;
  final String fileKey;
}

class TvEventsMatchService {
  static const String _cachePayloadPrefix = 'tvevents_soccer_all_payload_v3_';
  static const String _cacheSavedAtPrefix = 'tvevents_soccer_all_saved_at_v3_';
  static const String _lastRequestAtKey =
      'tvevents_soccer_all_last_request_ms_v3';

  // The app checks every 10 seconds. TVEvents states that the feed itself is
  // refreshed about every 60 seconds and asks clients to wait at least 5 sec
  // between requests. This cache satisfies the published 1 request / 5 sec limit.
  static const Duration _cacheLifetime = Duration(seconds: 10);
  static const Duration _minimumRequestInterval = Duration(seconds: 5);
  static const int _maximumPayloadBytes = 5 * 1024 * 1024;
  static const int _maximumMatches = 250;
  static final HttpClient _logoClient = HttpClient()
    ..connectionTimeout = const Duration(seconds: 8)
    ..maxConnectionsPerHost = 2;

  final Map<String, Future<TvEventsTeamLogos>> _teamLogoRequests = {};
  final Map<String, TvEventsTeamLogos> _teamLogoMemory = {};

  Future<TvEventsTeamLogos> teamLogosFor(TvEventsMatch match) {
    final cached = _teamLogoMemory[match.id];
    if (cached != null) return Future.value(cached);
    return _teamLogoRequests.putIfAbsent(match.id, () async {
      try {
        final logos = await _resolveTeamLogos(match);
        _teamLogoMemory[match.id] = logos;
        return logos;
      } catch (_) {
        const empty = TvEventsTeamLogos();
        _teamLogoMemory[match.id] = empty;
        return empty;
      }
    });
  }

  Future<TvEventsTeamLogos> _resolveTeamLogos(TvEventsMatch match) async {
    final homeKey = TvEventsTeamNames.normalizeTeamKey(match.homeTeam);
    final awayKey = TvEventsTeamNames.normalizeTeamKey(match.awayTeam);
    final settings = Hive.box<dynamic>('app_settings');
    final homeCached = _cachedTeamLogo(settings, homeKey);
    final awayCached = _cachedTeamLogo(settings, awayKey);
    if (homeCached != null && awayCached != null) {
      return TvEventsTeamLogos(homeUrl: homeCached, awayUrl: awayCached);
    }
    final rawPage = match.matchPageUrl;
    final pageUri = rawPage == null ? null : Uri.tryParse(rawPage);
    if (pageUri == null ||
        pageUri.scheme != 'https' ||
        !{
          'tvevents.org',
          'www.tvevents.org',
        }.contains(pageUri.host.toLowerCase()) ||
        !pageUri.path.startsWith('/Soccer.php/')) {
      return TvEventsTeamLogos(homeUrl: homeCached, awayUrl: awayCached);
    }
    final scraped = await _scrapeTeamLogoUrls(pageUri, match);
    final homeUrl = homeCached ?? scraped[homeKey];
    final awayUrl = awayCached ?? scraped[awayKey];
    if (homeUrl != null)
      await settings.put('tvevents_team_logo_v1_$homeKey', homeUrl);
    if (awayUrl != null)
      await settings.put('tvevents_team_logo_v1_$awayKey', awayUrl);
    return TvEventsTeamLogos(homeUrl: homeUrl, awayUrl: awayUrl);
  }

  String? _cachedTeamLogo(Box<dynamic> settings, String teamKey) {
    if (teamKey.isEmpty) return null;
    final value = settings.get('tvevents_team_logo_v1_$teamKey');
    if (value is! String) return null;
    final uri = Uri.tryParse(value);
    return uri != null && _isTrustedLogoUri(uri) ? value : null;
  }

  Future<Map<String, String>> _scrapeTeamLogoUrls(
    Uri pageUri,
    TvEventsMatch match,
  ) async {
    try {
      final request =
          await _logoClient.getUrl(pageUri).timeout(const Duration(seconds: 8));
      request.followRedirects = true;
      request.maxRedirects = 3;
      request.headers
        ..set(HttpHeaders.acceptHeader, 'text/html,application/xhtml+xml')
        ..set(HttpHeaders.userAgentHeader, 'AramTV-TeamBadge/1.0');
      final response = await request.close().timeout(
            const Duration(seconds: 8),
          );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await response.drain<void>();
        return const {};
      }
      final bytes = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 8))) {
        if (bytes.length + chunk.length > 2 * 1024 * 1024) return const {};
        bytes.addAll(chunk);
      }
      final document = html_parser.parse(
        utf8.decode(bytes, allowMalformed: true),
      );
      final candidates = <_TeamLogoCandidate>[];
      for (final image in document.querySelectorAll('img')) {
        final raw =
            image.attributes['src'] ?? image.attributes['data-src'] ?? '';
        if (raw.isEmpty) continue;
        final uri = pageUri.resolve(raw);
        if (!_isTrustedLogoUri(uri)) continue;
        final altKey = TvEventsTeamNames.normalizeTeamKey(
          image.attributes['alt'] ?? '',
        );
        final file = uri.pathSegments.isEmpty ? '' : uri.pathSegments.last;
        final stem = file.contains('.')
            ? file.substring(0, file.lastIndexOf('.'))
            : file;
        final fileKey = TvEventsTeamNames.normalizeTeamKey(
          stem.split('_').last,
        );
        candidates.add(_TeamLogoCandidate(uri.toString(), altKey, fileKey));
      }
      bool matches(String candidate, String team) =>
          candidate.isNotEmpty &&
          (candidate == team ||
              (candidate.length >= 4 && team.contains(candidate)) ||
              (team.length >= 4 && candidate.contains(team)));
      final homeKey = TvEventsTeamNames.normalizeTeamKey(match.homeTeam);
      final awayKey = TvEventsTeamNames.normalizeTeamKey(match.awayTeam);
      String? homeUrl;
      String? awayUrl;
      for (final candidate in candidates) {
        if (homeUrl == null &&
            (matches(candidate.altKey, homeKey) ||
                matches(candidate.fileKey, homeKey))) {
          homeUrl = candidate.url;
        }
        if (awayUrl == null &&
            (matches(candidate.altKey, awayKey) ||
                matches(candidate.fileKey, awayKey))) {
          awayUrl = candidate.url;
        }
      }
      if (homeUrl != null && awayUrl != null) {
        return {homeKey: homeUrl, awayKey: awayUrl};
      }
      return {
        if (homeUrl != null) homeKey: homeUrl,
        if (awayUrl != null) awayKey: awayUrl,
      };
    } catch (_) {
      return const {};
    }
  }

  static bool _isTrustedLogoUri(Uri uri) =>
      uri.scheme == 'https' &&
      uri.host.toLowerCase() == 'img.tvevents.org' &&
      uri.path.startsWith('/image/');

  Future<TvEventsFeed> load({bool refresh = false, DateTime? day}) async {
    final requestedDay = day ?? DateTime.now();
    final date = _dateKey(requestedDay);
    final settings = Hive.box<dynamic>('app_settings');
    final payloadKey = '$_cachePayloadPrefix$date';
    final savedAtKey = '$_cacheSavedAtPrefix$date';
    final cached = _readCache(settings, date);
    final now = DateTime.now();

    if (!refresh &&
        cached != null &&
        now.difference(cached.savedAt) < _cacheLifetime) {
      return cached;
    }

    final nowMs = now.millisecondsSinceEpoch;
    final lastRequestAt = settings.get(_lastRequestAtKey);
    if (lastRequestAt is int &&
        nowMs - lastRequestAt < _minimumRequestInterval.inMilliseconds) {
      if (cached != null) {
        return cached.asCached();
      }
      throw const HttpException('يرجى الانتظار قليلاً قبل طلب تاريخ آخر.');
    }

    await settings.put(_lastRequestAtKey, nowMs);

    try {
      final payload = await _downloadPayload(date);
      final decoded = jsonDecode(payload);
      if (decoded is! Map<String, dynamic> || decoded['matches'] is! List) {
        throw const FormatException('استجابة جدول المباريات غير صالحة.');
      }

      final meta = decoded['meta'];
      final generatedText =
          meta is Map ? meta['generated_utc']?.toString() : null;
      final generatedAt = generatedText == null
          ? null
          : DateTime.tryParse(generatedText)?.toUtc();

      final rawMatches = decoded['matches'] as List;
      final matches = <TvEventsMatch>[];
      for (final value in rawMatches) {
        if (value is! Map) continue;
        try {
          final match = TvEventsMatch.fromJson(
            Map<String, dynamic>.from(value),
          );
          if (TvEventsCompetitionFilter.isRelevant(match)) matches.add(match);
        } on FormatException {
          // Skip a malformed record without discarding valid fixtures.
        }
      }

      _sortMatches(matches);
      final savedAt = DateTime.now();
      await settings.put(payloadKey, payload);
      await settings.put(savedAtKey, savedAt.millisecondsSinceEpoch);
      final warning = rawMatches.length >= _maximumMatches
          ? 'وصل المصدر إلى الحد الأقصى البالغ 250 مباراة لهذا اليوم؛ قد توجد نتائج إضافية غير معروضة.'
          : null;

      return TvEventsFeed(
        matches: List.unmodifiable(matches),
        generatedAtUtc: generatedAt,
        savedAt: savedAt,
        isFromCache: false,
        warning: warning,
      );
    } catch (_) {
      if (cached != null) {
        return cached.asCached();
      }
      rethrow;
    }
  }

  TvEventsFeed? _readCache(Box<dynamic> settings, String date) {
    final payload = settings.get('$_cachePayloadPrefix$date');
    final savedAtMs = settings.get('$_cacheSavedAtPrefix$date');
    if (payload is! String || savedAtMs is! int) return null;

    try {
      final decoded = jsonDecode(payload);
      if (decoded is! Map<String, dynamic> || decoded['matches'] is! List) {
        return null;
      }
      final meta = decoded['meta'];
      final generatedText =
          meta is Map ? meta['generated_utc']?.toString() : null;
      final generatedAt = generatedText == null
          ? null
          : DateTime.tryParse(generatedText)?.toUtc();
      final matches = <TvEventsMatch>[];
      for (final value in decoded['matches'] as List) {
        if (value is! Map) continue;
        try {
          final match = TvEventsMatch.fromJson(
            Map<String, dynamic>.from(value),
          );
          if (TvEventsCompetitionFilter.isRelevant(match)) matches.add(match);
        } on FormatException {
          continue;
        }
      }
      _sortMatches(matches);
      final savedAt = DateTime.fromMillisecondsSinceEpoch(savedAtMs);
      return TvEventsFeed(
        matches: List.unmodifiable(matches),
        generatedAtUtc: generatedAt,
        savedAt: savedAt,
        isFromCache: true,
        warning: (decoded['matches'] as List).length >= _maximumMatches
            ? 'وصل المصدر إلى الحد الأقصى البالغ 250 مباراة لهذا اليوم؛ قد توجد نتائج إضافية غير معروضة.'
            : null,
      );
    } catch (_) {
      return null;
    }
  }

  Future<String> _downloadPayload(String date) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..maxConnectionsPerHost = 1;
    try {
      // No league parameter: request all soccer competitions for this day.
      // The API's date calendar is America/New_York; the UI offers a calendar
      // date and the response timestamps are converted to the device timezone.
      final uri = Uri.https('tvevents.org', '/api/v1/matches', {
        'sport': 'soccer',
        'date': date,
        'limit': '250',
      });
      final request =
          await client.getUrl(uri).timeout(const Duration(seconds: 15));
      request.headers
        ..set(HttpHeaders.acceptHeader, 'application/json')
        ..set(
          HttpHeaders.userAgentHeader,
          'AramTV-MatchSchedule/1.0 (TVEvents.org attribution)',
        );
      final response = await request.close().timeout(
            const Duration(seconds: 15),
          );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          'تعذّر جلب جدول المباريات (HTTP ${response.statusCode}).',
          uri: uri,
        );
      }
      final bytes = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 15))) {
        if (bytes.length + chunk.length > _maximumPayloadBytes) {
          throw const FormatException('حجم جدول المباريات أكبر من المتوقع.');
        }
        bytes.addAll(chunk);
      }
      return utf8.decode(bytes);
    } finally {
      client.close(force: true);
    }
  }

  // TVEvents documents its date parameter in America/New_York. Convert
  // local calendar noon to that calendar before formatting the request date;
  // this avoids using Iraq's date boundary as the provider's date boundary.
  static String _dateKey(DateTime value) {
    final localNoon = DateTime(value.year, value.month, value.day, 12);
    final utc = localNoon.toUtc();
    final eastern = utc.add(
      Duration(hours: _isUsEasternDaylightTime(utc) ? -4 : -5),
    );
    return '${eastern.year.toString().padLeft(4, '0')}-'
        '${eastern.month.toString().padLeft(2, '0')}-'
        '${eastern.day.toString().padLeft(2, '0')}';
  }

  static bool _isUsEasternDaylightTime(DateTime utc) {
    final year = utc.year;
    final daylightStart = _nthSundayUtc(year, DateTime.march, 2, 7);
    final standardStart = _nthSundayUtc(year, DateTime.november, 1, 6);
    return !utc.isBefore(daylightStart) && utc.isBefore(standardStart);
  }

  static DateTime _nthSundayUtc(int year, int month, int occurrence, int hour) {
    final firstDay = DateTime.utc(year, month, 1, hour);
    final daysUntilSunday = (DateTime.sunday - firstDay.weekday + 7) % 7;
    return firstDay.add(Duration(days: daysUntilSunday + 7 * (occurrence - 1)));
  }

  static void _sortMatches(List<TvEventsMatch> matches) {
    matches.sort((a, b) {
      final rank = _statusRank(a.status).compareTo(_statusRank(b.status));
      if (rank != 0) return rank;
      if (a.status == 'finished') return b.kickoffUtc.compareTo(a.kickoffUtc);
      return a.kickoffUtc.compareTo(b.kickoffUtc);
    });
  }

  static int _statusRank(String status) {
    switch (status) {
      case 'live':
        return 0;
      case 'prematch':
        return 1;
      case 'postponed':
        return 2;
      case 'finished':
        return 3;
      default:
        return 4;
    }
  }
}

/// Arabic labels and allow-list for the nine selected domestic leagues.
class TvEventsCompetitionFilter {
  TvEventsCompetitionFilter._();

  static const Map<String, String> _arabicLabels = {
    'premierleague2': 'الدوري الإنجليزي للشباب',
    'premierleague': 'الدوري الإنجليزي الممتاز',
    'englishpremierleague': 'الدوري الإنجليزي الممتاز',
    'epl': 'الدوري الإنجليزي الممتاز',
    'championship': 'دوري البطولة الإنجليزية',
    'eflchampionship': 'دوري البطولة الإنجليزية',
    'laligahypermotion': 'دوري الدرجة الثانية الإسباني',
    'laliga2': 'دوري الدرجة الثانية الإسباني',
    'segundadivision': 'دوري الدرجة الثانية الإسباني',
    'laliga': 'الدوري الإسباني',
    'spanishlaliga': 'الدوري الإسباني',
    'primera': 'الدوري الإسباني',
    'serieb': 'دوري الدرجة الثانية الإيطالي',
    'seriea': 'الدوري الإيطالي',
    'italianseriea': 'الدوري الإيطالي',
    'ligue2': 'دوري الدرجة الثانية الفرنسي',
    'ligue1': 'الدوري الفرنسي',
    'frenchligue1': 'الدوري الفرنسي',
    'bundesliga': 'الدوري الألماني',
    'germanbundesliga': 'الدوري الألماني',
    '2bundesliga': 'دوري الدرجة الثانية الألماني',
    'bundesliga2': 'دوري الدرجة الثانية الألماني',
    'eredivisie': 'الدوري الهولندي',
    'dutcheredivisie': 'الدوري الهولندي',
    'primeiraliga': 'الدوري البرتغالي',
    'ligaportugal': 'الدوري البرتغالي',
    'portugueseprimeiraliga': 'الدوري البرتغالي',
    'uefachampionsleague': 'دوري أبطال أوروبا',
    'championsleague': 'دوري أبطال أوروبا',
    'ucl': 'دوري أبطال أوروبا',
    'uefaeuropaleague': 'الدوري الأوروبي',
    'europaleague': 'الدوري الأوروبي',
    'uel': 'الدوري الأوروبي',
    'uefaeuropaconferenceleague': 'دوري المؤتمر الأوروبي',
    'europaconferenceleague': 'دوري المؤتمر الأوروبي',
    'uecl': 'دوري المؤتمر الأوروبي',
    'saudiproleague': 'دوري روشن السعودي',
    'saudipremierleague': 'دوري روشن السعودي',
    'roshnleague': 'دوري روشن السعودي',
    'roshnsaudileague': 'دوري روشن السعودي',
    'iraqstarsleague': 'الدوري العراقي',
    'iraqipremierleague': 'الدوري العراقي',
    'iraqpremierleague': 'الدوري العراقي',
    'iraqileague': 'الدوري العراقي',
    'scottishpremiership': 'الدوري الاسكتلندي الممتاز',
    'turkishsuperlig': 'الدوري التركي الممتاز',
    'superlig': 'الدوري التركي الممتاز',
    'belgianproleague': 'الدوري البلجيكي',
    'jupilerproleague': 'الدوري البلجيكي',
    'greeksuperleague': 'الدوري اليوناني',
    'majorleaguesoccer': 'الدوري الأمريكي',
    'mls': 'الدوري الأمريكي',
    'brasileirao': 'الدوري البرازيلي',
    'brazilianseriea': 'الدوري البرازيلي',
    'ligamx': 'الدوري المكسيكي',
    'j1league': 'الدوري الياباني',
    'chinesesuperleague': 'الدوري الصيني',
    'fifaworldcup': 'كأس العالم',
    'worldcup': 'كأس العالم',
    'afcon': 'كأس أمم أفريقيا',
    'asiancup': 'كأس آسيا',
    'copaamerica': 'كوبا أمريكا',
    'euro': 'بطولة أمم أوروبا',
    'facup': 'كأس الاتحاد الإنجليزي',
    'eflcup': 'كأس رابطة الأندية الإنجليزية',
    'carabaocup': 'كأس رابطة الأندية الإنجليزية',
    'copadelrey': 'كأس ملك إسبانيا',
    'coppaitalia': 'كأس إيطاليا',
    'coupedefrance': 'كأس فرنسا',
    'dfbpokal': 'كأس ألمانيا',
  };

  static const List<String> majorLeagueOrder = [
    'premierleague',
    'laliga',
    'bundesliga',
    'seriea',
    'primeiraliga',
    'ligue1',
    'eredivisie',
    'roshnleague',
    'iraqleague',
  ];

  static const Map<String, String> majorLeagueLabels = {
    'laliga': 'الدوري الإسباني',
    'premierleague': 'الدوري الإنجليزي الممتاز',
    'seriea': 'الدوري الإيطالي',
    'bundesliga': 'الدوري الألماني',
    'ligue1': 'الدوري الفرنسي',
    'primeiraliga': 'الدوري البرتغالي',
    'eredivisie': 'الدوري الهولندي',
    'roshnleague': 'دوري روشن السعودي',
    'iraqleague': 'الدوري العراقي',
  };

  static const Map<String, List<String>> _majorAliases = {
    'laliga': ['laliga', 'spanishlaliga'],
    'premierleague': ['premierleague', 'englishpremierleague', 'epl'],
    'seriea': ['italianseriea', 'seriea'],
    'bundesliga': ['germanbundesliga', 'bundesliga'],
    'ligue1': ['frenchligue1', 'ligue1'],
    'primeiraliga': ['portugueseprimeiraliga', 'primeiraliga', 'ligaportugal'],
    'eredivisie': [
      'dutcheredivisie',
      'eredivisie',
      'vriendenloterijeredivisie'
    ],
    'roshnleague': [
      'saudiproleague',
      'saudipremierleague',
      'roshnsaudileague',
      'roshnleague',
    ],
    // Iraq aliases always contain "iraq" so Qatar Stars League never matches.
    'iraqleague': [
      'iraqstarsleague',
      'iraqipremierleague',
      'iraqpremierleague',
      'iraqileague',
    ],
  };

  static String? majorLeagueKey(String rawLeague) {
    final key = _normalizeLeague(rawLeague);
    if (key.isEmpty) return null;

    // Block lower divisions and age/reserve competitions before alias matching.
    for (final excluded in const [
      'premierleague2',
      'laliga2',
      'laligahypermotion',
      'segundadivision',
      'serieb',
      'seriec',
      'ligue2',
      '2bundesliga',
      'bundesliga2',
      'ligaportugal2',
      'primeiraliga2',
    ]) {
      if (key.startsWith(excluded)) return null;
    }
    if (const [
      'women',
      'womens',
      'feminine',
      'femenina',
      'youth',
      'reserve',
      'academy',
      'primavera',
      'u17',
      'u18',
      'u19',
      'u20',
      'u21',
      'u23',
    ].any((marker) => key.contains(marker))) {
      return null;
    }

    for (final leagueKey in majorLeagueOrder) {
      for (final alias in _majorAliases[leagueKey]!) {
        if (_matchesMajorAlias(key, alias, leagueKey)) return leagueKey;
      }
    }
    return null;
  }

  static bool _matchesMajorAlias(String key, String alias, String leagueKey) {
    if (key == alias) return true;
    if (!key.startsWith(alias)) return false;

    var suffix = key.substring(alias.length);
    if (suffix.startsWith('season')) suffix = suffix.substring('season'.length);
    if (_isSeasonSuffix(suffix)) return true;

    const approvedSponsors = <String, List<String>>{
      'laliga': ['easports'],
      'seriea': ['tim', 'enilive'],
      'ligue1': ['mcdonalds', 'ubereats'],
      'primeiraliga': ['betclic', 'sagres'],
    };
    for (final sponsor in approvedSponsors[leagueKey] ?? const <String>[]) {
      if (!suffix.startsWith(sponsor)) continue;
      var season = suffix.substring(sponsor.length);
      if (season.startsWith('season'))
        season = season.substring('season'.length);
      return season.isEmpty || _isSeasonSuffix(season);
    }
    return false;
  }

  static bool _isSeasonSuffix(String suffix) =>
      RegExp(r'^20\d{2}(?:(?:\d{2})|20\d{2})?$').hasMatch(suffix);

  static bool isRelevant(TvEventsMatch match) =>
      match.homeTeam.trim().isNotEmpty &&
      match.awayTeam.trim().isNotEmpty &&
      majorLeagueKey(match.league) != null;

  static String arabicLabel(String rawLeague) {
    final majorKey = majorLeagueKey(rawLeague);
    if (majorKey != null) return majorLeagueLabels[majorKey]!;
    final key = _normalizeLeague(rawLeague);
    if (key.isEmpty) return 'بطولة غير محددة';
    final exact = _arabicLabels[key];
    if (exact != null) return exact;
    // Provider competition labels sometimes append sponsor/season text.
    // Prefix matching keeps those variants in the same league group.
    final aliases = _arabicLabels.entries.toList()
      ..sort((a, b) => b.key.length.compareTo(a.key.length));
    for (final entry in aliases) {
      if (entry.key.length >= 6 && key.startsWith(entry.key))
        return entry.value;
    }
    return TvEventsTeamNames.arabicFallback(rawLeague);
  }

  static String _normalizeLeague(String raw) => raw
      .toLowerCase()
      .replaceAll('á', 'a')
      .replaceAll('à', 'a')
      .replaceAll('ä', 'a')
      .replaceAll('â', 'a')
      .replaceAll('ã', 'a')
      .replaceAll('é', 'e')
      .replaceAll('è', 'e')
      .replaceAll('ë', 'e')
      .replaceAll('ê', 'e')
      .replaceAll('í', 'i')
      .replaceAll('ì', 'i')
      .replaceAll('ï', 'i')
      .replaceAll('î', 'i')
      .replaceAll('ó', 'o')
      .replaceAll('ò', 'o')
      .replaceAll('ö', 'o')
      .replaceAll('ô', 'o')
      .replaceAll('õ', 'o')
      .replaceAll('ú', 'u')
      .replaceAll('ù', 'u')
      .replaceAll('ü', 'u')
      .replaceAll('û', 'u')
      .replaceAll('ñ', 'n')
      .replaceAll('ç', 'c')
      .replaceAll(RegExp(r'[^a-z0-9]'), '');
}

/// Arabic display names plus bilingual search terms for common European clubs.
/// Unknown names are transliterated to Arabic rather than displayed in Latin script.
class TvEventsTeamNames {
  TvEventsTeamNames._();

  static const Map<String, String> _knownNames = {
    'realmadrid': 'ريال مدريد',
    'realmadridcf': 'ريال مدريد',
    'barcelona': 'برشلونة',
    'fcbarcelona': 'برشلونة',
    'barca': 'برشلونة',
    'atleticomadrid': 'أتلتيكو مدريد',
    'atleticodemadrid': 'أتلتيكو مدريد',
    'atletico': 'أتلتيكو مدريد',
    'athleticclub': 'أتلتيك بلباو',
    'athleticbilbao': 'أتلتيك بلباو',
    'girona': 'جيرونا',
    'realsociedad': 'ريال سوسيداد',
    'realbetis': 'ريال بيتيس',
    'betis': 'ريال بيتيس',
    'sevilla': 'إشبيلية',
    'sevillafc': 'إشبيلية',
    'villarreal': 'فياريال',
    'valencia': 'فالنسيا',
    'osasuna': 'أوساسونا',
    'getafe': 'خيتافي',
    'celta': 'سيلتا فيغو',
    'celtavigo': 'سيلتا فيغو',
    'mallorca': 'مايوركا',
    'alaves': 'ألافيس',
    'espanyol': 'إسبانيول',
    'levante': 'ليفانتي',
    'rayo': 'رايو فاييكانو',
    'rayovallecano': 'رايو فاييكانو',
    'elche': 'إلتشي',
    'oviedo': 'ريال أوفييدو',
    'realoviedo': 'ريال أوفييدو',
    'laspalmas': 'لاس بالماس',
    'leganes': 'ليغانيس',
    'valladolid': 'بلد الوليد',
    'granada': 'غرناطة',
    'almeria': 'ألميريا',
    'cadiz': 'قادش',
    'cadizcf': 'قادش',
    'arsenal': 'أرسنال',
    'liverpool': 'ليفربول',
    'chelsea': 'تشيلسي',
    'manchestercity': 'مانشستر سيتي',
    'mancity': 'مانشستر سيتي',
    'manchesterunited': 'مانشستر يونايتد',
    'manutd': 'مانشستر يونايتد',
    'manunited': 'مانشستر يونايتد',
    'tottenham': 'توتنهام',
    'tottenhamhotspur': 'توتنهام هوتسبير',
    'newcastle': 'نيوكاسل يونايتد',
    'newcastleunited': 'نيوكاسل يونايتد',
    'astonvilla': 'أستون فيلا',
    'brighton': 'برايتون',
    'brightonhovealbion': 'برايتون',
    'coventry': 'كوفنتري سيتي',
    'coventrycity': 'كوفنتري سيتي',
    'hull': 'هال سيتي',
    'hullcity': 'هال سيتي',
    'brightonandhovealbion': 'برايتون',
    'westham': 'وست هام',
    'westhamunited': 'وست هام يونايتد',
    'crystalpalace': 'كريستال بالاس',
    'nottinghamforest': 'نوتنغهام فورست',
    'wolverhampton': 'ولفرهامبتون',
    'wolverhamptonwanderers': 'ولفرهامبتون',
    'wolves': 'ولفرهامبتون',
    'brentford': 'برينتفورد',
    'everton': 'إيفرتون',
    'fulham': 'فولهام',
    'bournemouth': 'بورنموث',
    'afcbournemouth': 'بورنموث',
    'burnley': 'بيرنلي',
    'leeds': 'ليدز يونايتد',
    'leedsunited': 'ليدز يونايتد',
    'sunderland': 'سندرلاند',
    'leicester': 'ليستر سيتي',
    'leicestercity': 'ليستر سيتي',
    'ipswich': 'إيبسويتش تاون',
    'ipswichtown': 'إيبسويتش تاون',
    'southampton': 'ساوثهامبتون',
    'westbromwichalbion': 'وست بروميتش ألبيون',
    'sheffieldunited': 'شيفيلد يونايتد',
    'sheffieldwednesday': 'شيفيلد وينزداي',
    'middlesbrough': 'ميدلزبره',
    'bayernmunich': 'بايرن ميونخ',
    'bayern': 'بايرن ميونخ',
    'borussiadortmund': 'بوروسيا دورتموند',
    'dortmund': 'بوروسيا دورتموند',
    'bayerleverkusen': 'باير ليفركوزن',
    'leverkusen': 'باير ليفركوزن',
    'rbleipzig': 'لايبزيغ',
    'leipzig': 'لايبزيغ',
    'eintrachtfrankfurt': 'آينتراخت فرانكفورت',
    'stuttgart': 'شتوتغارت',
    'wolfsburg': 'فولفسبورغ',
    'hoffenheim': 'هوفنهايم',
    'parissaintgermain': 'باريس سان جيرمان',
    'psg': 'باريس سان جيرمان',
    'marseille': 'مارسيليا',
    'olympiquemarseille': 'أولمبيك مارسيليا',
    'monaco': 'موناكو',
    'lille': 'ليل',
    'lyon': 'ليون',
    'juventus': 'يوفنتوس',
    'inter': 'إنتر ميلان',
    'internazionale': 'إنتر ميلان',
    'milan': 'ميلان',
    'acmilan': 'ميلان',
    'napoli': 'نابولي',
    'atalanta': 'أتالانتا',
    'roma': 'روما',
    'asroma': 'روما',
    'lazio': 'لاتسيو',
    'fiorentina': 'فيورنتينا',
    'bologna': 'بولونيا',
    'benfica': 'بنفيكا',
    'sportingcp': 'سبورتينغ لشبونة',
    'sportingportugal': 'سبورتينغ لشبونة',
    'porto': 'بورتو',
    'fcporto': 'بورتو',
    'ajax': 'أياكس',
    'psv': 'آيندهوفن',
    'psveindhoven': 'آيندهوفن',
    'feyenoord': 'فينورد',
    'celtic': 'سلتيك',
    'rangers': 'رينجرز',
    'galatasaray': 'غلطة سراي',
    'fenerbahce': 'فنربخشة',
    'besiktas': 'بشكتاش',
    'shakhtar': 'شاختار دونيتسك',
    'shakhtardonetsk': 'شاختار دونيتسك',
    'clubbrugge': 'كلوب بروج',
    'brugge': 'كلوب بروج',
    'olympiacos': 'أولمبياكوس',
    'redbullsalzburg': 'ريد بول سالزبورغ',
    'salzburg': 'سالزبورغ',
    'slaviaprague': 'سلافيا براغ',
    'spartaprague': 'سبارتا براغ',
    'youngboys': 'يونغ بويز',
    'redstarbelgrade': 'النجم الأحمر',
    'crvenazvezda': 'النجم الأحمر',
    'dynamokyiv': 'دينامو كييف',
    'copenhagen': 'كوبنهاغن',
    'fcopenhagen': 'كوبنهاغن',
    'unionberlin': 'يونيون برلين',
    '1fcunionberlin': 'يونيون برلين',
    'realvalladolid': 'بلد الوليد',
    'alnassr': 'النصر',
    'alhilal': 'الهلال',
    'alittihad': 'الاتحاد',
    'alahli': 'الأهلي',
    'alain': 'العين',
    'nice': 'نيس',
    'rennes': 'رين',
    'lens': 'لانس',
    'strasbourg': 'ستراسبورغ',
    'nantes': 'نانت',
    'toulouse': 'تولوز',
    'brest': 'بريست',
    'auxerre': 'أوكسير',
    'angers': 'أنجيه',
    'lehavre': 'لو هافر',
    'lorient': 'لوريان',
    'montpellier': 'مونبلييه',
    'saintetienne': 'سانت إتيان',
    'como': 'كومو',
    'cagliari': 'كالياري',
    'genoa': 'جنوى',
    'torino': 'تورينو',
    'udinese': 'أودينيزي',
    'sassuolo': 'ساسولو',
    'parma': 'بارما',
    'lecce': 'ليتشي',
    'hellasverona': 'هيلاس فيرونا',
    'verona': 'فيرونا',
    'cremonese': 'كريمونيزي',
    'pisa': 'بيزا',
    'freiburg': 'فرايبورغ',
    'mainz': 'ماينز',
    'werderbremen': 'فيردر بريمن',
    'augsburg': 'أوغسبورغ',
    'heidenheim': 'هايدنهايم',
    'bochum': 'بوخوم',
    'cologne': 'كولن',
    'koln': 'كولن',
    'schalke': 'شالكه',
    'borussiamonchengladbach': 'بوروسيا مونشنغلادباخ',
    'monchengladbach': 'مونشنغلادباخ',
    'azalkmaar': 'ألكمار',
    'fctwente': 'تفينتي',
    'utrecht': 'أوتريخت',
    'goaheadeagles': 'غو أهيد إيغلز',
    'sportingbraga': 'سبورتينغ براغا',
    'alshabab': 'الشباب',
    'alqadsiah': 'القادسية',
    'alettifaq': 'الاتفاق',
    'alshababriyadh': 'الشباب',
    'altaawoun': 'التعاون',
    'alwahda': 'الوحدة',
    'damac': 'ضمك',
    'alraed': 'الرائد',
    'alriyadh': 'الرياض',
    'alorobah': 'العروبة',
    'neom': 'نيوم',
    'intermilan': 'إنتر ميلان',
    'parissaintgermainfc': 'باريس سان جيرمان',
    'manchesterunitedfc': 'مانشستر يونايتد',
    'manchestercityfc': 'مانشستر سيتي',
    'tottenhamhotspurfc': 'توتنهام',
    'wolverhamptonwanderersfc': 'ولفرهامبتون',
    'westhamunitedfc': 'وست هام يونايتد',
    'brightonandhovealbionfc': 'برايتون',
    'nottinghamforestfc': 'نوتنغهام فورست',
  };

  static String arabicName(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return 'فريق غير معروف';
    if (RegExp(r'[\u0600-\u06FF]').hasMatch(trimmed)) return trimmed;
    final key = _latinKey(trimmed);
    final known = _knownNames[key];
    return known ?? _transliterate(trimmed);
  }

  static String arabicFallback(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return 'غير محدد';
    if (RegExp(r'[\u0600-\u06FF]').hasMatch(trimmed)) return trimmed;
    return _transliterate(trimmed);
  }

  static List<String> searchTerms(String raw) => <String>[raw, arabicName(raw)];

  static String normalizeSearch(String raw) {
    return raw
        .toLowerCase()
        .replaceAll('أ', 'ا')
        .replaceAll('إ', 'ا')
        .replaceAll('آ', 'ا')
        .replaceAll('&', 'and')
        .replaceAll('ى', 'ي')
        .replaceAll('ة', 'ه')
        .replaceAll('ؤ', 'و')
        .replaceAll('ئ', 'ي')
        .replaceAll('ٱ', 'ا')
        .replaceAll(RegExp(r'[\u064B-\u065F\u0670\u0640]'), '')
        .replaceAll('á', 'a')
        .replaceAll('é', 'e')
        .replaceAll('í', 'i')
        .replaceAll('ó', 'o')
        .replaceAll('ú', 'u')
        .replaceAll('ñ', 'n')
        .replaceAll(RegExp(r'[^a-z0-9\u0600-\u06FF]'), '');
  }

  static String _transliterate(String raw) {
    final value = raw
        .toLowerCase()
        .replaceAll('á', 'a')
        .replaceAll('à', 'a')
        .replaceAll('ä', 'a')
        .replaceAll('â', 'a')
        .replaceAll('ã', 'a')
        .replaceAll('é', 'e')
        .replaceAll('è', 'e')
        .replaceAll('ë', 'e')
        .replaceAll('ê', 'e')
        .replaceAll('í', 'i')
        .replaceAll('ì', 'i')
        .replaceAll('ï', 'i')
        .replaceAll('î', 'i')
        .replaceAll('ó', 'o')
        .replaceAll('ò', 'o')
        .replaceAll('ö', 'o')
        .replaceAll('ô', 'o')
        .replaceAll('õ', 'o')
        .replaceAll('ú', 'u')
        .replaceAll('ù', 'u')
        .replaceAll('ü', 'u')
        .replaceAll('û', 'u')
        .replaceAll('ñ', 'n')
        .replaceAll('ç', 'c')
        .replaceAll('&', ' and ')
        .trim();
    const digraphs = <String, String>{
      'sh': 'ش',
      'ch': 'تش',
      'th': 'ث',
      'kh': 'خ',
      'gh': 'غ',
      'ph': 'ف',
      'zh': 'ژ',
      'oo': 'و',
      'ee': 'ي',
      'ea': 'ي',
      'ou': 'و',
      'ai': 'اي',
      'ow': 'او',
      'tion': 'شن',
    };
    const letters = <String, String>{
      'a': 'ا',
      'b': 'ب',
      'c': 'ك',
      'd': 'د',
      'e': 'ي',
      'f': 'ف',
      'g': 'ج',
      'h': 'ه',
      'i': 'ي',
      'j': 'ج',
      'k': 'ك',
      'l': 'ل',
      'm': 'م',
      'n': 'ن',
      'o': 'و',
      'p': 'ب',
      'q': 'ق',
      'r': 'ر',
      's': 'س',
      't': 'ت',
      'u': 'و',
      'v': 'ڤ',
      'w': 'و',
      'x': 'كس',
      'y': 'ي',
      'z': 'ز',
    };
    final output = StringBuffer();
    var index = 0;
    while (index < value.length) {
      String? replacement;
      var consumed = 0;
      for (final length in [4, 2]) {
        if (index + length <= value.length) {
          final part = value.substring(index, index + length);
          if (digraphs.containsKey(part)) {
            replacement = digraphs[part];
            consumed = length;
            break;
          }
        }
      }
      if (replacement != null) {
        output.write(replacement);
        index += consumed;
        continue;
      }
      final character = value[index];
      if (letters.containsKey(character)) {
        output.write(letters[character]);
      } else if (RegExp(r'[0-9]').hasMatch(character)) {
        output.write(character);
      } else if (character.trim().isEmpty || '-/.'.contains(character)) {
        output.write(' ');
      } else if (character.codeUnitAt(0) > 127) {
        output.write(character);
      }
      index++;
    }
    return output.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String normalizeTeamKey(String raw) => _latinKey(raw);

  static String _latinKey(String raw) {
    var value = raw
        .toLowerCase()
        .replaceAll('á', 'a')
        .replaceAll('à', 'a')
        .replaceAll('ä', 'a')
        .replaceAll('â', 'a')
        .replaceAll('é', 'e')
        .replaceAll('è', 'e')
        .replaceAll('ë', 'e')
        .replaceAll('ê', 'e')
        .replaceAll('í', 'i')
        .replaceAll('ì', 'i')
        .replaceAll('ï', 'i')
        .replaceAll('î', 'i')
        .replaceAll('ó', 'o')
        .replaceAll('ò', 'o')
        .replaceAll('ö', 'o')
        .replaceAll('ô', 'o')
        .replaceAll('ú', 'u')
        .replaceAll('ù', 'u')
        .replaceAll('ü', 'u')
        .replaceAll('û', 'u')
        .replaceAll('ñ', 'n')
        .replaceAll('&', ' and ')
        .replaceAll('ç', 'c');
    value = value.replaceAll(RegExp(r'\b(?:football club|fc|cf|afc)\b'), ' ');
    return value.replaceAll(RegExp(r'[^a-z0-9]'), '');
  }
}

/// Matches broadcaster labels to specific channels in the local library.
/// Matching is alias-based, never fuzzy, so a different numbered channel is not substituted.
class TvEventsChannelMatcher {
  TvEventsChannelMatcher._();

  static List<Channel> availableChannelsFor(
    Iterable<String> broadcasters,
    Iterable<Channel> library,
  ) {
    final byName = <String, Channel>{};
    for (final channel in library) {
      if (!hasUsableStreamUrl(channel) ||
          channel.transponderId == 'tp_aram_servers') {
        continue;
      }
      for (final key in _canonicalVariants(channel.name, stripRegion: false)) {
        if (key.isNotEmpty) byName.putIfAbsent(key, () => channel);
      }
    }

    final output = <Channel>[];
    final seenIds = <String>{};
    for (final broadcaster in broadcasters) {
      for (final key in _canonicalVariants(broadcaster, stripRegion: true)) {
        final channel = byName[key];
        if (channel != null && seenIds.add(channel.id)) {
          output.add(channel);
          break;
        }
      }
    }
    return output;
  }

  static bool hasUsableStreamUrl(Channel channel) {
    final raw = channel.streamUrl.trim();
    final uri = Uri.tryParse(raw);
    if (uri == null ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      return false;
    }
    final host = uri.host.toLowerCase();
    final path = uri.path.toLowerCase();
    if (host == 'localhost' ||
        host == '127.0.0.1' ||
        host == '0.0.0.0' ||
        host.endsWith('.example') ||
        host == 'example.invalid' ||
        path.endsWith('.html') ||
        path.endsWith('.htm') ||
        path.contains('/pages/')) {
      return false;
    }
    return true;
  }

  /// Checks the candidate URL before it is displayed as a broadcaster button.
  static Future<bool> isStreamHealthy(Channel channel) async {
    if (!hasUsableStreamUrl(channel)) return false;
    final uri = Uri.tryParse(channel.streamUrl.trim());
    if (uri == null) return false;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 3)
      ..maxConnectionsPerHost = 2
      ..userAgent = 'AramTV-MatchGuide/1.0';
    try {
      final request =
          await client.getUrl(uri).timeout(const Duration(seconds: 4));
      request.followRedirects = true;
      request.maxRedirects = 4;
      request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-4095');
      final channelAgent = channel.userAgent?.trim();
      if (channelAgent != null && channelAgent.isNotEmpty) {
        request.headers.set(HttpHeaders.userAgentHeader, channelAgent);
      }
      final response = await request.close().timeout(
            const Duration(seconds: 4),
          );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await response.drain<void>().timeout(
              const Duration(milliseconds: 500),
              onTimeout: () {},
            );
        return false;
      }
      final mime = response.headers.contentType?.mimeType.toLowerCase() ?? '';
      if (mime == 'text/html' || mime.endsWith('/html')) {
        await response.drain<void>().timeout(
              const Duration(milliseconds: 250),
              onTimeout: () {},
            );
        return false;
      }
      final firstChunk = await response.first.timeout(
        const Duration(seconds: 3),
      );
      if (firstChunk.isEmpty) return false;
      final initialText = utf8
          .decode(firstChunk, allowMalformed: true)
          .trimLeft()
          .toLowerCase();
      if (initialText.startsWith('<html') ||
          initialText.startsWith('<!doctype html')) {
        return false;
      }
      final path = uri.path.toLowerCase();
      if (path.endsWith('.m3u8') || path.endsWith('.m3u')) {
        final text = utf8.decode(firstChunk, allowMalformed: true).trimLeft();
        if (!text.startsWith('#EXTM3U') &&
            !mime.contains('mpegurl') &&
            !mime.contains('vnd.apple')) {
          return false;
        }
      }
      return true;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  static Set<String> _canonicalVariants(
    String raw, {
    required bool stripRegion,
  }) {
    var value = raw.trim().toLowerCase().replaceAll('&', ' and ');

    // Regional tags occur in both TVEvents labels and playlist channel names.
    // Remove only known market/location tags, never the channel number.
    const regionPattern =
        r'(?:gbr|gb|uk|usa|us|mena|irq|iraq|ksa|sau|uae|are|egy|egypt|hkg|chn|ind|pak|aus|can|fra|deu|ger|ita|esp|prt|bra|nld|ned|global|intl|international|emea|united kingdom|united states|saudi arabia|hong kong|australia|france|germany|italy|spain|portugal|arabia|arab world)';
    value = value.replaceFirst(
      RegExp(
        r'\s*[\(\[]\s*' + regionPattern + r'\s*[\)\]]\s*$',
        caseSensitive: false,
      ),
      '',
    );
    value = value.replaceFirst(
      RegExp(
        r'\s+(?:uk|usa|us|gbr|gb|mena|irq|iraq|ksa|uae|egypt|global|intl|international)$',
        caseSensitive: false,
      ),
      '',
    );
    if (stripRegion) {
      // TVEvents also uses ISO-like suffixes not covered by the named list.
      value = value.replaceFirst(RegExp(r'\s+\([a-z]{2,4}\)$'), '');
    }

    value = value
        .replaceAll('á', 'a')
        .replaceAll('à', 'a')
        .replaceAll('ä', 'a')
        .replaceAll('â', 'a')
        .replaceAll('é', 'e')
        .replaceAll('è', 'e')
        .replaceAll('ë', 'e')
        .replaceAll('ê', 'e')
        .replaceAll('í', 'i')
        .replaceAll('ì', 'i')
        .replaceAll('ï', 'i')
        .replaceAll('î', 'i')
        .replaceAll('ó', 'o')
        .replaceAll('ò', 'o')
        .replaceAll('ö', 'o')
        .replaceAll('ô', 'o')
        .replaceAll('ú', 'u')
        .replaceAll('ù', 'u')
        .replaceAll('ü', 'u')
        .replaceAll('û', 'u')
        .replaceAll('ñ', 'n')
        .replaceAll(
          RegExp(
            r'\(\s*(?:1920x1080|1280x720|3840x2160|1080p|720p|576p|480p)\s*\)',
          ),
          ' ',
        )
        .replaceAll(
          RegExp(
            r'\b(?:2160p|1080p|720p|576p|480p|4k|8k|uhd|fhd|hd|sd|hevc|h265|h264|x265|mpeg4|mpeg2|50fps|60fps)\b',
          ),
          ' ',
        )
        .replaceAll(RegExp(r'\b(?:channel|football club|fc|cf|afc)\b'), ' ')
        .replaceAll(RegExp(r'[\u064B-\u065F\u0670\u0640]'), '')
        .replaceAll(RegExp(r'[^a-z0-9\u0600-\u06FF]'), '');

    final variants = <String>{if (value.isNotEmpty) value};
    if (value.contains('sports'))
      variants.add(value.replaceAll('sports', 'sport'));
    if (value.contains('sport'))
      variants.add(value.replaceAll('sport', 'sports'));
    if (value.startsWith('club') && value.length > 4)
      variants.add(value.substring(4));
    if (value.startsWith('aliraqia')) {
      variants.add(value.replaceAll('aliraqiasports', 'aliraqiasport'));
      variants.add(value.replaceAll('aliraqiasport', 'iraqiasport'));
    }
    // Common exact abbreviation used by broadcaster labels for this same channel.
    if (value.contains('premierleague')) {
      variants.add(value.replaceAll('premierleague', 'pl'));
    }
    if (value.endsWith('pl') && value.length > 2) {
      variants.add(value.replaceFirst(RegExp(r'pl$'), 'premierleague'));
    }
    if (value == 'bein' || value == 'beinsport' || value == 'beinsports') {
      variants.add('beinsports');
      variants.add('beinsport');
    }
    return variants;
  }
}
