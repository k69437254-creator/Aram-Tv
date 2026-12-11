import 'dart:convert';
import 'dart:io';

import 'package:hive/hive.dart';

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
  });

  final String id;
  final String homeTeam;
  final String awayTeam;
  final String league;
  final DateTime kickoffUtc;
  final String status;
  final List<String> tvChannels;

  factory TvEventsMatch.fromJson(Map<String, dynamic> json) {
    final home = (json['home_team'] ?? '').toString().trim();
    final away = (json['away_team'] ?? '').toString().trim();
    final kickoff = DateTime.tryParse((json['kickoff_utc'] ?? '').toString());

    if (home.isEmpty || away.isEmpty || kickoff == null) {
      throw const FormatException('Invalid TVEvents match record.');
    }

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
      status: (json['status'] ?? 'prematch').toString().toLowerCase(),
      tvChannels: List.unmodifiable(channels),
    );
  }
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

  TvEventsFeed withCacheWarning(String message) => TvEventsFeed(
    matches: matches,
    generatedAtUtc: generatedAtUtc,
    savedAt: savedAt,
    isFromCache: true,
    warning: message,
  );
}

class TvEventsMatchService {
  static const String _cachePayloadKey = 'tvevents_epl_payload_v2';
  static const String _cacheSavedAtKey = 'tvevents_epl_saved_at_ms_v2';
  static const String _lastRequestAtKey = 'tvevents_epl_last_request_ms_v2';
  static const Duration _cacheLifetime = Duration(seconds: 60);
  static const int _maximumPayloadBytes = 5 * 1024 * 1024;

  Future<TvEventsFeed> load({bool refresh = false}) async {
    final settings = Hive.box<dynamic>('app_settings');
    final cached = _readCache(settings);
    final now = DateTime.now();

    if (!refresh &&
        cached != null &&
        now.difference(cached.savedAt) < _cacheLifetime) {
      return TvEventsFeed(
        matches: cached.matches,
        generatedAtUtc: cached.generatedAtUtc,
        savedAt: cached.savedAt,
        isFromCache: true,
      );
    }

    final nowMs = now.millisecondsSinceEpoch;
    final lastRequestAt = settings.get(_lastRequestAtKey);
    if (lastRequestAt is int &&
        nowMs - lastRequestAt < _cacheLifetime.inMilliseconds) {
      if (cached != null) {
        return cached.withCacheWarning(
          'يُحدّث المصدر بياناته كل دقيقة؛ نعرض آخر نسخة محفوظة.',
        );
      }
      throw const HttpException('حاول تحديث جدول المباريات بعد مرور دقيقة.');
    }

    await settings.put(_lastRequestAtKey, nowMs);

    try {
      final payload = await _downloadPayload();
      final decoded = jsonDecode(payload);
      if (decoded is! Map<String, dynamic> || decoded['matches'] is! List) {
        throw const FormatException('استجابة جدول المباريات غير صالحة.');
      }

      final meta = decoded['meta'];
      final generatedText = meta is Map
          ? meta['generated_utc']?.toString()
          : null;
      final generatedAt = generatedText == null
          ? null
          : DateTime.tryParse(generatedText)?.toUtc();

      final matches = <TvEventsMatch>[];
      for (final value in decoded['matches'] as List) {
        if (value is! Map) continue;
        try {
          matches.add(TvEventsMatch.fromJson(Map<String, dynamic>.from(value)));
        } on FormatException {
          // Ignore a malformed record without losing the rest of the feed.
        }
      }

      _sortMatches(matches);
      final savedAt = DateTime.now();
      await settings.put(_cachePayloadKey, payload);
      await settings.put(_cacheSavedAtKey, savedAt.millisecondsSinceEpoch);

      return TvEventsFeed(
        matches: List.unmodifiable(matches),
        generatedAtUtc: generatedAt,
        savedAt: savedAt,
        isFromCache: false,
      );
    } catch (_) {
      if (cached != null) {
        return cached.withCacheWarning(
          'تعذّر تحديث الجدول؛ نعرض آخر بيانات محفوظة.',
        );
      }
      rethrow;
    }
  }

  TvEventsFeed? _readCache(Box<dynamic> settings) {
    final payload = settings.get(_cachePayloadKey);
    final savedAtMs = settings.get(_cacheSavedAtKey);
    if (payload is! String || savedAtMs is! int) return null;

    try {
      final decoded = jsonDecode(payload);
      if (decoded is! Map<String, dynamic> || decoded['matches'] is! List) {
        return null;
      }

      final meta = decoded['meta'];
      final generatedText = meta is Map
          ? meta['generated_utc']?.toString()
          : null;
      final generatedAt = generatedText == null
          ? null
          : DateTime.tryParse(generatedText)?.toUtc();

      final matches = <TvEventsMatch>[];
      for (final value in decoded['matches'] as List) {
        if (value is! Map) continue;
        try {
          matches.add(TvEventsMatch.fromJson(Map<String, dynamic>.from(value)));
        } on FormatException {
          continue;
        }
      }
      _sortMatches(matches);

      return TvEventsFeed(
        matches: List.unmodifiable(matches),
        generatedAtUtc: generatedAt,
        savedAt: DateTime.fromMillisecondsSinceEpoch(savedAtMs),
        isFromCache: true,
      );
    } catch (_) {
      return null;
    }
  }

