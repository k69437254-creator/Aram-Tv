import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:hive_flutter/hive_flutter.dart';

class YacineTvException implements Exception {
  const YacineTvException(this.message);
  final String message;

  @override
  String toString() => message;
}

class YacineCategory {
  const YacineCategory({required this.id, required this.name, this.logoUrl});
  final String id;
  final String name;
  final String? logoUrl;
}

class YacineChannel {
  const YacineChannel({required this.id, required this.name, this.logoUrl});
  final String id;
  final String name;
  final String? logoUrl;
}

class YacineStream {
  const YacineStream({
    required this.url,
    required this.name,
    this.headers = const <String, String>{},
  });

  final String url;
  final String name;
  final Map<String, String> headers;
}

/// Flutter port of the public YacineTV CloudStream provider's API discovery
/// flow: cached endpoint -> fallback endpoint -> Firebase Remote Config.
/// Responses may be plain JSON or the provider's Base64/XOR JSON envelope.
/// All stream headers supplied by the service are retained for playback.
class YacineTvService {
  static const String _firebaseProjectId = 'ycntv-7a08e';
  static const String _firebaseProjectNumber = '692330584196';
  static const String _firebaseAppId =
      '1:692330584196:android:68ea9f0c920aa17904cad1';
  static const String _firebaseApiKey =
      'AIzaSyDRKL14PPiXzk7qNUNLgV2IsjasxNpWLeU';
  static const String _androidPackage = 'ver3.ycntivi.off';
  static const String _androidCert = 'E404353443FB03A54702D53E2C7563D791D92559';
  static const String _firebaseClientHeader =
      'H4sIAAAAAAAA_6tWykhNLCpJSk0sKVayio7VUSpLLSrOzM9TslIyUqoFAFyivEQfAAAA';
  static const String _savedDomainKey = 'YACINE_SAVED_DOMAIN_URL';
  static const String _savedEtagKey = 'YACINE_REMOTE_CONFIG_ETAG';
  static const String _defaultApiUrl = 'https://def11.ycnapi.com/api';
  static const String _fallbackApiUrl = 'https://deft.yacinelive.com/api';
  static const String _baseKey = 'c!xZj+N9&G@Ev@vw';
  static const String _androidUserAgent =
      'Dalvik/2.1.0 (Linux; U; Android 16; RMX5061 Build/BP2A.250605.015)';
  static const String _streamUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/150.0.0.0 Safari/537.36';
  // Use the valid upstream fallback Referer origin for sources without one.
  static const String _defaultStreamReferer = 'http://yacinneeee.live';
  static const int _maxResponseBytes = 8 * 1024 * 1024;
  static const String _connectionError =
      'تعذّر الوصول إلى مصدر القنوات الحالي أو اكتشاف عنوان بديل. '
      'تحقق من الإنترنت ثم اضغط إعادة المحاولة.';

  static String _cachedApiUrl = _defaultApiUrl;
  static String? _cachedEtag;
  static String? _cachedFid;
  static String? _cachedToken;

  Future<List<YacineCategory>> fetchCategories() async {
    final data = await _fetchYacine('categories');
    return data
        .map(
          (item) => YacineCategory(
            id: _string(item['id']),
            name: _string(item['name'], fallback: 'قسم بدون اسم'),
            logoUrl: _validOptionalUrl(item['logo']),
          ),
        )
        .where((item) => item.id.isNotEmpty)
        .toList(growable: false);
  }

  Future<List<YacineChannel>> fetchChannels(String categoryId) async {
    final safeId = Uri.encodeComponent(categoryId.trim());
    final data = await _fetchYacine('categories/$safeId/channels');
    return data
        .map(
          (item) => YacineChannel(
            id: _string(item['id']),
            name: _string(item['name'], fallback: 'قناة بدون اسم'),
            logoUrl: _validOptionalUrl(item['logo']),
          ),
        )
        .where((item) => item.id.isNotEmpty)
        .toList(growable: false);
  }

