import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import 'cinema_models.dart';

enum CinemaStreamFormat { progressive, hls, dash }

class CinemaWork {
  const CinemaWork({
    required this.title,
    required this.url,
    required this.category,
    required this.providerId,
    this.posterUrl,
    this.year,
    this.rating,
    this.description = '',
    this.genres = const <String>[],
  });

  final String title;
  final String url;
  final CinemaCategory category;
  final String providerId;
  final String? posterUrl;
  final int? year;
  final double? rating;
  final String description;
  final List<String> genres;

  Map<String, dynamic> toMap() => <String, dynamic>{
    'title': title,
    'url': url,
    'providerId': providerId,
    'category': category.name,
    'posterUrl': posterUrl ?? '',
    'year': year,
    'rating': rating,
    'description': description,
    'genres': genres,
  };

  static CinemaWork? tryFromMap(Map<String, dynamic> value) {
    final title = (value['title'] ?? '').toString().trim();
    final rawUrl = (value['url'] ?? '').toString().trim();
    final category = CinemaCategoryLabel.parse(value['category']);
    final uri = Uri.tryParse(rawUrl);
    if (title.isEmpty ||
        category == null ||
        uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      return null;
    }
    final rawGenres = value['genres'];
    return CinemaWork(
      title: title,
      url: rawUrl,
      category: category,
      providerId: (value['providerId'] ?? 'akwam').toString(),
      posterUrl: (value['posterUrl'] ?? '').toString().trim().isEmpty
          ? null
          : value['posterUrl'].toString(),
      year: (value['year'] as num?)?.toInt(),
      rating: (value['rating'] as num?)?.toDouble(),
      description: (value['description'] ?? '').toString(),
      genres: rawGenres is List
          ? rawGenres.map((item) => item.toString()).toList()
          : const <String>[],
    );
  }
}

class CinemaEpisode {
  const CinemaEpisode({
    required this.title,
    required this.url,
    this.season = 1,
    this.number,
    this.posterUrl,
  });
  final String title;
  final String url;
  final int season;
  final int? number;
  final String? posterUrl;
}

class CinemaSeason {
  const CinemaSeason({
    required this.number,
    required this.title,
    required this.episodes,
  });
  final int number;
  final String title;
  final List<CinemaEpisode> episodes;
}

class CinemaDetails {
  const CinemaDetails({
    required this.work,
    required this.title,
    required this.description,
    required this.seasons,
    this.backgroundUrl,
    this.year,
    this.rating,
    this.genres = const <String>[],
  });
  final CinemaWork work;
  final String title;
  final String description;
  final String? backgroundUrl;
  final int? year;
  final double? rating;
  final List<String> genres;
  final List<CinemaSeason> seasons;
  bool get hasEpisodes => seasons.any((season) => season.episodes.isNotEmpty);
}

class CinemaStreamSource {
  const CinemaStreamSource({
    required this.name,
    required this.url,
    required this.format,
    required this.headers,
    this.quality,
    this.fallbackUrls = const <String>[],
    this.verified = true,
    this.verificationNote,
  });
  final String name;
  final String url;
  final CinemaStreamFormat format;
  final Map<String, String> headers;
  final int? quality;

  /// Alternate URLs for the same mirror (for example HTTP/HTTPS compatibility).
  final List<String> fallbackUrls;

  /// False when the provider explicitly exposed a URL but it was not pre-verified.
  final bool verified;
  final String? verificationNote;

  String get formatLabel {
    switch (format) {
      case CinemaStreamFormat.progressive:
        return 'ملف مباشر';
      case CinemaStreamFormat.hls:
        return 'HLS';
      case CinemaStreamFormat.dash:
        return 'MPEG-DASH';
    }
  }
}

class CinemaHttpResponse {
  const CinemaHttpResponse({
    required this.statusCode,
    required this.finalUri,
    required this.headers,
    required this.body,
  });
  final int statusCode;
  final Uri finalUri;
  final Map<String, List<String>> headers;
  final String body;
}

class CinemaProbeResponse {
  const CinemaProbeResponse({
    required this.statusCode,
    required this.contentType,
    required this.prefix,
  });
  final int statusCode;
  final String contentType;
  final String prefix;
}

abstract interface class CinemaTransport {
  Future<CinemaHttpResponse> get(
    Uri uri, {
    required Map<String, String> headers,
  });
  Future<CinemaProbeResponse> probe(
    Uri uri, {
    required Map<String, String> headers,
  });
}

class CinemaResolutionException implements Exception {
  const CinemaResolutionException(
    this.message, [
    this.attempts = const <String>[],
  ]);
  final String message;
  final List<String> attempts;

  @override
  String toString() {
    if (attempts.isEmpty) return message;
    return message + ' التفاصيل: ' + attempts.take(5).join('؛ ');
  }
}

class CinemaMediaValidation {
  const CinemaMediaValidation({
    required this.format,
    required this.verified,
    this.note,
  });
  final CinemaStreamFormat format;
  final bool verified;
  final String? note;
}

/// An independent validation engine. Range is a probe, not proof that media is invalid.
class CinemaPlaybackResolutionEngine {
  const CinemaPlaybackResolutionEngine(this.transport);
  final CinemaTransport transport;

  bool _hasMediaExtension(Uri uri) {
    final path = uri.path.toLowerCase();
    return path.endsWith('.m3u8') ||
        path.endsWith('.mpd') ||
        path.endsWith('.mp4') ||
        path.endsWith('.m4v') ||
        path.endsWith('.webm') ||
        path.endsWith('.mov') ||
        path.endsWith('.mkv') ||
        path.endsWith('.ts');
  }

  bool _looksLikeMediaBytes(String prefix) {
    final value = prefix.trimLeft();
    return value.contains('ftyp') ||
        value.startsWith('OggS') ||
        value.startsWith('ID3') ||
        value.startsWith('#EXTM3U') ||
        value.contains('<MPD') ||
        value.contains(':MPD');
  }

  bool _looksLikeHtml(CinemaProbeResponse probe) {
    final prefix = probe.prefix.trimLeft().toLowerCase();
    final type = probe.contentType.toLowerCase();
    if (prefix.startsWith('<!doctype html') ||
        prefix.startsWith('<html') ||
        prefix.startsWith('<head') ||
        prefix.startsWith('<body') ||
        prefix.startsWith('<script') ||
        prefix.contains('cloudflare ray id') ||
        prefix.contains('just a moment'))
      return true;
    if (type.contains('text/html')) {
      if (prefix.isEmpty)
        return probe.statusCode >= 200 && probe.statusCode < 400;
      final playlist = prefix.startsWith('#extm3u');
      final dash = prefix.contains('<mpd') || prefix.contains(':mpd');
      final binary =
          prefix.contains('ftyp') ||
          prefix.startsWith('oggs') ||
          prefix.startsWith('id3');
      return !playlist && !dash && !binary;
    }
    return false;
  }

  CinemaStreamFormat _format(Uri uri, String contentType) {
    final path = uri.path.toLowerCase();
    final type = contentType.toLowerCase();
    if (path.endsWith('.m3u8') ||
        type.contains('mpegurl') ||
        type.contains('vnd.apple')) {
      return CinemaStreamFormat.hls;
    }
    if (path.endsWith('.mpd') || type.contains('dash+xml'))
      return CinemaStreamFormat.dash;
    return CinemaStreamFormat.progressive;
  }

