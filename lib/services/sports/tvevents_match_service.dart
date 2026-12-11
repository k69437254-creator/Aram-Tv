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
  static const String _cachePayloadKey = 'tvevents_soccer_payload_v1';
  static const String _cacheSavedAtKey = 'tvevents_soccer_saved_at_ms_v1';
  static const String _lastRequestAtKey = 'tvevents_soccer_last_request_ms_v1';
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

/// Strict matching prevents showing a broadcaster unless its channel is
/// actually present in the local channel library. Fuzzy matching is avoided.
class TvEventsChannelMatcher {
  TvEventsChannelMatcher._();

  static List<Channel> availableChannelsFor(
    Iterable<String> broadcasters,
    Iterable<Channel> library,
  ) {
    final byName = <String, Channel>{};
    for (final channel in library) {
      final key = _canonicalName(channel.name, stripRegion: false);
      if (key.isNotEmpty) byName.putIfAbsent(key, () => channel);
    }

    final output = <Channel>[];
    final seenIds = <String>{};
    for (final broadcaster in broadcasters) {
      final key = _canonicalName(broadcaster, stripRegion: true);
      final channel = byName[key];
      if (channel != null && seenIds.add(channel.id)) output.add(channel);
    }
    return output;
  }

  static String _canonicalName(String raw, {required bool stripRegion}) {
    var value = raw.trim().toLowerCase();
    if (stripRegion) {
      value = value.replaceFirst(RegExp(r'\s+\([a-z]{2,4}\)$'), '');
    }
    value = value
        .replaceAll(RegExp(r'[\u064B-\u065F\u0670\u0640]'), '')
        .replaceAll('&', 'and')
        .replaceAll(RegExp(r'[^a-z0-9\u0600-\u06FF]'), '');

    switch (value) {
      case 'iraqiasport':
      case 'iraqiasports':
      case 'aliraqiasports':
        return 'aliraqiasport';
      default:
        return value;
    }
  }
}
