import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:html/parser.dart' as html_parser;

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
  }) {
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
      final status = classes.contains('live')
          ? MajedSportMatchStatus.live
          : classes.contains('finished')
          ? MajedSportMatchStatus.finished
          : MajedSportMatchStatus.upcoming;

      final text = card.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      final time = RegExp(
        r'\b\d{1,2}:\d{2}\s*(?:AM|PM)(?![A-Za-z])',
        caseSensitive: false,
      ).firstMatch(text)?.group(0);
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