  CinemaMediaValidation? classify(
    Uri uri,
    CinemaProbeResponse probe, {
    bool explicitMedia = false,
  }) {
    final type = probe.contentType.toLowerCase();
    final prefix = probe.prefix.trimLeft();
    final format = _format(uri, probe.contentType);
    final hls = format == CinemaStreamFormat.hls;
    final dash = format == CinemaStreamFormat.dash;
    final knownMedia =
        explicitMedia ||
        _hasMediaExtension(uri) ||
        type.startsWith('video/') ||
        type.contains('mpegurl') ||
        type.contains('dash+xml') ||
        type.contains('vnd.apple');
    if (_looksLikeHtml(probe)) return null;
    final statusOk = probe.statusCode >= 200 && probe.statusCode < 400;

    if (statusOk) {
      if (hls) {
        if (prefix.startsWith('#EXTM3U'))
          return CinemaMediaValidation(format: format, verified: true);
        if (type.contains('mpegurl') || type.contains('vnd.apple')) {
          return const CinemaMediaValidation(
            format: CinemaStreamFormat.hls,
            verified: false,
            note: 'لم يسمح فحص النطاق بقراءة قائمة HLS كاملة',
          );
        }
        return null;
      }
      if (dash) {
        if (prefix.contains('<MPD') || prefix.contains(':MPD'))
          return CinemaMediaValidation(format: format, verified: true);
        if (type.contains('dash+xml'))
          return CinemaMediaValidation(
            format: format,
            verified: false,
            note: 'لم يسمح فحص النطاق بقراءة بيان DASH كاملًا',
          );
        return null;
      }
      if (type.startsWith('video/') || _looksLikeMediaBytes(prefix)) {
        return CinemaMediaValidation(format: format, verified: true);
      }
      if (knownMedia && prefix.isEmpty) {
        return CinemaMediaValidation(
          format: format,
          verified: false,
          note: 'استجاب الخادم دون بيانات قابلة للفحص؛ ستتم تجربة الرابط مع الترويسات',
        );
      }
      if (_hasMediaExtension(uri) &&
          type.contains('octet-stream') &&
          prefix.isNotEmpty) {
        return CinemaMediaValidation(format: format, verified: true);
      }
      return null;
    }

    if (probe.statusCode == 404 || probe.statusCode == 410) return null;
    const retryable = <int>{401, 403, 405, 416, 429, 500, 501, 502, 503, 504};
    if (knownMedia &&
        (retryable.contains(probe.statusCode) ||
            _looksLikeMediaBytes(prefix) ||
            type.startsWith('video/'))) {
      return CinemaMediaValidation(
        format: format,
        verified: false,
        note:
            'رفض الخادم فحص الرابط أو قيّد الوصول (HTTP ' +
            probe.statusCode.toString() +
            ')',
      );
    }
    return null;
  }

  Future<CinemaMediaValidation?> validate(
    Uri uri, {
    required Map<String, String> headers,
    bool explicitMedia = false,
  }) async {
    try {
      final probe = await transport
          .probe(uri, headers: headers)
          .timeout(const Duration(seconds: 12));
      return classify(uri, probe, explicitMedia: explicitMedia);
    } catch (error) {
      if (explicitMedia || _hasMediaExtension(uri)) {
        return CinemaMediaValidation(
          format: _format(uri, ''),
          verified: false,
          note:
              'تعذر فحص الرابط مبدئيًا (' + error.runtimeType.toString() + ')',
        );
      }
      return null;
    }
  }
}

class IoCinemaTransport implements CinemaTransport {
  IoCinemaTransport({HttpClient? client}) : _client = client ?? HttpClient() {
    // Keep source resolution bounded; the UI's overall timeout must not be
    // shorter than a single unbounded HTTP read.
    _client.connectionTimeout = const Duration(seconds: 8);
    _client.idleTimeout = const Duration(seconds: 10);
  }

  final HttpClient _client;

  @override
  Future<CinemaHttpResponse> get(
    Uri uri, {
    required Map<String, String> headers,
  }) async {
    final request = await _client
        .getUrl(uri)
        .timeout(const Duration(seconds: 8));
    request.followRedirects = true;
    request.maxRedirects = 8;
    headers.forEach((name, value) => request.headers.set(name, value));
    final response = await request.close().timeout(const Duration(seconds: 10));
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(const Duration(seconds: 10))) {
      bytes.add(chunk);
      if (bytes.length > 8 * 1024 * 1024) {
        throw const FormatException('استجابة المصدر تجاوزت الحد المسموح');
      }
    }
    final responseHeaders = <String, List<String>>{};
    response.headers.forEach((name, values) {
      responseHeaders[name.toLowerCase()] = List<String>.from(values);
    });
    var finalUri = uri;
    for (final redirect in response.redirects) {
      finalUri = finalUri.resolveUri(redirect.location);
    }
    return CinemaHttpResponse(
      statusCode: response.statusCode,
      finalUri: finalUri,
      headers: responseHeaders,
      body: utf8.decode(bytes.takeBytes(), allowMalformed: true),
    );
  }

  @override
  Future<CinemaProbeResponse> probe(
    Uri uri, {
    required Map<String, String> headers,
  }) async {
    final request = await _client
        .getUrl(uri)
        .timeout(const Duration(seconds: 8));
    request.followRedirects = true;
    request.maxRedirects = 8;
    headers.forEach((name, value) => request.headers.set(name, value));
    request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-8191');
    final response = await request.close().timeout(const Duration(seconds: 8));
    List<int> prefix = const <int>[];
    try {
      prefix = await response.first.timeout(const Duration(seconds: 4));
    } on StateError {
      prefix = const <int>[];
    } on TimeoutException {
      prefix = const <int>[];
    }
    return CinemaProbeResponse(
      statusCode: response.statusCode,
      contentType: response.headers.contentType?.mimeType ?? '',
      prefix: utf8.decode(prefix, allowMalformed: true),
    );
  }

  void close() => _client.close(force: true);
}

abstract interface class CinemaCatalogConnector {
  String get id;
  String get name;
  bool supports(CinemaCategory category);
  Future<List<CinemaWork>> browse(CinemaCategory category, {int page = 1});
  Future<List<CinemaWork>> catalog(CinemaCategory category, {int page = 1});
  Future<List<CinemaWork>> search(
    String query,
    CinemaCategory category, {
    int page = 1,
  });
  Future<CinemaDetails> details(CinemaWork work);
  Future<List<CinemaSeason>> seasons(CinemaWork work);
  Future<List<CinemaEpisode>> episodes(CinemaWork work, {int? seasonNumber});
  Future<List<CinemaStreamSource>> resolve(String mediaPageUrl);
}

mixin _CinemaCatalogOperations implements CinemaCatalogConnector {
  @override
  Future<List<CinemaWork>> catalog(CinemaCategory category, {int page = 1}) =>
      browse(category, page: page);

  @override
  Future<List<CinemaSeason>> seasons(CinemaWork work) async =>
      (await details(work)).seasons;

  @override
  Future<List<CinemaEpisode>> episodes(
    CinemaWork work, {
    int? seasonNumber,
  }) async {
    final result = await details(work);
    return result.seasons
        .where(
          (season) => seasonNumber == null || season.number == seasonNumber,
        )
        .expand((season) => season.episodes)
        .toList(growable: false);
  }
}

class _CinemaConnectorBase {
  _CinemaConnectorBase({CinemaTransport? transport})
    : transport = transport ?? IoCinemaTransport();

  final CinemaTransport transport;
  late final CinemaPlaybackResolutionEngine _playbackEngine =
      CinemaPlaybackResolutionEngine(transport);
  final Map<String, Map<String, String>> cookies =
      <String, Map<String, String>>{};

  Map<String, String> cookieHeader(Uri uri) {
    final values = <String, String>{};
    for (final entry in cookies.entries) {
      if (uri.host == entry.key || uri.host.endsWith('.' + entry.key)) {
        values.addAll(entry.value);
      }
    }
    return <String, String>{
      if (values.isNotEmpty)
        HttpHeaders.cookieHeader: values.entries
            .map((entry) => entry.key + '=' + entry.value)
            .join('; '),
    };
  }

  void captureCookies(CinemaHttpResponse response) {
    final values = response.headers['set-cookie'] ?? const <String>[];
    if (values.isEmpty) return;
    final jar = cookies.putIfAbsent(
      response.finalUri.host,
      () => <String, String>{},
    );
    for (final raw in values) {
      final pair = raw.split(';').first.trim();
      final separator = pair.indexOf('=');
      if (separator <= 0) continue;
      final name = pair.substring(0, separator).trim();
      final value = pair.substring(separator + 1).trim();
      if (name.isEmpty) continue;
      if (value.isEmpty) {
        jar.remove(name);
      } else {
        jar[name] = value;
      }
    }
  }