  Future<List<YacineStream>> fetchStreams(String channelId) async {
    final safeId = Uri.encodeComponent(channelId.trim());
    final data = await _fetchChannelStreams(safeId);
    final result = <YacineStream>[];
    final seen = <String>{};

    for (var index = 0; index < data.length; index++) {
      final item = data[index];
      final rawUrl = _string(item['url'])
          .replaceAll('www.elahmad.coo', 'www.elahmad.com');
      final uri = Uri.tryParse(rawUrl);
      if (uri == null || !(uri.isScheme('https') || uri.isScheme('http'))) {
        continue;
      }
      if (!seen.add(uri.toString())) continue;

      final headers = normalizeStreamHeaders(item['headers']);
      final referer = _headerValue(headers, 'referer') ?? _defaultStreamReferer;
      final userAgent = _headerValue(headers, 'user-agent') ?? _streamUserAgent;
      final resolvedUrl = await _resolveKnownRedirect(
        uri.toString(),
        referer: referer,
        userAgent: userAgent,
      );

      result.add(
        YacineStream(
          url: resolvedUrl,
          name: _string(item['name'], fallback: 'السيرفر ${index + 1}'),
          headers: Map<String, String>.unmodifiable(headers),
        ),
      );
    }
    return result;
  }

  /// Force endpoint refresh from Firebase Remote Config. The channel UI calls this
  /// without requiring the user to find or paste an API/M3U address.
  Future<void> refreshApiEndpoint() async {
    await _syncDynamicApiUrl();
  }

  /// Canonicalize headers from the live API and preserve the upstream fallback
  /// Referer. The fallback matters both when resolving redirects and in playback.
  static Map<String, String> normalizeStreamHeaders(dynamic rawHeaders) {
    final headers = <String, String>{};
    if (rawHeaders is Map) {
      for (final entry in rawHeaders.entries) {
        final key = entry.key.toString().trim();
        final value = entry.value;
        if (key.isEmpty || value is! String || value.trim().isEmpty) continue;
        if (key.contains('\n') ||
            key.contains('\r') ||
            value.contains('\n') ||
            value.contains('\r')) {
          continue;
        }
        headers[key] = value.trim();
      }
    }

    final userAgent = _headerValue(headers, 'user-agent') ?? _streamUserAgent;
    final referer =
        _headerValue(headers, 'referer') ??
        _headerValue(headers, 'referrer') ??
        _defaultStreamReferer;
    headers.removeWhere((key, _) {
      final lower = key.toLowerCase();
      return lower == 'user-agent' || lower == 'referer' || lower == 'referrer';
    });
    headers['User-Agent'] = userAgent;
    headers['Referer'] = referer;
    return headers;
  }

  /// Match the upstream Yacine provider's stream-list request order:
  /// saved endpoint over HTTP, main endpoint over HTTP, then HTTPS fallback.
  /// Catalog endpoints continue to use HTTPS through _fetchYacine.
  /// Try HTTP first as the upstream provider does, but also try HTTPS for
  /// each known endpoint. Some current hosts no longer accept cleartext HTTP.
  Future<List<Map<String, dynamic>>> _fetchChannelStreams(
    String channelId,
  ) async {
    final savedUrl = await _getSavedApiUrl();
    final initialBases = <String>{savedUrl, _defaultApiUrl, _fallbackApiUrl};
    final initialEndpoints = <String>{};

    // Preserve the upstream HTTP-first order while retaining HTTPS retries.
    for (final base in initialBases) {
      final uri = Uri.tryParse(base.trim());
      if (uri == null || !uri.hasAuthority) continue;
      if (uri.isScheme('https')) {
        initialEndpoints.add(uri.replace(scheme: 'http').toString());
        initialEndpoints.add(uri.toString());
      } else if (uri.isScheme('http')) {
        initialEndpoints.add(uri.toString());
        initialEndpoints.add(uri.replace(scheme: 'https').toString());
      }
    }

    for (final baseUrl in initialEndpoints) {
      final data = await _executeYacineRequest(baseUrl, 'channel/$channelId');
      if (data != null) {
        await _saveApiUrl(
          baseUrl.replaceFirst(
            RegExp(r'^http://', caseSensitive: false),
            'https://',
          ),
        );
        return data;
      }
    }

    final dynamicUrl = await _syncDynamicApiUrl();
    final dynamicUri = Uri.tryParse(dynamicUrl.trim());
    if (dynamicUri != null && dynamicUri.hasAuthority) {
      final dynamicCandidates = <String>[
        if (dynamicUri.isScheme('https'))
          dynamicUri.replace(scheme: 'http').toString(),
        dynamicUri.toString(),
        if (dynamicUri.isScheme('http'))
          dynamicUri.replace(scheme: 'https').toString(),
      ];
      for (final baseUrl in dynamicCandidates.toSet()) {
        if (initialEndpoints.contains(baseUrl)) continue;
        final data = await _executeYacineRequest(baseUrl, 'channel/$channelId');
        if (data != null) {
          await _saveApiUrl(
            baseUrl.replaceFirst(
              RegExp(r'^http://', caseSensitive: false),
              'https://',
            ),
          );
          return data;
        }
      }
    }

    throw const YacineTvException(_connectionError);
  }