  Future<String> _downloadPayload() async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..maxConnectionsPerHost = 1;

    try {
      final uri = Uri.https('tvevents.org', '/api/v1/matches', const {
        'sport': 'soccer',
        'league': 'Premier League',
        'limit': '250',
      });
      final request = await client
          .getUrl(uri)
          .timeout(const Duration(seconds: 15));
      request.headers
        ..set(HttpHeaders.acceptHeader, 'application/json')
        ..set(
          HttpHeaders.userAgentHeader,
          'AramTV-MatchGuide/1.0 (TVEvents.org attribution)',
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

  static void _sortMatches(List<TvEventsMatch> matches) {
    matches.sort((a, b) {
      final rank = _statusRank(a.status).compareTo(_statusRank(b.status));
      if (rank != 0) return rank;
      if (a.status == 'finished') {
        return b.kickoffUtc.compareTo(a.kickoffUtc);
      }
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

/// Strict filter: only the 2026/27 English Premier League first team is accepted.
class TvEventsCompetitionFilter {
  TvEventsCompetitionFilter._();

  static const Set<String> _allowedLeagueKeys = {
    'premierleague',
    'englishpremierleague',
    'englandpremierleague',
    'premierleagueengland',
    'premierleagueeng',
    'englishpremierleagueengland',
    'epl',
  };

  static bool isRelevant(TvEventsMatch match) {
    final leagueKey = _normalizeLeague(match.league);
    if (!_allowedLeagueKeys.contains(leagueKey)) return false;

    // Defend against mislabelled fixtures (for example, Iraqi league matches
    // accidentally returned with a Premier League label).
    return TvEventsTeamNames.isPremierLeagueClub(match.homeTeam) &&
        TvEventsTeamNames.isPremierLeagueClub(match.awayTeam);
  }

  static String arabicLabel(String rawLeague) => 'الدوري الإنجليزي الممتاز';

  static String _normalizeLeague(String raw) {
    return raw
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
        .replaceAll(RegExp(r'[^a-z0-9]'), '');
  }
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
  };

  /// Normalized aliases of the 20 official first-team clubs for 2026/27.
  /// This is deliberately an allow-list: lower divisions, U21/U18 and Iraqi
  /// teams cannot slip into the guide even if the source league label is wrong.
  static const Set<String> _premierLeagueClubKeys = {
    'bournemouth',
    'afcbournemouth',
    'arsenal',
    'astonvilla',
    'brentford',
    'brighton',
    'brightonandhovealbion',
    'brightonhovealbion',
    'chelsea',
    'coventry',
    'coventrycity',
    'crystalpalace',
    'everton',
    'fulham',
    'hull',
    'hullcity',
    'ipswich',
    'ipswichtown',
    'leeds',
    'leedsunited',
    'liverpool',
    'mancity',
    'manchestercity',
    'manutd',
    'manunited',
    'manchesterunited',
    'newcastle',
    'newcastleunited',
    'forest',
    'nottmforest',
    'nottinghamforest',
    'sunderland',
    'spurs',
    'tottenham',
    'tottenhamhotspur',
  };

  static bool isPremierLeagueClub(String raw) =>
      _premierLeagueClubKeys.contains(_latinKey(raw));

  static String arabicName(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return 'فريق غير معروف';
    if (RegExp(r'[\u0600-\u06FF]').hasMatch(trimmed)) return trimmed;
    final key = _latinKey(trimmed);
    final known = _knownNames[key];
    return known ?? trimmed;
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
        .replaceAll(RegExp(r'[\u064B-\u065F\u0670\u0640]'), '')
        .replaceAll('á', 'a')
        .replaceAll('é', 'e')
        .replaceAll('í', 'i')
        .replaceAll('ó', 'o')
        .replaceAll('ú', 'u')
        .replaceAll('ñ', 'n')
        .replaceAll(RegExp(r'[^a-z0-9\u0600-\u06FF]'), '');
  }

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

  static String _transliterate(String raw) {
    final value = raw.toLowerCase();
    final out = StringBuffer();
    var index = 0;
    const digits = {
      '0': '٠',
      '1': '١',
      '2': '٢',
      '3': '٣',
      '4': '٤',
      '5': '٥',
      '6': '٦',
      '7': '٧',
      '8': '٨',
      '9': '٩',
    };
    while (index < value.length) {
      final char = value[index];
      if (RegExp(r'\s').hasMatch(char) ||
          char == '-' ||
          char == '\'' ||
          char == '.') {
        out.write(' ');
        index++;
        continue;
      }
      if (digits.containsKey(char)) {
        out.write(digits[char]);
        index++;
        continue;
      }
      if (index + 1 < value.length) {
        final pair = value.substring(index, index + 2);
        final replacement = _pairs[pair];
        if (replacement != null) {
          out.write(replacement);
          index += 2;
          continue;
        }
      }
      out.write(_letters[char] ?? '');
      index++;
    }
    return out.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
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
      final request = await client
          .getUrl(uri)
          .timeout(const Duration(seconds: 4));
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