  Future<CinemaHttpResponse> fetch(
    Uri uri, {
    required String userAgent,
    required String referer,
    Map<String, String> extraHeaders = const <String, String>{},
  }) async {
    final headers = <String, String>{
      HttpHeaders.userAgentHeader: userAgent,
      HttpHeaders.acceptHeader:
          'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
      HttpHeaders.acceptLanguageHeader: 'ar,en-US;q=0.8,en;q=0.6',
      HttpHeaders.refererHeader: referer,
      ...cookieHeader(uri),
      ...extraHeaders,
    };
    final response = await transport.get(uri, headers: headers);
    captureCookies(response);
    if (response.statusCode < 200 || response.statusCode >= 400) {
      throw HttpException(
        'استجابة المصدر HTTP ' + response.statusCode.toString(),
        uri: uri,
      );
    }
    return response;
  }

  Uri absolute(String raw, Uri base) {
    final value = raw.trim();
    if (value.isEmpty) return base;
    final parsed = Uri.tryParse(value);
    if (parsed == null) return base;
    return parsed.hasScheme ? parsed : base.resolveUri(parsed);
  }

  String poster(dom.Element element, Uri base) {
    final image = element.querySelector('img');
    final raw =
        image?.attributes['data-src'] ??
        image?.attributes['data-image'] ??
        image?.attributes['data-lazy-src'] ??
        image?.attributes['data-original'] ??
        image?.attributes['src'] ??
        '';
    return raw.trim().isEmpty ? '' : absolute(raw, base).toString();
  }

  int? yearFrom(String text) {
    final match = RegExp(r'\b(?:19|20)\d{2}\b').firstMatch(text);
    return int.tryParse(match?.group(0) ?? '');
  }

  double? ratingFrom(String text) {
    final values = RegExp(r'\d+(?:\.\d+)?')
        .allMatches(text)
        .map((match) => double.tryParse(match.group(0) ?? ''))
        .whereType<double>()
        .toList();
    if (values.isEmpty) return null;
    return values.first;
  }

  String plotFrom(dom.Document document) {
    for (final heading in document.querySelectorAll('h2, h3, h4')) {
      if (!heading.text.contains('قصة')) continue;
      final next = heading.nextElementSibling;
      if (next != null && next.text.trim().isNotEmpty) return next.text.trim();
      final parentText = heading.parent?.text.trim() ?? '';
      if (parentText.length > heading.text.length) {
        return parentText.replaceFirst(heading.text, '').trim();
      }
    }
    return document
            .querySelector('meta[name="description"]')
            ?.attributes['content']
            ?.trim() ??
        document
            .querySelector('meta[property="og:description"]')
            ?.attributes['content']
            ?.trim() ??
        '';
  }

  int? episodeNumber(String title) {
    final values = RegExp(r'\d+')
        .allMatches(title)
        .map((match) => int.tryParse(match.group(0) ?? ''))
        .whereType<int>()
        .toList();
    return values.isEmpty ? null : values.last;
  }

  int seasonNumber(String title) {
    final numeric = episodeNumber(title);
    if (numeric != null) return numeric;
    const arabic = <String, int>{
      'الأول': 1,
      'الاول': 1,
      'الثاني': 2,
      'الثالث': 3,
      'الرابع': 4,
      'الخامس': 5,
      'السادس': 6,
      'السابع': 7,
      'الثامن': 8,
      'التاسع': 9,
      'العاشر': 10,
      'الحادي عشر': 11,
      'الثاني عشر': 12,
    };
    for (final entry in arabic.entries) {
      if (title.contains(entry.key)) return entry.value;
    }
    return 1;
  }

  CinemaStreamFormat formatFor(Uri uri, String contentType) {
    final path = uri.path.toLowerCase();
    final type = contentType.toLowerCase();
    if (path.endsWith('.m3u8') ||
        type.contains('mpegurl') ||
        type.contains('vnd.apple')) {
      return CinemaStreamFormat.hls;
    }
    if (path.endsWith('.mpd') || type.contains('dash+xml'))
      return CinemaStreamFormat.dash;
    return CinemaStreamFormat.progressive;
  }

  Future<void> validateMedia(
    List<CinemaStreamSource> output,
    Set<String> seen,
    Uri uri, {
    required String userAgent,
    required String referer,
    required String name,
    required String cookie,
    int? quality,
    int depth = 0,
    bool explicitMedia = false,
    List<String>? diagnostics,
  }) async {
    if (uri.scheme != 'http' && uri.scheme != 'https') {
      diagnostics?.add('تم تجاهل رابط ببروتوكول غير مدعوم');
      return;
    }
    if (!seen.add(uri.toString())) return;
    final cookieForUri = cookieHeader(uri)[HttpHeaders.cookieHeader] ?? cookie;
    final headers = <String, String>{
      HttpHeaders.userAgentHeader: userAgent,
      HttpHeaders.refererHeader: referer,
      if (cookieForUri.isNotEmpty) HttpHeaders.cookieHeader: cookieForUri,
    };
    try {
      final validation = await _playbackEngine.validate(
        uri,
        headers: headers,
        explicitMedia: explicitMedia,
      );
      if (validation == null) {
        diagnostics?.add('رُفض رابط غير مؤكد أو صفحة HTML بدل الوسائط');
        return;
      }
      if (validation.format == CinemaStreamFormat.hls && depth < 2) {
        try {
          final playlist = await transport
              .get(uri, headers: headers)
              .timeout(const Duration(seconds: 12));
          final body = playlist.body.trimLeft();
          final isPlaylist = body.startsWith('#EXTM3U');
          final statusOk =
              playlist.statusCode >= 200 && playlist.statusCode < 400;
          if (isPlaylist && statusOk) {
            final lines = playlist.body.split(RegExp(r'\r?\n'));
            var variants = 0;
            for (var index = 0; index < lines.length; index++) {
              final line = lines[index].trim();
              if (!line.startsWith('#EXT-X-STREAM-INF')) continue;
              var next = '';
              for (var j = index + 1; j < lines.length; j++) {
                final candidate = lines[j].trim();
                if (candidate.isNotEmpty && !candidate.startsWith('#')) {
                  next = candidate;
                  break;
                }
              }
              if (next.isEmpty) continue;
              final match = RegExp(r'RESOLUTION=[0-9]+x([0-9]+)')
                  .firstMatch(line);
              final height = int.tryParse(match?.group(1) ?? '');
              await validateMedia(
                output,
                seen,
                absolute(next, playlist.finalUri),
                userAgent: userAgent,
                referer: uri.toString(),
                name: height == null
                    ? name + ' (Auto)'
                    : name + ' (' + height.toString() + 'p)',
                cookie: cookieForUri,
                quality: height,
                depth: depth + 1,
                explicitMedia: true,
                diagnostics: diagnostics,
              );
              variants++;
            }
            if (variants > 0) return;
            output.add(
              CinemaStreamSource(
                name: name,
                url: uri.toString(),
                format: validation.format,
                headers: headers,
                quality: quality,
                verified: true,
              ),
            );
            return;
          }
          final lower = body.toLowerCase();
          final html =
              lower.startsWith('<!doctype html') ||
              lower.startsWith('<html') ||
              lower.startsWith('<head') ||
              lower.startsWith('<body') ||
              lower.contains('just a moment');
          if (html) {
            diagnostics?.add(
              'أعاد عنوان HLS صفحة HTML أو صفحة حماية بدل قائمة تشغيل',
            );
            return;
          }
          if (!isPlaylist && validation.verified) {
            diagnostics?.add(
              'لم يُرجع GET قائمة HLS صالحة (HTTP ' +
                  playlist.statusCode.toString() +
                  ')',
            );
            return;
          }
          if (playlist.statusCode == 404 || playlist.statusCode == 410) {
            diagnostics?.add(
              'رابط HLS غير موجود (HTTP ' +
                  playlist.statusCode.toString() +
                  ')',
            );
            return;
          }
          output.add(
            CinemaStreamSource(
              name: name,
              url: uri.toString(),
              format: validation.format,
              headers: headers,
              quality: quality,
              verified: false,
              verificationNote: validation.note ?? 'تعذر تأكيد قائمة HLS',
            ),
          );
          diagnostics?.add(
            'أُبقي رابط HLS مرشحًا غير مؤكد لتجربته داخل المشغل',
          );
          return;
        } catch (error) {
          diagnostics?.add(
            'تعذرت قراءة قائمة HLS (' + error.runtimeType.toString() + ')',
          );
          output.add(
            CinemaStreamSource(
              name: name,
              url: uri.toString(),
              format: validation.format,
              headers: headers,
              quality: quality,
              verified: false,
              verificationNote: validation.note ?? 'تعذر تأكيد قائمة HLS',
            ),
          );
          return;
        }
      }
      output.add(
        CinemaStreamSource(
          name: name,
          url: uri.toString(),
          format: validation.format,
          headers: headers,
          quality: quality,
          verified: validation.verified,
          verificationNote: validation.note,
        ),
      );
    } catch (error) {
      diagnostics?.add(
        'تعذر تقييم مرشح تشغيل (' + error.runtimeType.toString() + ')',
      );
    }
  }
}