  Future<List<Map<String, dynamic>>> _fetchYacine(String path) async {
    final savedUrl = await _getSavedApiUrl();
    final initial = <String>{savedUrl, _fallbackApiUrl};
    for (final base in initial) {
      final data = await _executeYacineRequest(base, path);
      if (data != null) {
        await _saveApiUrl(base);
        return data;
      }
    }

    final dynamicUrl = await _syncDynamicApiUrl();
    if (dynamicUrl.isNotEmpty && !initial.contains(dynamicUrl)) {
      final data = await _executeYacineRequest(dynamicUrl, path);
      if (data != null) {
        await _saveApiUrl(dynamicUrl);
        return data;
      }
    }
    throw const YacineTvException(_connectionError);
  }

  Future<List<Map<String, dynamic>>?> _executeYacineRequest(
    String baseUrl,
    String path,
  ) async {
    final base = Uri.tryParse(baseUrl.trim());
    if (base == null ||
        !base.hasAuthority ||
        !(base.isScheme('https') || base.isScheme('http'))) {
      return null;
    }
    final cleanPath =
        '${base.path.replaceAll(RegExp(r'/+$'), '')}/'
        '${path.replaceFirst(RegExp(r'^/+'), '')}';
    final uri = base.replace(path: cleanPath);
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12)
      ..idleTimeout = const Duration(seconds: 10);
    try {
      final request = await client
          .getUrl(uri)
          .timeout(const Duration(seconds: 15));
      request.headers.set(HttpHeaders.userAgentHeader, 'okhttp/4.12.0');
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close().timeout(
        const Duration(seconds: 18),
      );
      if (response.statusCode != HttpStatus.ok) return null;
      final body = await _readResponse(response, client, _maxResponseBytes);
      final payload = decodeApiPayload(body, response.headers.value('t') ?? '');
      if (payload is! Map) return null;
      final rawData = payload['data'];
      if (rawData is! List) return null;
      return rawData
          .whereType<Map>()
          .map((value) => Map<String, dynamic>.from(value))
          .toList(growable: false);
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<String> _syncDynamicApiUrl() async {
    var fid = _cachedFid;
    var token = _cachedToken;
    if (fid == null || fid.isEmpty || token == null || token.isEmpty) {
      fid = _generateFid();
      token = await _getFirebaseToken(fid);
      if (token != null && token.isNotEmpty) {
        _cachedFid = fid;
        _cachedToken = token;
      }
    }
    if (token == null || token.isEmpty || fid == null || fid.isEmpty) {
      return _getSavedApiUrl();
    }

    final utc = DateTime.now().toUtc();
    final now =
        '${utc.year.toString().padLeft(4, '0')}-'
        '${utc.month.toString().padLeft(2, '0')}-'
        '${utc.day.toString().padLeft(2, '0')}T'
        '${utc.hour.toString().padLeft(2, '0')}:'
        '${utc.minute.toString().padLeft(2, '0')}:'
        '${utc.second.toString().padLeft(2, '0')}.'
        '${utc.millisecond.toString().padLeft(3, '0')}Z';
    final payload = <String, dynamic>{
      'appVersion': '3.1',
      'firstOpenTime': now,
      'timeZone': 'Asia/Baghdad',
      'appInstanceIdToken': token,
      'languageCode': 'ar-IQ',
      'appBuild': '4',
      'appInstanceId': fid,
      'countryCode': 'IQ',
      'analyticsUserProperties': <String, dynamic>{},
      'appId': _firebaseAppId,
      'platformVersion': '36',
      'sdkVersion': '22.0.0',
      'packageName': _androidPackage,
    };
    final url = Uri.parse(
      'https://firebaseremoteconfig.googleapis.com/v1/projects/'
      '$_firebaseProjectNumber/namespaces/firebase:fetch',
    );
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12)
      ..idleTimeout = const Duration(seconds: 10);
    try {
      final request = await client
          .postUrl(url)
          .timeout(const Duration(seconds: 15));
      request.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      request.headers.set('X-Goog-Api-Key', _firebaseApiKey);
      request.headers.set('X-Android-Package', _androidPackage);
      request.headers.set('X-Android-Cert', _androidCert);
      request.headers.set('X-Goog-Firebase-Installations-Auth', token);
      request.headers.set('X-Firebase-RC-Fetch-Type', 'BASE/1');
      request.headers.set(HttpHeaders.userAgentHeader, _androidUserAgent);
      if (_cachedEtag != null && _cachedEtag!.isNotEmpty) {
        request.headers.set(HttpHeaders.ifNoneMatchHeader, _cachedEtag!);
      }
      request.add(utf8.encode(jsonEncode(payload)));
      final response = await request.close().timeout(
        const Duration(seconds: 18),
      );
      final responseEtag = response.headers.value(HttpHeaders.etagHeader);
      if (responseEtag != null && responseEtag.isNotEmpty)
        _cachedEtag = responseEtag;
      final body = await _readResponse(response, client, _maxResponseBytes);
      if (response.statusCode == HttpStatus.notModified)
        return _getSavedApiUrl();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return _getSavedApiUrl();
      }
      dynamic decoded;
      try {
        decoded = jsonDecode(body);
      } catch (_) {
        return _getSavedApiUrl();
      }
      if (decoded is Map && decoded['state'] == 'UPDATE') {
        final entries = decoded['entries'];
        final domain = entries is Map
            ? entries['defaults']?.toString().trim()
            : null;
        if (domain != null && domain.isNotEmpty) {
          final dynamicUrl = _normaliseRemoteDomain(domain);
          if (dynamicUrl != null) {
            await _saveApiUrl(dynamicUrl);
            return dynamicUrl;
          }
        }
      }
      return _getSavedApiUrl();
    } catch (_) {
      return _getSavedApiUrl();
    } finally {
      client.close(force: true);
    }
  }

  Future<String?> _getFirebaseToken(String fid) async {
    final url = Uri.parse(
      'https://firebaseinstallations.googleapis.com/v1/projects/'
      '$_firebaseProjectId/installations',
    );
    final body = jsonEncode({
      'fid': fid,
      'appId': _firebaseAppId,
      'authVersion': 'FIS_v2',
      'sdkVersion': 'a:18.0.0',
    });
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12)
      ..idleTimeout = const Duration(seconds: 10);
    try {
      final request = await client
          .postUrl(url)
          .timeout(const Duration(seconds: 15));
      request.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      request.headers.set('X-Android-Package', _androidPackage);
      request.headers.set('X-Android-Cert', _androidCert);
      request.headers.set('x-goog-api-key', _firebaseApiKey);
      request.headers.set('x-firebase-client', _firebaseClientHeader);
      request.headers.set(HttpHeaders.userAgentHeader, _androidUserAgent);
      request.add(utf8.encode(body));
      final response = await request.close().timeout(
        const Duration(seconds: 18),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) return null;
      final text = await _readResponse(response, client, 1024 * 1024);
      final decoded = jsonDecode(text);
      if (decoded is! Map) return null;
      final authToken = decoded['authToken'];
      if (authToken is! Map) return null;
      final value = authToken['token'];
      return value is String && value.isNotEmpty ? value : null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<String> _getSavedApiUrl() async {
    try {
      final value = Hive.box<dynamic>('app_settings').get(_savedDomainKey);
      if (value is String && value.trim().isNotEmpty) {
        _cachedApiUrl = value.trim();
      }
    } catch (_) {
      // Tests or early startup may run before app_settings is open.
    }
    return _cachedApiUrl;
  }

  Future<void> _saveApiUrl(String url) async {
    _cachedApiUrl = url;
    try {
      await Hive.box<dynamic>('app_settings').put(_savedDomainKey, url);
      if (_cachedEtag != null) {
        await Hive.box<dynamic>('app_settings').put(_savedEtagKey, _cachedEtag);
      }
    } catch (_) {
      // In-memory endpoint remains usable when persistence is unavailable.
    }
  }

  String _generateFid() {
    final random = Random.secure();
    final bytes = List<int>.generate(17, (_) => random.nextInt(256));
    bytes[0] = (bytes[0] & 0x0f) | 0x70;
    final encoded = base64Url.encode(bytes).replaceAll('=', '');
    return encoded.length > 22 ? encoded.substring(0, 22) : encoded;
  }

  static dynamic decodeApiPayload(String body, [String tHeader = '']) {
    final trimmed = body.trim();
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      return jsonDecode(trimmed);
    }
    var encoded = trimmed.replaceAll(RegExp(r'\s+'), '');
    encoded = encoded.replaceAll('-', '+').replaceAll('_', '/');
    while (encoded.length % 4 != 0) {
      encoded += '=';
    }
    final encrypted = base64.decode(encoded);
    final key = utf8.encode('$_baseKey$tHeader');
    if (key.isEmpty) throw const FormatException('Missing response key.');
    final plainBytes = List<int>.generate(
      encrypted.length,
      (index) => (encrypted[index] ^ key[index % key.length]) & 0xff,
      growable: false,
    );
    final plainText = utf8.decode(plainBytes, allowMalformed: true).trim();
    if (!(plainText.startsWith('{') || plainText.startsWith('['))) {
      throw const FormatException('تعذّر فك استجابة مصدر القنوات.');
    }
    return jsonDecode(plainText);
  }

  static String stableChannelId(String sourceValue) {
    var hash = 0x811c9dc5;
    for (final unit in sourceValue.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return 'yacine_${hash.toRadixString(16).padLeft(8, '0')}';
  }

  Future<String> _resolveKnownRedirect(
    String rawUrl, {
    required String referer,
    required String userAgent,
  }) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || !uri.host.contains('varie-redirect.com')) return rawUrl;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8)
      ..idleTimeout = const Duration(seconds: 8);
    try {
      final request = await client
          .getUrl(uri)
          .timeout(const Duration(seconds: 8));
      request.followRedirects = false;
      request.headers.set(HttpHeaders.userAgentHeader, userAgent);
      request.headers.set(HttpHeaders.acceptHeader, '*/*');
      request.headers.set(HttpHeaders.refererHeader, referer);
      // Match the upstream resolver's browser-like navigation headers. Some
      // redirect endpoints reject a bare HTTP client even with a valid URL.
      request.headers.set(
        'sec-ch-ua',
        '"Chromium";v="91", " Not;A Brand";v="99"',
      );
      request.headers.set('sec-ch-ua-mobile', '?0');
      request.headers.set('sec-fetch-mode', 'navigate');
      request.headers.set('sec-fetch-user', '?1');
      request.headers.set('sec-fetch-dest', 'video');
      request.persistentConnection = false;
      final response = await request.close().timeout(
        const Duration(seconds: 8),
      );
      final location = response.headers.value(HttpHeaders.locationHeader);
      if (location == null || location.trim().isEmpty) return rawUrl;
      final resolved = uri.resolve(location.trim());
      return resolved.isScheme('https') || resolved.isScheme('http')
          ? resolved.toString()
          : rawUrl;
    } catch (_) {
      return rawUrl;
    } finally {
      client.close(force: true);
    }
  }

  static String? _normaliseRemoteDomain(String value) {
    var clean = value.trim();
    if (clean.isEmpty) return null;
    if (!clean.startsWith('http://') && !clean.startsWith('https://')) {
      clean = 'https://$clean';
    }
    final uri = Uri.tryParse(clean);
    if (uri == null ||
        !uri.hasAuthority ||
        !(uri.isScheme('https') || uri.isScheme('http'))) {
      return null;
    }
    var path = uri.path.replaceAll(RegExp(r'/+$'), '');
    if (!path.endsWith('/api')) path = '$path/api';
    return uri.replace(path: path, query: null, fragment: null).toString();
  }

  static String? _headerValue(Map<String, String> headers, String wanted) {
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == wanted) return entry.value;
    }
    return null;
  }

  static String _string(dynamic value, {String fallback = ''}) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? fallback : text;
  }

  static String? _validOptionalUrl(dynamic value) {
    final raw = _string(value);
    if (raw.isEmpty) return null;
    final uri = Uri.tryParse(raw);
    if (uri == null || !(uri.isScheme('https') || uri.isScheme('http')))
      return null;
    return uri.toString();
  }

  static Future<String> _readResponse(
    HttpClientResponse response,
    HttpClient client,
    int maxBytes,
  ) async {
    final bytes = <int>[];
    await for (final chunk in response.timeout(const Duration(seconds: 20))) {
      if (bytes.length + chunk.length > maxBytes) {
        client.close(force: true);
        throw const FormatException(
          'Response exceeded the configured size limit.',
        );
      }
      bytes.addAll(chunk);
    }
    return utf8.decode(bytes, allowMalformed: true);
  }
}
