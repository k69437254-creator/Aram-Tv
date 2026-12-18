import 'dart:convert';
import 'dart:io';

/// Channel catalog adapted from the TVgarden provider in
/// https://github.com/Abodabodd/re-3arabi (TVgarden/Famelack).
/// The catalog is public; rights and availability of individual external
/// broadcasts remain with their respective owners/providers.
class TvGardenSportsStream {
  const TvGardenSportsStream({
    required this.name,
    required this.url,
    this.headers = const <String, String>{},
  });

  final String name;
  final String url;
  final Map<String, String> headers;
}

class TvGardenSportsChannel {
  const TvGardenSportsChannel({
    required this.id,
    required this.name,
    required this.countryCode,
    required this.countryName,
    required this.streams,
  });

  final String id;
  final String name;
  final String countryCode;
  final String countryName;
  final List<TvGardenSportsStream> streams;
}

class TvGardenSportsException implements Exception {
  const TvGardenSportsException(this.message);
  final String message;
  @override
  String toString() => message;
}

class TvGardenSportsService {
  static const List<String> _catalogUrls = [
    'https://raw.githubusercontent.com/famelack/famelack-data/refs/heads/main/tv/categories/sports.json',
    'https://raw.githubusercontent.com/famelack/famelack-data/main/tv/categories/sports.json',
  ];
  static const String _userAgent =
      'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 Chrome/122.0.0.0 Mobile Safari/537.36';
  static const int _maxResponseBytes = 4 * 1024 * 1024;
  static const Set<String> _arabicRegionCodes = {
    'iq',
    'bh',
    'jo',
    'kw',
    'om',
    'sa',
    'ae',
    'qa',
    'eg',
    'tn',
    'ma',
    'dz',
    'lb',
    'sy',
    'ps',
    'ly',
    'sd',
    'ye',
  };
  static const Map<String, String> _countryNames = {
    'iq': 'العراق',
    'bh': 'البحرين',
    'jo': 'الأردن',
    'kw': 'الكويت',
    'om': 'عُمان',
    'sa': 'السعودية',
    'ae': 'الإمارات',
    'qa': 'قطر',
    'eg': 'مصر',
    'tn': 'تونس',
    'ma': 'المغرب',
    'dz': 'الجزائر',
    'lb': 'لبنان',
    'sy': 'سوريا',
    'ps': 'فلسطين',
    'ly': 'ليبيا',
    'sd': 'السودان',
    'ye': 'اليمن',
    'il': 'إسرائيل',
    'tr': 'تركيا',
    'us': 'الولايات المتحدة',
    'gb': 'المملكة المتحدة',
    'fr': 'فرنسا',
    'it': 'إيطاليا',
    'es': 'إسبانيا',
    'de': 'ألمانيا',
    'in': 'الهند',
    'au': 'أستراليا',
    'ca': 'كندا',
    'br': 'البرازيل',
    'ru': 'روسيا',
  };

  static String _cachedEndpoint = _catalogUrls.first;
  static String? _cachedBody;
  static DateTime? _cachedAt;