class CinemaAkwamConnector extends _CinemaConnectorBase
    with _CinemaCatalogOperations
    implements CinemaCatalogConnector {
  CinemaAkwamConnector({super.transport});
  static final CinemaAkwamConnector instance = CinemaAkwamConnector();
  static const String _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';
  Uri _baseUri = Uri.parse('https://akwam.ss/');

  @override
  String get id => 'akwam';
  @override
  String get name => 'Akwam';
  @override
  bool supports(CinemaCategory category) => category != CinemaCategory.cartoon;

  @override
  Future<List<CinemaWork>> browse(
    CinemaCategory category, {
    int page = 1,
  }) async {
    if (!supports(category)) return const <CinemaWork>[];
    if (page < 1) throw ArgumentError.value(page, 'page');
    final paths = <String>[];
    switch (category) {
      case CinemaCategory.movie:
        paths.add('/movies');
        break;
      case CinemaCategory.series:
        paths.add('/series');
        break;
      case CinemaCategory.asianDrama:
        paths.add(
          '/series?section=33&category=0&rating=0&year=0&language=0&formats=0&quality=0',
        );
        break;
      case CinemaCategory.anime:
        paths.add('/movies');
        paths.add('/series');
        break;
      case CinemaCategory.cartoon:
        break;
    }
    final output = <CinemaWork>[];
    final seen = <String>{};
    for (final path in paths) {
      final route = _baseUri.resolve(path);
      final uri = page <= 1
          ? route
          : route.replace(
              queryParameters: <String, String>{
                ...route.queryParameters,
                'page': page.toString(),
              },
            );
      try {
        final response = await fetch(
          uri,
          userAgent: _userAgent,
          referer: _baseUri.toString(),
        );
        if (response.finalUri.host.endsWith('akwam.ss')) {
          _baseUri = Uri(
            scheme: response.finalUri.scheme,
            host: response.finalUri.host,
          );
        }
        final document = html_parser.parse(response.body);
        for (final card in document.querySelectorAll(
          'div.col-lg-auto.col-md-4.col-6, div.col-lg-4.col-md-6',
        )) {
          final anchor =
              card.querySelector('h3.entry-title a') ??
              card.querySelector('h3 a');
          final title = anchor?.text.trim() ?? '';
          final rawUrl =
              anchor?.attributes['href'] ??
              card.querySelector('a[href]')?.attributes['href'] ??
              '';
          if (title.isEmpty || rawUrl.isEmpty) continue;
          final itemUri = absolute(rawUrl, response.finalUri).removeFragment();
          if (!_matchesCategory(
            category,
            title + ' ' + card.text,
            itemUri,
            route,
          ))
            continue;
          if (!seen.add(itemUri.toString())) continue;
          final image = poster(card, response.finalUri);
          output.add(
            CinemaWork(
              title: title,
              url: itemUri.toString(),
              category: category,
              providerId: id,
              posterUrl: image.isEmpty ? null : image,
              year: yearFrom(card.text),
              rating: ratingFrom(
                card.querySelector('span.mx-2, .rating, .score')?.text ?? '',
              ),
            ),
          );
        }
      } catch (_) {
        // Category routes are independent; preserve successful route results.
      }
    }
    return output;
  }

  bool _matchesCategory(
    CinemaCategory category,
    String text,
    Uri itemUri,
    Uri route,
  ) {
    switch (category) {
      case CinemaCategory.movie:
        return !itemUri.path.contains('/series/') &&
            !itemUri.path.contains('/episode/');
      case CinemaCategory.series:
        return itemUri.path.contains('/series/') || route.path == '/series';
      case CinemaCategory.anime:
        final lower = text.toLowerCase();
        return lower.contains('انمي') ||
            lower.contains('أنمي') ||
            lower.contains('anime');
      case CinemaCategory.asianDrama:
        return route.queryParameters['section'] == '33' ||
            RegExp(r'آسيو|اسيو|كوري|كورية|صيني|صينية|ياباني|يابانية|تايلند')
                .hasMatch(text);
      case CinemaCategory.cartoon:
        return false;
    }
  }

  @override
  Future<List<CinemaWork>> search(
    String query,
    CinemaCategory category, {
    int page = 1,
  }) async {
    final term = query.trim();
    if (!supports(category) || term.isEmpty) return const <CinemaWork>[];
    final parameters = <String, String>{'q': term};
    if (page > 1) parameters['page'] = page.toString();
    final uri = _baseUri.replace(path: '/search', queryParameters: parameters);
    final response = await fetch(
      uri,
      userAgent: _userAgent,
      referer: _baseUri.toString(),
    );
    final document = html_parser.parse(response.body);
    final output = <CinemaWork>[];
    final seen = <String>{};
    for (final card in document.querySelectorAll(
      'div.col-lg-auto.col-md-4.col-6',
    )) {
      final anchor =
          card.querySelector('h3.entry-title a') ?? card.querySelector('h3 a');
      final title = anchor?.text.trim() ?? '';
      final rawUrl = anchor?.attributes['href'] ?? '';
      if (title.isEmpty || rawUrl.isEmpty) continue;
      final itemUri = absolute(rawUrl, response.finalUri).removeFragment();
      if (!_matchesCategory(category, title + ' ' + card.text, itemUri, uri))
        continue;
      if (!seen.add(itemUri.toString())) continue;
      final image = poster(card, response.finalUri);
      output.add(
        CinemaWork(
          title: title,
          url: itemUri.toString(),
          category: category,
          providerId: id,
          posterUrl: image.isEmpty ? null : image,
          year: yearFrom(card.text),
        ),
      );
    }
    return output;
  }

  List<CinemaEpisode> _episodesFrom(
    dom.Document document,
    Uri base,
    int season,
  ) {
    final result = <CinemaEpisode>[];
    final seen = <String>{};
    for (final container in document.querySelectorAll(
      '#series-episodes div.col-lg-4, #series-episodes div.col-md-6',
    )) {
      final anchor = container.querySelector('a[href*="/episode/"]');
      final raw = anchor?.attributes['href'] ?? '';
      final title =
          anchor?.querySelector('h2')?.text.trim() ?? anchor?.text.trim() ?? '';
      if (raw.isEmpty || title.isEmpty) continue;
      final uri = absolute(raw, base).removeFragment();
      if (!seen.add(uri.toString())) continue;
      final image = poster(container, base);
      result.add(
        CinemaEpisode(
          title: title,
          url: uri.toString(),
          season: season,
          number: episodeNumber(title),
          posterUrl: image.isEmpty ? null : image,
        ),
      );
    }
    result.sort((a, b) => (a.number ?? 9999).compareTo(b.number ?? 9999));
    return result;
  }

  @override
  Future<CinemaDetails> details(CinemaWork work) async {
    final pageUri = Uri.parse(work.url).removeFragment();
    final response = await fetch(
      pageUri,
      userAgent: _userAgent,
      referer: _baseUri.toString(),
    );
    final document = html_parser.parse(response.body);
    final heading = document.querySelector('h1.entry-title');
    final title = heading?.text.trim().isNotEmpty == true
        ? heading!.text.trim()
        : work.title;
    final image =
        document
            .querySelector('meta[property="og:image"]')
            ?.attributes['content'] ??
        work.posterUrl ??
        '';
    final description = plotFrom(document);
    final rating =
        ratingFrom(document.querySelector('span.mx-2')?.text ?? '') ??
        work.rating;
    final yearLink = document.querySelector(
      'div.font-size-16.text-white a[href*="/year/"]',
    );
    final year = int.tryParse(yearLink?.text.trim() ?? '') ?? work.year;
    final genres = document
        .querySelectorAll(
          'div.font-size-16.text-white a[href*="/genre/"], div.font-size-16.text-white a[href*="/category/"]',
        )
        .map((item) => item.text.trim())
        .where((item) => item.isNotEmpty)
        .toSet()
        .toList();
    final seasonLinks = <String, String>{pageUri.toString(): title};
    for (final anchor in document.querySelectorAll(
      'div.widget-body > a.btn[href*="/series/"]',
    )) {
      final raw = anchor.attributes['href'] ?? '';
      final seasonTitle = anchor.text.trim();
      if (raw.isNotEmpty && seasonTitle.isNotEmpty) {
        final seasonUri = absolute(raw, response.finalUri).removeFragment();
        seasonLinks[seasonUri.toString()] = seasonTitle;
      }
    }
    final allEpisodes = <CinemaEpisode>[];
    final directEpisodes = _episodesFrom(document, response.finalUri, 1);
    final isSeries = seasonLinks.length > 1 || directEpisodes.isNotEmpty;
    final seasons = <CinemaSeason>[];
    if (isSeries) {
      final sorted = seasonLinks.entries.toList()
        ..sort(
          (a, b) => seasonNumber(a.value).compareTo(seasonNumber(b.value)),
        );
      for (final season in sorted) {
        final number = seasonNumber(season.value);
        if (season.key == pageUri.toString() && directEpisodes.isNotEmpty) {
          allEpisodes.addAll(
            directEpisodes.map(
              (episode) => CinemaEpisode(
                title: episode.title,
                url: episode.url,
                season: number,
                number: episode.number,
                posterUrl: episode.posterUrl,
              ),
            ),
          );
          continue;
        }
        try {
          final seasonResponse = await fetch(
            Uri.parse(season.key),
            userAgent: _userAgent,
            referer: response.finalUri.toString(),
          );
          allEpisodes.addAll(
            _episodesFrom(
              html_parser.parse(seasonResponse.body),
              seasonResponse.finalUri,
              number,
            ),
          );
        } catch (_) {
          // Keep available seasons when one season request fails.
        }
      }
      final grouped = <int, List<CinemaEpisode>>{};
      for (final episode in allEpisodes) {
        grouped
            .putIfAbsent(episode.season, () => <CinemaEpisode>[])
            .add(episode);
      }
      for (final entry in grouped.entries) {
        final labels = sorted
            .where((item) => seasonNumber(item.value) == entry.key)
            .map((item) => item.value)
            .toList();
        seasons.add(
          CinemaSeason(
            number: entry.key,
            title: labels.isEmpty
                ? 'الموسم ' + entry.key.toString()
                : labels.first,
            episodes: List<CinemaEpisode>.unmodifiable(entry.value),
          ),
        );
      }
      seasons.sort((a, b) => a.number.compareTo(b.number));
    }
    final updatedWork = CinemaWork(
      title: title,
      url: pageUri.toString(),
      category: work.category,
      providerId: id,
      posterUrl: image.isEmpty
          ? work.posterUrl
          : absolute(image, response.finalUri).toString(),
      year: year,
      rating: rating,
      description: description,
      genres: genres,
    );
    return CinemaDetails(
      work: updatedWork,
      title: title,
      description: description,
      backgroundUrl: updatedWork.posterUrl,
      year: year,
      rating: rating,
      genres: genres,
      seasons: seasons,
    );
  }

  /// Ports the explicit link path used by re-3arabi's Akwam loadLinks():
  /// episode page -> download/watch page -> direct video candidates.
  /// This intentionally does not require an HTTP Range probe before handing
  /// an explicitly extracted link to the in-app player; many hosts reject Range
  /// requests while still accepting a normal playback request.
  Future<List<CinemaStreamSource>> _resolveCloudStreamAkwamLinks(
    Uri episodeUri,
  ) async {
    const maxSources = 12;
    final output = <CinemaStreamSource>[];
    final seen = <String>{};

    Uri? normalizeCandidate(String raw, Uri base) {
      var value = raw
          .trim()
          .replaceAll('&amp;', '&')
          .replaceAll(' ', '%20')
          .replaceAll(r'\/', '/');
      if (value.isEmpty || value == '#' || value.startsWith('javascript:')) {
        return null;
      }
      final parsed = Uri.tryParse(value);
      if (parsed == null) return null;
      final absoluteUri = (parsed.hasScheme ? parsed : base.resolveUri(parsed))
          .removeFragment();
      if ((absoluteUri.scheme != 'http' && absoluteUri.scheme != 'https') ||
          absoluteUri.host.isEmpty) {
        return null;
      }
      // Keep provider and watch/download-page requests on their original
      // scheme. The Akwam extension changes the scheme only for extracted
      // media links, not for the pages that must be fetched first.
      return absoluteUri;
    }

    int? qualityFrom(String value) {
      final match = RegExp(
        r'(?<!\d)(2160|1440|1080|720|576|480|360)(?:p)?\b',
        caseSensitive: false,
      ).firstMatch(value);
      return int.tryParse(match?.group(1) ?? '');
    }

    final diagnostics = <String>[];

    Future<void> addCandidate(
      String raw, {
      required Uri base,
      required String label,
      required String referer,
      int? quality,
    }) async {
      if (output.length >= maxSources) return;
      final target = normalizeCandidate(raw, base);
      if (target == null ||
          target == episodeUri ||
          !seen.add(target.toString())) {
        return;
      }

      // Match the Akwam extension's loadLinks() URL behavior: it rewrites
      // extracted HTTPS media URLs to HTTP. Keep the original HTTPS URL as a
      // fallback so Aram can retry it if the source rejects HTTP.
      // Do not Range-probe here: some signed servers reject Range but stream normally.
      final playbackTarget = target.scheme == 'https'
          ? target.replace(scheme: 'http')
          : target;
      final fallbackUrls = playbackTarget.toString() == target.toString()
          ? const <String>[]
          : <String>[target.toString()];
      final headers = <String, String>{
        HttpHeaders.userAgentHeader: _userAgent,
        HttpHeaders.refererHeader: referer,
        ...cookieHeader(target),
      };
      output.add(
        CinemaStreamSource(
          name: label,
          url: playbackTarget.toString(),
          format: formatFor(playbackTarget, ''),
          headers: headers,
          quality: quality,
          fallbackUrls: fallbackUrls,
          verified: false,
          verificationNote:
              'مطابقة لمسار إضافة Akwam: يُجرّب رابط HTTP أولًا ثم HTTPS تلقائيًا '
              'إذا فشل بدء التشغيل. لم يُجرَ فحص Range مسبق.',
        ),
      );
    }
    final episodeResponse = await fetch(
      episodeUri,
      userAgent: _userAgent,
      referer: _baseUri.toString(),
    ).timeout(const Duration(seconds: 10));
    final episodeDocument = html_parser.parse(episodeResponse.body);

    // First, mirror Akwam's download flow. It is kept before the watch flow,
    // which gives the player a direct-file candidate before weaker embed links.
    final downloadElements = episodeDocument.querySelectorAll(
      'a.link-download, a[href*="/download/"]',
    );
    for (final downloadElement in downloadElements) {
      if (output.length >= maxSources) break;
      final rawHref = downloadElement.attributes['href'] ?? '';
      if (rawHref.trim().isEmpty) continue;
      final downloadUri = normalizeCandidate(rawHref, episodeResponse.finalUri);
      if (downloadUri == null) continue;

      try {
        final downloadResponse = await fetch(
          downloadUri,
          userAgent: _userAgent,
          referer: episodeUri.toString(),
        ).timeout(const Duration(seconds: 8));
        final downloadDocument = html_parser.parse(downloadResponse.body);
        final sizeText =
            downloadElement.querySelector('span.font-size-14')?.text.trim() ?? '';
        final directElements = downloadDocument.querySelectorAll(
          'a[href*="downet.net"], a[href*=".mp4"], a.link-btn',
        );
        for (final directElement in directElements) {
          if (output.length >= maxSources) break;
          final rawUrl = directElement.attributes['href']?.trim() ?? '';
          if (rawUrl.isEmpty) continue;
          final anchorText = directElement.text.trim();
          final detail = sizeText.isNotEmpty
              ? 'تنزيل $sizeText'
              : (anchorText.isNotEmpty ? 'تنزيل $anchorText' : 'سيرفر تنزيل');
          await addCandidate(
            rawUrl,
            base: downloadResponse.finalUri,
            label: 'Akwam · $detail',
            referer: downloadUri.toString(),
            quality: qualityFrom('$sizeText $anchorText'),
          );
        }
      } catch (_) {
        // A failed download mirror must not prevent trying other mirrors or
        // the watch flow below.
      }
    }

    // Then mirror Akwam's watch flow. The Referer is the watch page itself,
    // not the generic provider homepage.
    final watchElements = episodeDocument.querySelectorAll(
      'a.link-show, a[href*="/watch/"]',
    );
    for (final watchElement in watchElements) {
      if (output.length >= maxSources) break;
      final rawHref = watchElement.attributes['href']?.trim() ?? '';
      if (rawHref.isEmpty) continue;
      final watchUri = normalizeCandidate(rawHref, episodeResponse.finalUri);
      if (watchUri == null) continue;

      try {
        final watchResponse = await fetch(
          watchUri,
          userAgent: _userAgent,
          referer: episodeUri.toString(),
        ).timeout(const Duration(seconds: 8));
        final watchDocument = html_parser.parse(watchResponse.body);
        final sourceElements = watchDocument.querySelectorAll(
          'source[src], video[src], source[data-src], video[data-src], '
          'source[data-url], video[data-url], source[data-hls], video[data-hls]',
        );
        for (final sourceElement in sourceElements) {
          if (output.length >= maxSources) break;
          final rawUrl = sourceElement.attributes['src'] ??
              sourceElement.attributes['data-src'] ??
              sourceElement.attributes['data-url'] ??
              sourceElement.attributes['data-hls'] ??
              '';
          if (rawUrl.trim().isEmpty) continue;
          final qualityText = sourceElement.attributes['size'] ??
              sourceElement.attributes['label'] ??
              '720p';
          await addCandidate(
            rawUrl,
            base: watchResponse.finalUri,
            label: 'Akwam · مشاهدة $qualityText',
            referer: watchUri.toString(),
            quality: qualityFrom(qualityText),
          );
        }
      } catch (_) {
        // Keep any direct download links already discovered.
      }
    }

    return output;
  }

  @override
  Future<List<CinemaStreamSource>> resolve(String mediaPageUrl) async {
    final start = Uri.tryParse(mediaPageUrl);
    if (start == null || (start.scheme != 'http' && start.scheme != 'https')) {
      throw const FormatException('رابط صفحة العمل غير صالح');
    }

    // Prefer the provider-specific extraction contract used by the working
    // CloudStream Akwam extension. The general HTML crawler remains fallback.
    try {
      final pluginCompatibleLinks = await _resolveCloudStreamAkwamLinks(start);
      if (pluginCompatibleLinks.isNotEmpty) return pluginCompatibleLinks;
    } catch (_) {
      // Fall through to the existing bounded crawler if this path is unavailable.
    }

    final resolutionDeadline = DateTime.now().add(const Duration(seconds: 28));
    const maxVisitedPages = 12;
    const maxPendingPages = 12;
    const maxSources = 6;
    const ignoredExternalDomains = <String>{
      'facebook.com',
      'fb.com',
      'fb.watch',
      'instagram.com',
      'tiktok.com',
      'twitter.com',
      'x.com',
      'telegram.me',
      't.me',
      'pinterest.com',
      'themoviedb.org',
      'imdb.com',
      'thetvdb.com',
      'wikipedia.org',
      'youtube.com',
      'youtu.be',
    };

    final output = <CinemaStreamSource>[];
    final diagnostics = <String>[];
    final seenMedia = <String>{};
    final visited = <String>{};
    final queued = <String>{};
    final pending = <({Uri uri, String referer, String label, int depth})>[];

    void enqueue(Uri uri, String referer, String label, int depth) {
      if (depth > 4 || pending.length >= maxPendingPages) return;
      if (uri.scheme != 'http' && uri.scheme != 'https') return;
      if (visited.contains(uri.toString()) || !queued.add(uri.toString()))
        return;
      pending.add((uri: uri, referer: referer, label: label, depth: depth));
    }

    bool isMedia(Uri uri) {
      final path = uri.path.toLowerCase();
      return path.endsWith('.m3u8') ||
          path.endsWith('.mpd') ||
          path.endsWith('.mp4') ||
          path.endsWith('.m4v') ||
          path.endsWith('.webm') ||
          path.endsWith('.mov') ||
          path.endsWith('.mkv') ||
          path.endsWith('.ts');
    }

    bool isPlayerPage(Uri uri) {
      final path = uri.path.toLowerCase();
      return RegExp(r'/(?:watch|embed|player|server|download)(?:/|$)')
          .hasMatch(path);
    }

    bool isIgnoredExternalHost(String host) {
      final normalized = host.toLowerCase().replaceFirst(RegExp(r'\.$'), '');
      return ignoredExternalDomains.any(
        (domain) => normalized == domain || normalized.endsWith('.' + domain),
      );
    }

    bool isSameProviderHost(Uri target, Uri current) {
      final targetHost = target.host.toLowerCase();
      final currentHost = current.host.toLowerCase();
      return targetHost == currentHost ||
          targetHost.endsWith('.' + currentHost) ||
          currentHost.endsWith('.' + targetHost);
    }

    bool shouldQueuePlayerPage(
      Uri target,
      Uri current, {
      required bool allowExternalPlayer,
    }) {
      if ((target.scheme != 'http' && target.scheme != 'https') ||
          target.host.isEmpty ||
          isIgnoredExternalHost(target.host)) {
        return false;
      }
      final sameProvider = isSameProviderHost(target, current);
      if (sameProvider) return isPlayerPage(target);
      // Cross-domain URLs are followed only when discovered in an explicit
      // iframe/player/server control, never merely because an anchor is external.
      return allowExternalPlayer;
    }

    final first = await fetch(
      start,
      userAgent: _userAgent,
      referer: _baseUri.toString(),
    ).timeout(const Duration(seconds: 10));
    enqueue(first.finalUri, _baseUri.toString(), 'Akwam', 0);

    var pageCount = 0;
    while (pending.isNotEmpty &&
        pageCount < maxVisitedPages &&
        output.length < maxSources &&
        DateTime.now().isBefore(resolutionDeadline)) {
      final item = pending.removeAt(0);
      if (!visited.add(item.uri.toString())) continue;
      pageCount++;

      CinemaHttpResponse response;
      try {
        response = item.depth == 0
            ? first
            : await fetch(
                item.uri,
                userAgent: _userAgent,
                referer: item.referer,
              ).timeout(const Duration(seconds: 8));
      } catch (error) {
        diagnostics.add(
          'تعذر جلب صفحة سيرفر ' +
              item.uri.host +
              ' (' +
              error.runtimeType.toString() +
              ')',
        );
        continue;
      }

      final document = html_parser.parse(response.body);
      final cookie =
          cookieHeader(response.finalUri)[HttpHeaders.cookieHeader] ?? '';

      Future<void> consider(
        String raw,
        String label, {
        int? quality,
        bool explicitMedia = false,
        bool allowExternalPlayer = false,
      }) async {
        if (output.length >= maxSources ||
            DateTime.now().isAfter(resolutionDeadline)) {
          return;
        }
        var value = raw
            .trim()
            .replaceFirst(RegExp(r'''[)'";,]+$'''), '')
            .replaceAll('&amp;', '&')
            .replaceAll(r'\/', '/')
            .replaceAll(r'\u0026', '&')
            .replaceAll(r'\\u0026', '&')
            .replaceAll('&quot;', '"')
            .replaceAll('&#038;', '&');
        if (value.isEmpty || value == '#' || value.startsWith('javascript:'))
          return;
        final target = absolute(value, response.finalUri).removeFragment();
        if (target == response.finalUri || isIgnoredExternalHost(target.host))
          return;

        if (isMedia(target) || explicitMedia) {
          final remaining = resolutionDeadline.difference(DateTime.now());
          if (remaining <= Duration.zero) return;
          try {
            await validateMedia(
              output,
              seenMedia,
              target,
              userAgent: _userAgent,
              referer: response.finalUri.toString(),
              name: label,
              cookie: cookie,
              quality: quality,
              explicitMedia: explicitMedia || isMedia(target),
              diagnostics: diagnostics,
            ).timeout(remaining);
          } on TimeoutException {
            diagnostics.add('انتهت المهلة الآمنة أثناء فحص رابط وسائط.');
          }
        } else if (shouldQueuePlayerPage(
          target,
          response.finalUri,
          allowExternalPlayer: allowExternalPlayer,
        )) {
          enqueue(target, response.finalUri.toString(), label, item.depth + 1);
        }
      }

      // Direct video tags and lazy-loaded sources.
      for (final element in document.querySelectorAll(
        'video[src], source[src], video[data-src], source[data-src], '
        'video[data-url], source[data-url], video[data-hls], source[data-hls]',
      )) {
        final raw =
            element.attributes['src'] ??
            element.attributes['data-src'] ??
            element.attributes['data-url'] ??
            element.attributes['data-hls'] ??
            '';
        final qualityText =
            element.attributes['label'] ?? element.attributes['size'] ?? '';
        await consider(
          raw,
          item.label +
              ' · ' +
              (qualityText.isEmpty ? 'مشغل مباشر' : qualityText),
          quality: int.tryParse(
            RegExp(r'\d{3,4}').firstMatch(qualityText)?.group(0) ?? '',
          ),
          explicitMedia: true,
        );
      }

      // Iframes and player/server data attributes.
      for (final element in document.querySelectorAll(
        'iframe[src], iframe[data-src], iframe[data-lazy-src], '
        '[data-url], [data-href], [data-link], [data-embed], [data-player], '
        '[data-video], [data-server], [data-src], [data-hls]',
      )) {
        final identity = '${element.id} ${element.className}'.toLowerCase();
        final playerContext =
            (element.localName ?? '').toLowerCase() == 'iframe' ||
            RegExp(
              r'(player|server|watch|embed|video|stream)',
              caseSensitive: false,
            ).hasMatch(identity) ||
            <String>[
              'data-embed',
              'data-player',
              'data-server',
              'data-hls',
            ].any(element.attributes.containsKey);
        if (!playerContext) continue;
        for (final key in <String>[
          'src',
          'data-src',
          'data-lazy-src',
          'data-url',
          'data-href',
          'data-link',
          'data-embed',
          'data-player',
          'data-video',
          'data-server',
          'data-hls',
        ]) {
          final raw = element.attributes[key];
          if (raw != null && raw.trim().isNotEmpty) {
            await consider(
              raw,
              item.label + ' · مشغل/سيرفر',
              allowExternalPlayer: playerContext,
            );
          }
        }
      }

      // Akwam's watch button can have href="#" and its real URL in onclick.
      for (final element in document.querySelectorAll(
        'a[href], button[onclick], [role="button"][onclick], '
        '.link-show, .server, .server-item, .watch, .watch-server',
      )) {
        final textLabel = element.text.trim();
        final classes = element.className.toLowerCase();
        final looksLikeServer =
            classes.contains('link-show') ||
            classes.contains('server') ||
            classes.contains('watch') ||
            classes.contains('player') ||
            classes.contains('embed') ||
            classes.contains('stream') ||
            textLabel.contains('مشاهدة') ||
            textLabel.toLowerCase().contains('watch') ||
            RegExp(r'\b(360|480|720|1080|2160)p?\b').hasMatch(textLabel);

        final href = element.attributes['href'] ?? '';
        final hrefTarget = href.isEmpty
            ? null
            : absolute(href, response.finalUri).removeFragment();
        if (href.isNotEmpty &&
            href != '#' &&
            (looksLikeServer ||
                (hrefTarget != null &&
                    shouldQueuePlayerPage(
                      hrefTarget,
                      response.finalUri,
                      allowExternalPlayer: false,
                    )))) {
          await consider(
            href,
            item.label + ' · ' + (textLabel.isEmpty ? 'رابط سيرفر' : textLabel),
            allowExternalPlayer: looksLikeServer,
          );
        }

        final onclick = element.attributes['onclick'] ?? '';
        final onclickLooksLikePlayer = RegExp(
          r'(server|player|stream|embed|video)',
          caseSensitive: false,
        ).hasMatch(onclick);
        if (looksLikeServer || onclickLooksLikePlayer) {
          for (final key in <String>[
            'data-url',
            'data-href',
            'data-link',
            'data-embed',
            'data-player',
            'data-server',
            'data-src',
          ]) {
            final raw = element.attributes[key] ?? '';
            if (raw.isNotEmpty) {
              await consider(
                raw,
                item.label +
                    ' · ' +
                    (textLabel.isEmpty ? 'اختيار سيرفر' : textLabel),
                allowExternalPlayer: true,
              );
            }
          }
          final pattern = RegExp(
            r'''(?:https?:\/\/|\/)[A-Za-z0-9._~:/?#\[\]@!$&()*+,;=%-]+''',
          );
          for (final match in pattern.allMatches(onclick)) {
            await consider(
              match.group(0) ?? '',
              item.label + ' · onclick',
              allowExternalPlayer: true,
            );
          }
        }
      }

      // Player configuration URLs embedded in inline scripts, including
      // escaped URLs and common base64 atob()/data-config payloads.
      for (final script in document.querySelectorAll('script')) {
        final source = script.text
            .replaceAll(r'\/', '/')
            .replaceAll(r'\u0026', '&')
            .replaceAll(r'\\u0026', '&')
            .replaceAll('&amp;', '&');
        final pattern = RegExp(
          r'''(?:https?:\/\/|\/)[A-Za-z0-9._~:/?#\[\]@!$&()*+,;=%-]+''',
          caseSensitive: false,
        );
        for (final match in pattern.allMatches(source)) {
          final raw = match.group(0) ?? '';
          final target = absolute(raw, response.finalUri);
          if (isMedia(target) || isPlayerPage(target)) {
            await consider(
              raw,
              item.label + ' · إعدادات المشغل',
              allowExternalPlayer: isPlayerPage(target),
            );
          }
        }

        final encoded = RegExp(
          r'''(?:atob\s*\(\s*['"]|data-config\s*=\s*['"])([A-Za-z0-9+/=_-]{24,})''',
        );
        for (final match in encoded.allMatches(source)) {
          try {
            final decoded = utf8.decode(
              base64.decode(base64Url.normalize(match.group(1) ?? '')),
              allowMalformed: true,
            );
            for (final urlMatch in pattern.allMatches(decoded)) {
              final raw = urlMatch.group(0) ?? '';
              final target = absolute(raw, response.finalUri);
              if (isMedia(target) || isPlayerPage(target)) {
                await consider(
                  raw,
                  item.label + ' · إعدادات مشغل مشفرة',
                  allowExternalPlayer: isPlayerPage(target),
                );
              }
            }
          } catch (_) {
            // Ignore unrelated encoded script data.
          }
        }
      }
    }

    if (DateTime.now().isAfter(resolutionDeadline)) {
      diagnostics.add('أوقف محرك السينما البحث بعد انتهاء المهلة الآمنة.');
    }
    if (output.isEmpty) {
      throw CinemaResolutionException(
        'لم يعثر محرك السينما على رابط يمكن تأكيده أو تجربته داخل المشغل.',
        diagnostics.isEmpty
            ? const <String>[
                'لم يعرض HTML رابط وسائط مباشرًا أو صفحة سيرفر قابلة للتتبع.',
              ]
            : diagnostics,
      );
    }
    return output;
  }
}

