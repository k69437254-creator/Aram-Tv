import 'dart:async';
import 'dart:convert';
import 'dart:io';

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

class MajedSportMatch {
  const MajedSportMatch({
    required this.id,
    required this.title,
    required this.pageUri,
    required this.day,
    required this.status,
    required this.kickoffText,
    required this.league,
  });

  final String id;
  final String title;
  final Uri pageUri;
  final MajedSportDay day;
  final MajedSportMatchStatus status;
  final String? kickoffText;
  final String? league;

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

class MajedSportService {
  static const _site = 'https://majedsport.lat/';
  static const refreshInterval = Duration(minutes: 1);
  static const _maxBytes = 4 * 1024 * 1024;
  // Football coverage, including stoppage/extra-time allowance. A stale
  // provider 'live' badge must not keep a match listed indefinitely.
  static const Duration _maximumMatchLiveWindow = Duration(hours: 2, minutes: 30);
  static const _playerHosts = {
    'yallashot.cyou',
    'www.yallashot.cyou',
    'yallashot.surf',
  };

  final Map<MajedSportDay, MajedSportFeed> _cache = {};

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
      final uri = Uri.parse(_site).resolve(day.path);
      final matches = parseMatchList(
        await _downloadText(uri),
        day: day,
        baseUri: uri,
      );
      final feed = MajedSportFeed(
        matches: List.unmodifiable(matches),
        fetchedAt: DateTime.now(),
        fromCache: false,
      );
      _cache[day] = feed;
      return feed;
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
    return parsePlayerUri(
      await _downloadText(match.pageUri),
      baseUri: match.pageUri,
    );
  }

  static List<MajedSportMatch> parseMatchList(
    String html, {
    required MajedSportDay day,
    Uri? baseUri,
    DateTime? nowInMecca,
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
      if (pageUri.scheme != 'https' ||
          !_isMajedHost(pageUri.host) ||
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
        ),
      );
    }

    return List.unmodifiable(result);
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

  static Uri parsePlayerUri(String html, {required Uri baseUri}) {
    final document = html_parser.parse(html);
    final frames = document.querySelectorAll('iframe[data-src], iframe[src]');
    if (frames.isEmpty) {
      throw const FormatException('لم يتم العثور على مشغل للمباراة.');
    }

    // The source may place promotional iframes before the actual player. Only
    // accept an HTTPS URL on an explicitly approved player host, and continue
    // scanning if an earlier iframe belongs to an advertisement.
    for (final frame in frames) {
      final candidates = <String?>[
        frame.attributes['data-src']?.trim(),
        frame.attributes['src']?.trim(),
      ];
      for (final raw in candidates) {
        if (raw == null || raw.isEmpty) continue;
        final uri = baseUri.resolve(raw);
        if (uri.scheme == 'https' &&
            _playerHosts.contains(uri.host.toLowerCase())) {
          return uri;
        }
      }
    }

    throw const FormatException(
      'تغيّر مصدر المشغل أو أصبح من نطاق غير معتمد. لم يتم فتحه لحماية التطبيق.',
    );
  }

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

  static bool _isMajedHost(String host) =>
      host.toLowerCase() == 'majedsport.lat' ||
      host.toLowerCase() == 'www.majedsport.lat';

  Future<String> _downloadText(Uri uri) async {
    final allowedHost =
        _isMajedHost(uri.host) || _playerHosts.contains(uri.host.toLowerCase());
    if (uri.scheme != 'https' || !allowedHost) {
      throw const FormatException('رابط مصدر المباريات غير صالح.');
    }

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..maxConnectionsPerHost = 2;

    try {
      final request = await client
          .getUrl(uri)
          .timeout(const Duration(seconds: 20));
      request.headers
        ..set(HttpHeaders.userAgentHeader, 'AramTv-MajedSport/1.0')
        ..set(HttpHeaders.acceptHeader, 'text/html,application/xhtml+xml');

      final response = await request.close().timeout(
        const Duration(seconds: 20),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          'تعذّر تحميل صفحة المصدر (HTTP ${response.statusCode}).',
          uri: uri,
        );
      }

      final bytes = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 20))) {
        if (bytes.length + chunk.length > _maxBytes) {
          throw const FormatException('صفحة المصدر أكبر من الحد المسموح.');
        }
        bytes.addAll(chunk);
      }
      return utf8.decode(bytes, allowMalformed: true);
    } finally {
      client.close(force: true);
    }
  }
}