  Future<List<TvGardenSportsChannel>> fetchChannels({
    required bool arabicOnly,
  }) async {
    final body = await _getCatalogBody();
    dynamic decoded;
    try {
      decoded = jsonDecode(body);
    } catch (_) {
      throw const TvGardenSportsException(
        'تعذّر قراءة قائمة القنوات الرياضية.',
      );
    }
    if (decoded is! List) {
      throw const TvGardenSportsException(
        'تنسيق قائمة القنوات الرياضية غير متوقع.',
      );
    }

    final channels = <TvGardenSportsChannel>[];
    for (final raw in decoded.whereType<Map>()) {
      final map = Map<String, dynamic>.from(raw);
      final name = _string(map['name']);
      final country = _string(map['country']).toLowerCase();
      final isArabicRegion = _arabicRegionCodes.contains(country);
      if (name.isEmpty || (arabicOnly != isArabicRegion)) continue;

      final sources = map['sources'];
      if (sources is! Map) continue;
      final rawStreams = sources['streams'];
      if (rawStreams is! List) continue;

      final streams = <TvGardenSportsStream>[];
      final seen = <String>{};
      for (final value in rawStreams) {
        final url = _validPlayableUrl(value?.toString() ?? '');
        if (url == null || !seen.add(url)) continue;
        streams.add(
          TvGardenSportsStream(
            name: streams.isEmpty
                ? 'السيرفر الأساسي'
                : 'السيرفر ${streams.length + 1}',
            url: url,
            headers: const {'User-Agent': _userAgent},
          ),
        );
      }
      // Ignore entries that only expose a YouTube page: the native Aram TV
      // player expects a direct HLS/DASH/M3U or MP4 URL rather than a web page URL.
      if (streams.isEmpty) continue;

      channels.add(
        TvGardenSportsChannel(
          id: _string(map['nanoid']).isEmpty
              ? '$country|$name'
              : _string(map['nanoid']),
          name: name,
          countryCode: country,
          countryName: _countryNames[country] ?? country.toUpperCase(),
          streams: List<TvGardenSportsStream>.unmodifiable(streams),
        ),
      );
    }
    channels.sort(
      (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
    );
    return List<TvGardenSportsChannel>.unmodifiable(channels);
  }

  Future<String> _getCatalogBody() async {
    final cachedAt = _cachedAt;
    final cachedBody = _cachedBody;
    if (cachedBody != null &&
        cachedAt != null &&
        DateTime.now().difference(cachedAt) < const Duration(minutes: 10)) {
      return cachedBody;
    }

    final endpoints = <String>{_cachedEndpoint, ..._catalogUrls};
    for (final endpoint in endpoints) {
      final uri = Uri.tryParse(endpoint);
      if (uri == null || !uri.hasAuthority) continue;
      final candidates = <Uri>{uri};
      if (uri.scheme == 'https') {
        candidates.add(uri.replace(scheme: 'http'));
      } else if (uri.scheme == 'http') {
        candidates.add(uri.replace(scheme: 'https'));
      }

      for (final candidate in candidates) {
        final client = HttpClient()
          ..connectionTimeout = const Duration(seconds: 10)
          ..idleTimeout = const Duration(seconds: 12)
          ..autoUncompress = true;
        try {
          final request = await client
              .getUrl(candidate)
              .timeout(const Duration(seconds: 12));
          request.headers.set(HttpHeaders.userAgentHeader, _userAgent);
          request.headers.set(HttpHeaders.acceptHeader, 'application/json');
          final response = await request.close().timeout(
            const Duration(seconds: 16),
          );
          if (response.statusCode != HttpStatus.ok) continue;
          final body = await _readResponse(response, client);
          final parsed = jsonDecode(body);
          if (parsed is! List) continue;
          _cachedEndpoint = endpoint;
          _cachedBody = body;
          _cachedAt = DateTime.now();
          return body;
        } catch (_) {
          // Use the alternate URL/protocol on the next iteration.
        } finally {
          client.close(force: true);
        }
      }
    }
    throw const TvGardenSportsException(
      'تعذّر الوصول إلى دليل القنوات الرياضية. تحقق من الإنترنت ثم أعد المحاولة.',
    );
  }

  Future<String> _readResponse(
    HttpClientResponse response,
    HttpClient client,
  ) async {
    final bytes = <int>[];
    await for (final chunk in response.timeout(const Duration(seconds: 18))) {
      if (bytes.length + chunk.length > _maxResponseBytes) {
        client.close(force: true);
        throw const FormatException(
          'Sports catalog response exceeded size limit.',
        );
      }
      bytes.addAll(chunk);
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  String _string(dynamic value) => value?.toString().trim() ?? '';

  String? _validPlayableUrl(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null ||
        !uri.hasAuthority ||
        !(uri.isScheme('http') || uri.isScheme('https')))
      return null;
    final path = uri.path.toLowerCase();
    final isDirectMedia =
        path.endsWith('.m3u8') ||
        path.endsWith('.m3u') ||
        path.endsWith('.mp4') ||
        path.endsWith('.mpd');
    if (!isDirectMedia) return null;
    return uri.toString();
  }
}