class CinemaDimaToonConnector extends _CinemaConnectorBase
    with _CinemaCatalogOperations
    implements CinemaCatalogConnector {
  CinemaDimaToonConnector({super.transport});
  static final CinemaDimaToonConnector instance = CinemaDimaToonConnector();
  static const String _userAgent =
      'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';
  final Uri _baseUri = Uri.parse('https://www.dima-toon.com/');

  @override
  String get id => 'dima-toon';
  @override
  String get name => 'Dima Toon';
  @override
  bool supports(CinemaCategory category) => category == CinemaCategory.cartoon;

  CinemaWork? _parseCard(dom.Element card, Uri base) {
    final anchor =
        card.querySelector('a.eael-grid-post-link') ??
        card.querySelector('a[href]');
    final altTitle = card.querySelector('p, .episode-title')?.text.trim() ?? '';
    final title = anchor?.text.trim().isNotEmpty == true
        ? anchor!.text.trim()
        : altTitle;
    final raw = anchor?.attributes['href'] ?? '';
    if (title.isEmpty || raw.isEmpty) return null;
    final uri = absolute(raw, base).removeFragment();
    final image = poster(card, base);
    return CinemaWork(
      title: title,
      url: uri.toString(),
      category: CinemaCategory.cartoon,
      providerId: id,
      posterUrl: image.isEmpty ? null : image,
    );
  }

  @override
  Future<List<CinemaWork>> browse(
    CinemaCategory category, {
    int page = 1,
  }) async {
    if (!supports(category) || page != 1) return const <CinemaWork>[];
    final response = await fetch(
      _baseUri,
      userAgent: _userAgent,
      referer: _baseUri.toString(),
    );
    final document = html_parser.parse(response.body);
    final output = <CinemaWork>[];
    final seen = <String>{};
    for (final card in document.querySelectorAll(
      '#cartoon-list div.cartoon-item, #cartoon-episodes-container div.episode-card',
    )) {
      final work = _parseCard(card, response.finalUri);
      if (work != null && seen.add(work.url)) output.add(work);
    }
    return output;
  }

  @override
  Future<List<CinemaWork>> search(
    String query,
    CinemaCategory category, {
    int page = 1,
  }) async {
    final term = query.trim();
    if (!supports(category) || term.isEmpty || page != 1)
      return const <CinemaWork>[];
    final uri = _baseUri.replace(queryParameters: <String, String>{'s': term});
    final response = await fetch(
      uri,
      userAgent: _userAgent,
      referer: _baseUri.toString(),
      extraHeaders: const <String, String>{
        'X-Requested-With': 'XMLHttpRequest',
      },
    );
    final document = html_parser.parse(response.body);
    final output = <CinemaWork>[];
    final seen = <String>{};
    for (final card in document.querySelectorAll('article.eael-grid-post')) {
      final work = _parseCard(card, response.finalUri);
      if (work != null && seen.add(work.url)) output.add(work);
    }
    return output;
  }

  @override
  Future<CinemaDetails> details(CinemaWork work) async {
    final uri = Uri.parse(work.url);
    final response = await fetch(
      uri,
      userAgent: _userAgent,
      referer: _baseUri.toString(),
    );
    final document = html_parser.parse(response.body);
    final isEpisode = uri.path.contains('/cartoon-episode/');
    final title = isEpisode
        ? (document.querySelector('h1.xpro-post-title')?.text.trim() ??
              document.querySelector('title')?.text.split('|').first.trim() ??
              work.title)
        : (document.querySelector('h1.anime-title')?.text.trim() ?? work.title);
    final posterUrl = isEpisode
        ? document
              .querySelector('div.elementor-element-e7ee95b img')
              ?.attributes['src']
        : document.querySelector('div.cartoon-image img')?.attributes['src'];
    final description = isEpisode
        ? document
                  .querySelector('div.elementor-element-024e1d8')
                  ?.text
                  .trim() ??
              ''
        : document.querySelector('div.brief-story p')?.text.trim() ?? '';
    final episodes = <CinemaEpisode>[];
    if (!isEpisode) {
      for (final anchor in document.querySelectorAll(
        'div.episodes-grid div.episode-box a',
      )) {
        final raw = anchor.attributes['href'] ?? '';
        final episodeTitle = anchor.text.trim();
        if (raw.isEmpty || episodeTitle.isEmpty) continue;
        episodes.add(
          CinemaEpisode(
            title: episodeTitle,
            url: absolute(raw, response.finalUri).toString(),
            number: episodeNumber(episodeTitle),
            season: 1,
          ),
        );
      }
      episodes.sort((a, b) => (a.number ?? 9999).compareTo(b.number ?? 9999));
    }
    final resolvedPoster = posterUrl == null || posterUrl.trim().isEmpty
        ? work.posterUrl
        : absolute(posterUrl, response.finalUri).toString();
    final updatedWork = CinemaWork(
      title: title,
      url: work.url,
      category: CinemaCategory.cartoon,
      providerId: id,
      posterUrl: resolvedPoster,
      description: description,
    );
    return CinemaDetails(
      work: updatedWork,
      title: title,
      description: description,
      backgroundUrl: resolvedPoster,
      seasons: episodes.isEmpty
          ? const <CinemaSeason>[]
          : <CinemaSeason>[
              CinemaSeason(number: 1, title: 'الحلقات', episodes: episodes),
            ],
    );
  }

  @override
  Future<List<CinemaStreamSource>> resolve(String mediaPageUrl) async {
    final uri = Uri.tryParse(mediaPageUrl);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      throw const FormatException('رابط الحلقة غير صالح');
    }
    final response = await fetch(
      uri,
      userAgent: _userAgent,
      referer: _baseUri.toString(),
    );
    final document = html_parser.parse(response.body);
    final raw =
        document
            .querySelector('video.easy-video-player > source')
            ?.attributes['src']
            ?.trim() ??
        '';
    if (raw.isEmpty) {
      throw const CinemaResolutionException(
        'لم يعثر محلل Dima Toon على video/source في صفحة الحلقة.',
      );
    }
    final target = absolute(raw, response.finalUri);
    if (!target.path.toLowerCase().endsWith('.mp4') &&
        !target.path.toLowerCase().endsWith('.m3u8')) {
      return const <CinemaStreamSource>[];
    }
    final output = <CinemaStreamSource>[];
    await validateMedia(
      output,
      <String>{},
      target,
      userAgent: _userAgent,
      referer: _baseUri.toString(),
      name: 'Dima Toon',
      cookie: cookieHeader(response.finalUri)[HttpHeaders.cookieHeader] ?? '',
      explicitMedia: true,
    );
    if (output.isEmpty) {
      throw const CinemaResolutionException(
        'رفض فحص رابط Dima Toon الصفحة أو تعذر تأكيد نوع الوسائط.',
      );
    }
    return output;
  }
}

class CinemaCatalogConnectors {
  static final List<CinemaCatalogConnector> all = <CinemaCatalogConnector>[
    CinemaAkwamConnector.instance,
    CinemaDimaToonConnector.instance,
  ];

  static CinemaCatalogConnector? forWork(CinemaWork work) {
    for (final connector in all) {
      if (connector.id == work.providerId) return connector;
    }
    return null;
  }

  static List<CinemaCatalogConnector> forCategory(CinemaCategory category) =>
      all.where((connector) => connector.supports(category)).toList();
}
