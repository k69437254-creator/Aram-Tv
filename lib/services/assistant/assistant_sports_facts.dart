import 'dart:convert';
import 'dart:io';

import '../sports/league_standings_service.dart';
import '../sports/tvevents_match_service.dart';
import 'assistant_intent.dart';

/// حقيقة نتيجة مباراة بمصدرها وحالتها ووقت جلبها؛ لا رقم بلا مصدر.
class SportsResultFact {
  const SportsResultFact({
    required this.homeTeam,
    required this.awayTeam,
    required this.league,
    required this.kickoffUtc,
    required this.state,
    required this.sourceLabel,
    required this.fetchedAt,
    this.homeScore,
    this.awayScore,
    this.clockLabel,
    this.crossChecked = false,
    this.conflictNote,
    this.tvChannels = const <String>[],
    this.espnEventId,
    this.espnLeagueCode,
    this.scorers = const <String>[],
  });

  final String homeTeam;
  final String awayTeam;
  final String league;
  final DateTime kickoffUtc;

  /// live / finished / scheduled
  final String state;
  final int? homeScore;
  final int? awayScore;

  /// دقيقة اللعب أو وصف الحالة كما جاء من المصدر.
  final String? clockLabel;
  final String sourceLabel;
  final DateTime fetchedAt;

  /// تطابقت النتيجة بين جدول التطبيق وESPN.
  final bool crossChecked;

  /// تعارض صريح بين المصدرين يُعرض كما هو بدل اختيار رقم صامتاً.
  final String? conflictNote;
  final List<String> tvChannels;
  final String? espnEventId;
  final String? espnLeagueCode;

  /// مسجلو الأهداف كما جاءوا من المصدر («Mbappé 23'»)، فارغة إن لم
  /// يوفرهم المصدر — لا تُختلق أسماء أبداً.
  final List<String> scorers;

  bool get hasScore => homeScore != null && awayScore != null;
  String get scoreLine => hasScore
      ? '$homeTeam $homeScore - $awayScore $awayTeam'
      : '$homeTeam × $awayTeam';
}

/// سطر إحصائية مباراة من ESPN summary (استحواذ/تسديدات/...).
class MatchStatLine {
  const MatchStatLine(this.label, this.homeValue, this.awayValue);
  final String label;
  final String homeValue;
  final String awayValue;
}

/// نتائج وإحصائيات رياضية بتحقق، من داخل التطبيق:
/// 1) جدول مباريات التطبيق القائم (TVEvents: حالة + نتيجة) أولاً.
/// 2) ESPN العام بلا مفتاح (نفس مضيف خدمة جدول الترتيب القائمة
///    site.api.espn.com) للتحقق المتقاطع أو عند غياب نتيجة الجدول.
/// 3) جدول الترتيب القائم (LeagueStandingsService) لإحصائيات الفريق.
/// أي فشل/غياب يعود null أو حقيقة ناقصة موسومة، ولا تُختلق أرقام.
class AssistantSportsFacts {
  AssistantSportsFacts({
    TvEventsMatchService? matches,
    LeagueStandingsService? standings,
    Future<String> Function(Uri uri)? fetchJson,
    DateTime Function()? now,
  })  : _matches = matches ?? TvEventsMatchService(),
        _standings = standings ?? LeagueStandingsService(),
        _fetchJson = fetchJson ?? _defaultFetchJson,
        _now = now ?? DateTime.now;

  final TvEventsMatchService _matches;
  final LeagueStandingsService _standings;
  final Future<String> Function(Uri uri) _fetchJson;
  final DateTime Function() _now;

  /// أكواد ESPN لدوريات الفريق الأساسية + بطولات قارية للتحقق.
  static const Map<String, String> _espnCodes = <String, String>{
    ...LeagueStandingsService.espnCodes,
    'championsleague': 'uefa.champions',
    'europaleague': 'uefa.europa',
  };

