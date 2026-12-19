import 'dart:convert';
import 'dart:io';

import 'package:html/parser.dart' as html_parser;

/// One row of a league standings table.
class LeagueStandingEntry {
  const LeagueStandingEntry({
    required this.rank,
    required this.teamName,
    required this.played,
    required this.wins,
    required this.draws,
    required this.losses,
    required this.goalDifference,
    required this.points,
    this.logoUrl,
  });

  final int rank;
  final String teamName;
  final int played;
  final int wins;
  final int draws;
  final int losses;
  final int goalDifference;
  final int points;
  final String? logoUrl;
}

/// Real league standings from verified public sources:
/// ESPN standings API for the eight leagues it covers (including Roshn),
/// and soccer-mobile's Iraq table for the Iraqi league (absent from ESPN).
/// No invented data: failures throw and the UI shows a retry message.
class LeagueStandingsService {
  LeagueStandingsService({HttpClient? client}) : _client = client;

  final HttpClient? _client;

  static const Map<String, String> espnCodes = <String, String>{
    'premierleague': 'eng.1',
    'laliga': 'esp.1',
    'bundesliga': 'ger.1',
    'seriea': 'ita.1',
    'primeiraliga': 'por.1',
    'ligue1': 'fra.1',
    'eredivisie': 'ned.1',
    'roshnleague': 'ksa.1',
  };

  static const String iraqStandingsUrl = 'https://soccer-mobile.com/iq/tabela';

  static const Duration _cacheLifetime = Duration(minutes: 10);
  static const Duration _timeout = Duration(seconds: 12);

  final Map<String, (DateTime, List<LeagueStandingEntry>)> _cache =
      <String, (DateTime, List<LeagueStandingEntry>)>{};
  final Map<String, Future<List<LeagueStandingEntry>>> _inFlight =
      <String, Future<List<LeagueStandingEntry>>>{};

  Future<List<LeagueStandingEntry>> standingsFor(
    String leagueKey, {
    bool refresh = false,
  }) {
    final cached = _cache[leagueKey];
    if (!refresh &&
        cached != null &&
        DateTime.now().difference(cached.$1) < _cacheLifetime) {
      return Future<List<LeagueStandingEntry>>.value(cached.$2);
    }
    return _inFlight.putIfAbsent(leagueKey, () async {
      try {
        final entries = leagueKey == 'iraqleague'
            ? parseIraqHtml(await _get(iraqStandingsUrl))
            : parseEspnJson(
                await _get(
                  'https://site.api.espn.com/apis/v2/sports/soccer/'
                  '${espnCodes[leagueKey]}/standings',
                ),
              );
        if (entries.isEmpty) {
          throw const FormatException('Empty standings response.');
        }
        _cache[leagueKey] = (DateTime.now(), entries);
        return entries;
      } finally {
        _inFlight.remove(leagueKey);
      }
    });
  }

  Future<String> _get(String url) async {
    final client = _client ?? HttpClient();
    final ownClient = _client == null;
    try {
      final request = await client.getUrl(Uri.parse(url)).timeout(_timeout);
      request.headers
        ..set(HttpHeaders.acceptHeader, 'application/json,text/html')
        ..set(HttpHeaders.userAgentHeader, 'AramTV/1.0');
      final response = await request.close().timeout(_timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await response.drain<void>();
        throw HttpException('Standings HTTP ${response.statusCode}');
      }
      final bytes = <int>[];
      await for (final chunk in response.timeout(_timeout)) {
        if (bytes.length + chunk.length > 3 * 1024 * 1024) {
          throw const FormatException('Standings response too large.');
        }
        bytes.addAll(chunk);
      }
      return utf8.decode(bytes, allowMalformed: true);
    } finally {
      if (ownClient) client.close(force: true);
    }
  }

  /// Parses ESPN `children[0].standings.entries[]`.
  static List<LeagueStandingEntry> parseEspnJson(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map) return const <LeagueStandingEntry>[];
    final children = decoded['children'];
    if (children is! List || children.isEmpty) {
      return const <LeagueStandingEntry>[];
    }
    final first = children.first;
    if (first is! Map) return const <LeagueStandingEntry>[];
    final standings = first['standings'];
    if (standings is! Map) return const <LeagueStandingEntry>[];
    final rawEntries = standings['entries'];
    if (rawEntries is! List) return const <LeagueStandingEntry>[];

    final entries = <LeagueStandingEntry>[];
    for (final raw in rawEntries) {
      if (raw is! Map) continue;
      final team = raw['team'];
      if (team is! Map) continue;
      final name =
          (team['displayName'] ?? team['name'] ?? '').toString().trim();
      if (name.isEmpty) continue;
      String? logo;
      final logos = team['logos'];
      if (logos is List && logos.isNotEmpty && logos.first is Map) {
        final href = (logos.first as Map)['href']?.toString().trim();
        if (href != null && href.startsWith('http')) logo = href;
      }
      final stats = <String, int>{};
      final rawStats = raw['stats'];
      if (rawStats is List) {
        for (final stat in rawStats) {
          if (stat is! Map) continue;
          final statName = stat['name']?.toString();
          if (statName == null) continue;
          final value = stat['value'];
          stats[statName] = value is num
              ? value.round()
              : int.tryParse(
                    (stat['displayValue'] ?? '').toString().replaceAll('+', ''),
                  ) ??
                  0;
        }
      }
      entries.add(
        LeagueStandingEntry(
          rank: stats['rank'] ?? entries.length + 1,
          teamName: name,
          played: stats['gamesPlayed'] ?? 0,
          wins: stats['wins'] ?? 0,
          draws: stats['ties'] ?? 0,
          losses: stats['losses'] ?? 0,
          goalDifference: stats['pointDifferential'] ?? 0,
          points: stats['points'] ?? 0,
          logoUrl: logo,
        ),
      );
    }
    entries.sort((a, b) => a.rank.compareTo(b.rank));
    return List<LeagueStandingEntry>.unmodifiable(entries);
  }

  /// Parses soccer-mobile Iraq table: `# Team Pts P W D L GD`.
  static List<LeagueStandingEntry> parseIraqHtml(String body) {
    final document = html_parser.parse(body);
    final entries = <LeagueStandingEntry>[];
    for (final row in document.querySelectorAll('table tr')) {
      final cells =
          row.querySelectorAll('td').map((cell) => cell.text.trim()).toList();
      if (cells.length < 8) continue;
      final rank = int.tryParse(cells[0]);
      final name = cells[1].trim();
      if (rank == null || name.isEmpty) continue;
      int value(int index) =>
          int.tryParse(cells[index].replaceAll('+', '')) ?? 0;
      entries.add(
        LeagueStandingEntry(
          rank: rank,
          teamName: name,
          points: value(2),
          played: value(3),
          wins: value(4),
          draws: value(5),
          losses: value(6),
          goalDifference: value(7),
        ),
      );
    }
    entries.sort((a, b) => a.rank.compareTo(b.rank));
    return List<LeagueStandingEntry>.unmodifiable(entries);
  }
}