  static Future<String> _defaultFetchJson(Uri uri) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final request =
          await client.getUrl(uri).timeout(const Duration(seconds: 10));
      request.headers
        ..set(HttpHeaders.acceptHeader, 'application/json')
        ..set(HttpHeaders.userAgentHeader, 'AramTV-Assistant/1.0');
      final response =
          await request.close().timeout(const Duration(seconds: 10));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await response.drain<void>();
        throw HttpException('ESPN HTTP ${response.statusCode}', uri: uri);
      }
      final bytes = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 10))) {
        if (bytes.length + chunk.length > 4 * 1024 * 1024) {
          throw const FormatException('ESPN response too large.');
        }
        bytes.addAll(chunk);
      }
      return utf8.decode(bytes, allowMalformed: true);
    } finally {
      client.close(force: true);
    }
  }

  bool _teamInMatch(AssistantTeam team, String home, String away) =>
      team.matchesEnglishName(home) || team.matchesEnglishName(away);

  /// نتيجة آخر/جارية مباراة للفريق: جدول التطبيق (اليوم وأمس) ثم ESPN
  /// دوري الفريق (اليوم وأمس) تحققاً متقاطعاً أو بديلاً موثقاً.
  Future<SportsResultFact?> resultFor(AssistantTeam team) async {
    final now = _now();
    SportsResultFact? fromApp;
    for (final offset in const <int>[0, -1, -2, -3, -5, -7]) {
      try {
        final feed = await _matches.load(day: now.add(Duration(days: offset)));
        final candidates = feed.matches
            .where((m) => _teamInMatch(team, m.homeTeam, m.awayTeam))
            .toList()
          ..sort((a, b) => b.kickoffUtc.compareTo(a.kickoffUtc));
        for (final match in candidates) {
          final fact = _factFromAppMatch(match, feed.savedAt);
          // نفضّل مباراة لها نتيجة/جارية؛ المجدولة وحدها آخر خيار.
          if (fact.state != 'scheduled') {
            fromApp = fact;
            break;
          }
          fromApp ??= fact;
        }
        if (fromApp != null && fromApp.state != 'scheduled') break;
      } catch (_) {
        // جدول التطبيق تعذر: نكمل إلى ESPN وحده بصدق المصدر.
      }
    }

    final fromEspn = await _espnResult(team, now);
    if (fromApp == null) return fromEspn;
    if (fromEspn == null || !fromApp.hasScore || !fromEspn.hasScore) {
      // نتيجة الجدول وحدها، أو مجدولة في الجدول وESPN عنده نتيجة.
      if (!fromApp.hasScore && fromEspn != null && fromEspn.hasScore) {
        return fromEspn;
      }
      return fromApp;
    }
    final sameMatch = _samePair(fromApp, fromEspn);
    if (!sameMatch) return fromApp;
    if (fromApp.homeScore == fromEspn.homeScore &&
        fromApp.awayScore == fromEspn.awayScore) {
      return SportsResultFact(
        homeTeam: fromApp.homeTeam,
        awayTeam: fromApp.awayTeam,
        league: fromApp.league,
        kickoffUtc: fromApp.kickoffUtc,
        state: fromEspn.state,
        homeScore: fromApp.homeScore,
        awayScore: fromApp.awayScore,
        clockLabel: fromEspn.clockLabel ?? fromApp.clockLabel,
        sourceLabel: 'جدول مباريات التطبيق ومصادر النتائج الرياضية (متطابقان)',
        fetchedAt: fromEspn.fetchedAt,
        crossChecked: true,
        tvChannels: fromApp.tvChannels,
        espnEventId: fromEspn.espnEventId,
        espnLeagueCode: fromEspn.espnLeagueCode,
        scorers: fromEspn.scorers,
      );
    }
    return SportsResultFact(
      homeTeam: fromApp.homeTeam,
      awayTeam: fromApp.awayTeam,
      league: fromApp.league,
      kickoffUtc: fromApp.kickoffUtc,
      state: fromEspn.state,
      homeScore: fromEspn.homeScore,
      awayScore: fromEspn.awayScore,
      clockLabel: fromEspn.clockLabel,
      sourceLabel: 'مصادر النتائج الرياضية',
      fetchedAt: fromEspn.fetchedAt,
      conflictNote: 'تنبيه: جدول التطبيق يعرض '
          '${fromApp.homeScore}-${fromApp.awayScore} بينما مصادر النتائج تعرض '
          '${fromEspn.homeScore}-${fromEspn.awayScore}؛ '
          'اعتمدتُ الأحدث ولم أخفِ التعارض.',
      tvChannels: fromApp.tvChannels,
      espnEventId: fromEspn.espnEventId,
      espnLeagueCode: fromEspn.espnLeagueCode,
      scorers: fromEspn.scorers,
    );
  }

  bool _samePair(SportsResultFact a, SportsResultFact b) {
    String norm(String s) => s.toLowerCase().trim();
    return (norm(a.homeTeam).contains(norm(b.homeTeam).split(' ').first) ||
            norm(b.homeTeam).contains(norm(a.homeTeam).split(' ').first)) &&
        a.kickoffUtc.difference(b.kickoffUtc).abs() < const Duration(hours: 6);
  }

  SportsResultFact _factFromAppMatch(TvEventsMatch match, DateTime savedAt) {
    final score = _parseScoreText(match.scoreText);
    final state = match.status == 'live'
        ? 'live'
        : match.status == 'finished'
            ? 'finished'
            : 'scheduled';
    return SportsResultFact(
      homeTeam: match.homeTeam,
      awayTeam: match.awayTeam,
      league: match.league,
      kickoffUtc: match.kickoffUtc,
      state: state,
      homeScore: score?.$1,
      awayScore: score?.$2,
      sourceLabel: 'جدول مباريات التطبيق',
      fetchedAt: savedAt,
      tvChannels: match.tvChannels,
    );
  }

  static (int, int)? _parseScoreText(String? text) {
    if (text == null) return null;
    final match = RegExp(r'(\d+)\s*[-:]\s*(\d+)').firstMatch(text);
    if (match == null) return null;
    return (int.parse(match.group(1)!), int.parse(match.group(2)!));
  }

  /// بطولات إضافية يلعبها فريق الدوري عادة (كؤوس محلية وقارية)،
  /// حتى لا تقف النتيجة/الموعد عند دوريه الأساسي وحده.
  static const Map<String, List<String>> _extraCodes = <String, List<String>>{
    'laliga': <String>['esp.copa_del_rey', 'esp.super_cup'],
    'premierleague': <String>['eng.fa', 'eng.league_cup'],
    'bundesliga': <String>['ger.dfb_pokal'],
    'seriea': <String>['ita.coppa_italia'],
    'ligue1': <String>['fra.coupe_de_france'],
    'primeiraliga': <String>['por.taca.portugal'],
    'eredivisie': <String>['ned.knvb_beker'],
    'roshnleague': <String>['afc.champions'],
    'iraqleague': <String>['afc.champions'],
  };

  List<String> _codesFor(AssistantTeam team) {
    final leagueKey = team.leagueKey;
    final main = leagueKey == null ? null : _espnCodes[leagueKey];
    return <String>{
      if (main != null) main,
      // فريق خارج دوريات الجدول (منتخب/نادياً آخر): بحث في كل
      // الدوريات والبطولات المعروفة بدل حصره بدوري غير دوريه.
      if (leagueKey == null) ..._espnCodes.values,
      'uefa.champions',
      'uefa.europa',
      'uefa.europa.conf',
      if (leagueKey != null) ...?_extraCodes[leagueKey],
      if (leagueKey == null) ...const <String>[
        'fifa.world',
        'uefa.euro',
        'fifa.worldq.uefa',
        'fifa.worldq.afc',
        'fifa.worldq.caf',
        'fifa.worldq.concacaf',
        'fifa.worldq.conmebol',
        'afc.asian.cup',
        'concacaf.gold',
        'caf.nations',
        'conmebol.america',
      ],
    }.toList(growable: false);
  }

  String _dateParam(DateTime day) => '${day.year.toString().padLeft(4, '0')}'
      '${day.month.toString().padLeft(2, '0')}'
      '${day.day.toString().padLeft(2, '0')}';

  /// نتيجة الفريق بنطاق زمني واسع (آخر ١٤ يوماً) وكل بطولاته،
  /// بنداء نطاق واحد لكل بطولة بدل يوم بيوم. الأحدث الجارية/المنتهية
  /// تفوز؛ المجدولة وحدها آخر خيار.
  Future<SportsResultFact?> _espnResult(
      AssistantTeam team, DateTime now) async {
    final to = now.toUtc().add(const Duration(days: 1));
    final from = now.toUtc().subtract(const Duration(days: 14));
    final dates = '${_dateParam(from)}-${_dateParam(to)}';
    SportsResultFact? best;
    for (final code in _codesFor(team)) {
      try {
        final body = await _fetchJson(Uri.https(
          'site.api.espn.com',
          '/apis/site/v2/sports/soccer/$code/scoreboard',
          <String, String>{'dates': dates, 'limit': '200'},
        ));
        final fact = parseEspnScoreboard(body, team,
            fetchedAt: _now(), leagueCode: code);
        if (fact == null) continue;
        if (fact.state == 'live') return fact;
        if (best == null ||
            (best.state == 'scheduled' && fact.state != 'scheduled') ||
            (fact.state != 'scheduled' &&
                fact.kickoffUtc.isAfter(best.kickoffUtc))) {
          best = fact;
        }
        // نتيجة اليوم/أمس من دوريه الأساسي تكفي ولا نستهلك نداءات أكثر.
        if (best.state != 'scheduled' &&
            now.difference(best.kickoffUtc) < const Duration(days: 2)) {
          break;
        }
      } catch (_) {
        // بطولة تعذرت: أكمل للبقية ولا أسقط البحث كله.
        continue;
      }
    }
    return best;
  }

  /// مباراة الفريق القادمة بنطاق ٣٥ يوماً وكل بطولاته، عند غيابها
  /// من جدول التطبيق القريب. مجدولة/جارية فقط، والأقرب زمنياً تفوز.
  Future<SportsResultFact?> nextMatchFact(AssistantTeam team) async {
    final now = _now().toUtc();
    final dates = '${_dateParam(now.subtract(const Duration(hours: 6)))}-'
        '${_dateParam(now.add(const Duration(days: 35)))}';
    SportsResultFact? best;
    for (final code in _codesFor(team)) {
      try {
        final body = await _fetchJson(Uri.https(
          'site.api.espn.com',
          '/apis/site/v2/sports/soccer/$code/scoreboard',
          <String, String>{'dates': dates, 'limit': '200'},
        ));
        final fact = parseEspnScoreboard(body, team,
            fetchedAt: _now(), leagueCode: code, preferScheduled: true);
        if (fact == null) continue;
        if (fact.state == 'live') return fact;
        if (fact.state != 'scheduled') continue;
        if (best == null || fact.kickoffUtc.isBefore(best.kickoffUtc)) {
          best = fact;
        }
        if (best.kickoffUtc.difference(now) < const Duration(days: 8)) {
          break;
        }
      } catch (_) {
        continue;
      }
    }
    return best;
  }

  /// تحليل ESPN scoreboard: events[].competitions[0].competitors[].
  static SportsResultFact? parseEspnScoreboard(
    String body,
    AssistantTeam team, {
    required DateTime fetchedAt,
    required String leagueCode,
    bool preferScheduled = false,
  }) {
    final decoded = jsonDecode(body);
    if (decoded is! Map) return null;
    final events = decoded['events'];
    if (events is! List) return null;
    SportsResultFact? live;
    SportsResultFact? finished;
    SportsResultFact? scheduled;
    for (final event in events) {
      if (event is! Map) continue;
      final competitions = event['competitions'];
      if (competitions is! List || competitions.isEmpty) continue;
      final competition = competitions.first;
      if (competition is! Map) continue;
      final competitors = competition['competitors'];
      if (competitors is! List || competitors.length < 2) continue;
      Map? home;
      Map? away;
      for (final competitor in competitors) {
        if (competitor is! Map) continue;
        if (competitor['homeAway'] == 'home') home = competitor;
        if (competitor['homeAway'] == 'away') away = competitor;
      }
      home ??= competitors.first as Map;
      away ??= competitors.last as Map;
      String nameOf(Map c) =>
          ((c['team'] as Map?)?['displayName'] ?? '').toString().trim();
      final homeName = nameOf(home);
      final awayName = nameOf(away);
      if (homeName.isEmpty || awayName.isEmpty) continue;
      if (!team.matchesEnglishName(homeName) &&
          !team.matchesEnglishName(awayName)) {
        continue;
      }
      final status = (competition['status'] as Map?) ??
          (event['status'] as Map?) ??
          const <String, dynamic>{};
      final type = (status['type'] as Map?) ?? const <String, dynamic>{};
      final stateRaw = (type['state'] ?? '').toString();
      final state = stateRaw == 'in'
          ? 'live'
          : stateRaw == 'post'
              ? 'finished'
              : 'scheduled';
      int? scoreOf(Map c) {
        final value = int.tryParse((c['score'] ?? '').toString());
        return (value != null && value >= 0 && value <= 99) ? value : null;
      }

      final kickoff =
          DateTime.tryParse((event['date'] ?? '').toString())?.toUtc() ??
              fetchedAt.toUtc();
      final leagues = decoded['leagues'];
      final leagueName =
          (leagues is List && leagues.isNotEmpty && leagues.first is Map)
              ? ((leagues.first as Map)['name'] ?? '').toString()
              : '';
      final fact = SportsResultFact(
        homeTeam: homeName,
        awayTeam: awayName,
        league: leagueName,
        kickoffUtc: kickoff,
        state: state,
        homeScore: state == 'scheduled' ? null : scoreOf(home),
        awayScore: state == 'scheduled' ? null : scoreOf(away),
        clockLabel: (status['displayClock'] ?? type['detail'] ?? '')
            .toString()
            .trim()
            .replaceAll(RegExp(r'\s+'), ' '),
        sourceLabel: 'مصادر النتائج الرياضية',
        fetchedAt: fetchedAt,
        espnEventId: (event['id'] ?? '').toString(),
        espnLeagueCode: leagueCode,
        scorers: parseEspnScorers(competition),
      );
      switch (state) {
        case 'live':
          if (live == null || kickoff.isAfter(live.kickoffUtc)) live = fact;
        case 'finished':
          if (finished == null || kickoff.isAfter(finished.kickoffUtc)) {
            finished = fact;
          }
        default:
          if (scheduled == null || kickoff.isBefore(scheduled.kickoffUtc)) {
            scheduled = fact;
          }
      }
    }
    if (preferScheduled) return live ?? scheduled ?? finished;
    return live ?? finished ?? scheduled;
  }

  /// مسجلون من competitions[].details[] في ESPN scoreboard نفسه:
  /// عناصر scoringPlay تحمل athletesInvolved وclock. ما لا يذكره
  /// المصدر لا يظهر هنا.
  static List<String> parseEspnScorers(Map competition) {
    final details = competition['details'];
    if (details is! List) return const <String>[];
    final scorers = <String>[];
    for (final detail in details) {
      if (detail is! Map) continue;
      if (detail['scoringPlay'] != true) continue;
      final athletes = detail['athletesInvolved'];
      if (athletes is! List || athletes.isEmpty) continue;
      final first = athletes.first;
      if (first is! Map) continue;
      final name =
          (first['displayName'] ?? first['shortName'] ?? '').toString().trim();
      if (name.isEmpty) continue;
      final clock =
          ((detail['clock'] as Map?)?['displayValue'] ?? '').toString().trim();
      final ownGoal = detail['ownGoal'] == true ? ' (هدف عكسي)' : '';
      final penalty = detail['penaltyKick'] == true ? ' (ركلة جزاء)' : '';
      scorers.add(clock.isEmpty
          ? '$name$ownGoal$penalty'
          : '$name $clock$ownGoal$penalty');
    }
    return scorers;
  }

  /// إحصائيات مباراة (استحواذ/تسديدات/ركنيات) من ESPN summary لحدث معروف.
  Future<List<MatchStatLine>> matchStatistics(SportsResultFact fact) async {
    final eventId = fact.espnEventId;
    final code = fact.espnLeagueCode;
    if (eventId == null || eventId.isEmpty || code == null) {
      return const <MatchStatLine>[];
    }
    try {
      final body = await _fetchJson(Uri.https(
        'site.api.espn.com',
        '/apis/site/v2/sports/soccer/$code/summary',
        <String, String>{'event': eventId},
      ));
      return parseEspnSummaryStats(body);
    } catch (_) {
      return const <MatchStatLine>[];
    }
  }

  /// boxscore.teams[].statistics[] {name,label,displayValue} بترتيب
  /// صاحب الأرض ثم الضيف كما يعرضهما ESPN.
  static List<MatchStatLine> parseEspnSummaryStats(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map) return const <MatchStatLine>[];
    final boxscore = decoded['boxscore'];
    if (boxscore is! Map) return const <MatchStatLine>[];
    final teams = boxscore['teams'];
    if (teams is! List || teams.length < 2) return const <MatchStatLine>[];
    const wanted = <String, String>{
      'possessionPct': 'الاستحواذ ٪',
      'totalShots': 'التسديدات',
      'shotsOnTarget': 'على المرمى',
      'wonCorners': 'الركنيات',
      'foulsCommitted': 'الأخطاء',
      'offsides': 'التسلل',
    };
    Map<String, String> statsOf(Object? teamEntry) {
      final result = <String, String>{};
      if (teamEntry is! Map) return result;
      final statistics = teamEntry['statistics'];
      if (statistics is! List) return result;
      for (final stat in statistics) {
        if (stat is! Map) continue;
        final name = (stat['name'] ?? '').toString();
        final value = (stat['displayValue'] ?? '').toString().trim();
        if (wanted.containsKey(name) && value.isNotEmpty) {
          result[name] = value;
        }
      }
      return result;
    }

    final home = statsOf(teams[0]);
    final away = statsOf(teams[1]);
    return <MatchStatLine>[
      for (final entry in wanted.entries)
        if (home.containsKey(entry.key) && away.containsKey(entry.key))
          MatchStatLine(entry.value, home[entry.key]!, away[entry.key]!),
    ];
  }

  /// ترتيب دوري من خدمة الترتيب القائمة (ESPN/مصدر العراق).
  Future<List<LeagueStandingEntry>> standings(String leagueKey) =>
      _standings.standingsFor(leagueKey);

  /// صف الفريق المطلوب بعينه من جدول الترتيب: الأدق مطابقة يفوز
  /// («ميلان» لا يأخذ صف «إنتر ميلان» ولو سبقه بالجدول).
  LeagueStandingEntry? entryForTeam(
      List<LeagueStandingEntry> entries, AssistantTeam team) {
    LeagueStandingEntry? best;
    var bestScore = -1;
    for (final entry in entries) {
      final score = team.standingsMatchScore(entry.teamName);
      if (score > bestScore) {
        bestScore = score;
        best = entry;
      }
    }
    return bestScore >= 0 ? best : null;
  }

  /// نتائج/مباريات اليوم الجارية والمنتهية من جدول التطبيق.
  Future<(TvEventsFeed, List<TvEventsMatch>)> todayMatches() async {
    final feed = await _matches.load();
    final relevant = feed.matches
        .where((m) => m.status == 'live' || m.status == 'finished')
        .toList();
    return (feed, relevant);
  }
}
