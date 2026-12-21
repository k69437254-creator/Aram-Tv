import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:html/parser.dart' as html_parser;

/// Best-effort Flutter port of the public match-page flow in
/// https://github.com/Abodabodd/re-3arabi/tree/main/Syria-live .
/// It does not decrypt DRM: it only accepts ordinary public HLS/MP4 media URLs
/// exposed by a match page or its public player pages. External stream rights
/// remain with the respective broadcasters and hosts.
class SyriaLiveMatch {
  const SyriaLiveMatch({
    required this.id,
    required this.title,
    required this.url,
    required this.day,
    required this.status,
    this.posterUrl,
    this.timeText = '',
  });

  final String id;
  final String title;
  final String url;
  final String day;
  final String status;
  final String? posterUrl;
  final String timeText;
}

class SyriaLiveStream {
  const SyriaLiveStream({
    required this.name,
    required this.url,
    this.headers = const <String, String>{},
    this.forceHls = false,
  });

  final String name;
  final String url;
  final Map<String, String> headers;
  final bool forceHls;
}

class SyriaLiveException implements Exception {
  const SyriaLiveException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// HTTP page value used by the source resolver and its deterministic tests.
class SyriaLiveFetchedPage {
  const SyriaLiveFetchedPage({required this.body, required this.url});
  final String body;
  final String url;
}

typedef SyriaLivePageFetcher = Future<SyriaLiveFetchedPage?> Function(
  String url, {
  required String referer,
});

/// تحقق فعلي من رابط بث مستخرج قبل عرضه: لا روابط تالفة في Flash.
typedef SyriaLiveStreamVerifier = Future<bool> Function(
  String url, {
  required Map<String, String> headers,
});

class SyriaLiveService {
  SyriaLiveService({
    SyriaLivePageFetcher? pageFetcher,
    SyriaLiveStreamVerifier? streamVerifier,
  })  : _pageFetcher = pageFetcher,
        _streamVerifier = streamVerifier ?? _probeStream;

  final SyriaLivePageFetcher? _pageFetcher;
  final SyriaLiveStreamVerifier _streamVerifier;

  static const List<String> _roots = <String>['https://getkoora.quest'];
  static const List<String> _sourceCodeUrls = <String>[
    'https://raw.githubusercontent.com/Abodabodd/re-3arabi/main/Syria-live/src/main/kotlin/com/syria/syria.kt',
    'https://raw.githubusercontent.com/Abodabodd/re-3arabi/refs/heads/main/Syria-live/src/main/kotlin/com/syria/syria.kt',
  ];
  static const String _userAgent =
      'Mozilla/5.0 (Linux; Android 13; Mobile) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/122.0.0.0 Mobile Safari/537.36';
  static const int _maxPageBytes = 4 * 1024 * 1024;
  static const int _maxDepth = 6;
  static const int _maxServers = 18;
  static const int _maxPagesPerMatch = 20;

  static String _cachedRoot = _roots.first;
  static DateTime? _sourceDiscoveryAt;
  static final Map<String, List<SyriaLiveStream>> _streamCache =
      <String, List<SyriaLiveStream>>{};
  static final Map<String, DateTime> _streamCacheAt = <String, DateTime>{};
  static const Duration _streamCacheTtl = Duration(minutes: 2);

  Future<List<SyriaLiveMatch>> fetchMatches({String day = 'today'}) async {
    try {
      await _discoverCurrentRoot().timeout(const Duration(seconds: 5));
    } catch (_) {
      // Continue against the cached/default root if endpoint discovery is slow.
    }
    final path = switch (day) {
      'yesterday' => '/matches-yesterday/',
      'tomorrow' => '/matches-tomorrow/',
      _ => '/matches-today/',
    };
    final roots = <String>{_cachedRoot, ..._roots};
    for (final root in roots) {
      try {
        final page = await _getPage('$root$path');
        if (page == null) continue;
        _cachedRoot = _origin(page.url);
        final document = html_parser.parse(page.body);
        final matches = <SyriaLiveMatch>[];
        final seen = <String>{};
        for (final element in document.querySelectorAll('div.AY_Match')) {
          final anchor = element.querySelector('a[href]');
          if (anchor == null) continue;
          final url = _resolveUrl(page.url, anchor.attributes['href'] ?? '');
          if (url.isEmpty || !seen.add(url)) continue;

          final team1 = _text(element.querySelector('.TM1 .TM_Name'));
          final team2 = _text(element.querySelector('.TM2 .TM_Name'));
          final time = _text(element.querySelector('.MT_Time'));
          final stat = _text(element.querySelector('.MT_Stat'));
          final title = team1.isNotEmpty && team2.isNotEmpty
              ? '$team1 ضد $team2'
              : (_text(anchor).isNotEmpty ? _text(anchor) : 'مباراة مباشرة');
          final status = _matchStatus(element.className, stat);
          final image = element.querySelector('.TM1 .TM_Logo img') ??
              element.querySelector('.TM2 .TM_Logo img');
          final poster = _resolveUrl(
            page.url,
            image?.attributes['data-src'] ??
                image?.attributes['data-lazy-src'] ??
                image?.attributes['src'] ??
                '',
          );
          matches.add(
            SyriaLiveMatch(
              id: url,
              title: title,
              url: url,
              day: day,
              status: status,
              timeText: <String>[
                time,
                stat,
              ].where((s) => s.isNotEmpty).join(' • '),
              posterUrl: poster.isEmpty ? null : poster,
            ),
          );
        }
        return List<SyriaLiveMatch>.unmodifiable(matches);
      } catch (_) {
        // The site has moved hosts before; try the next known root/protocol.
      }
    }
    throw const SyriaLiveException(
      'تعذّر جلب المباريات المباشرة حالياً. قد يكون المصدر غيّر عنوانه أو متوقفاً؛ أعد المحاولة لاحقاً.',
    );
  }

  Future<List<SyriaLiveStream>> fetchStreams(SyriaLiveMatch match) async {
    final cached = _streamCache[match.url];
    final cachedAt = _streamCacheAt[match.url];
    if (cached != null &&
        cached.isNotEmpty &&
        cachedAt != null &&
        DateTime.now().difference(cachedAt) < _streamCacheTtl) {
      return cached;
    }
    _streamCache.remove(match.url);
    _streamCacheAt.remove(match.url);

    final deadline = DateTime.now().add(const Duration(seconds: 25));
    final all = <SyriaLiveStream>[];
    final seenPages = <String>{};
    final seenStreams = <String>{};
    final queue = <_PageJob>[
      _PageJob(match.url, referer: _cachedRoot, depth: 0),
    ];

    while (queue.isNotEmpty &&
        all.length < _maxServers &&
        seenPages.length < _maxPagesPerMatch &&
        DateTime.now().isBefore(deadline)) {
      final job = queue.removeAt(0);
      if (job.depth > _maxDepth || !seenPages.add(job.url)) continue;
      final page = await _getPage(
        job.url,
        referer: job.referer,
      ).timeout(const Duration(seconds: 16), onTimeout: () => null);
      if (page == null) continue;
      final actualUrl = page.url;
      final html = _normaliseHtml(page.body);
      // A media URL normally requires the page that exposed it as Referer,
      // not the parent page from which this player iframe was discovered.
      final referer = actualUrl;

      for (final mediaUrl in _extractDirectMedia(html, actualUrl)) {
        if (!seenStreams.add(mediaUrl)) continue;
        all.add(
          SyriaLiveStream(
            name: 'البث ${all.length + 1}',
            url: mediaUrl,
            headers: Map<String, String>.unmodifiable(<String, String>{
              'User-Agent': _userAgent,
              'Referer': referer,
              'Origin': _origin(actualUrl),
            }),
          ),
        );
        if (all.length >= _maxServers) break;
      }
      if (all.length >= _maxServers) break;

      for (final signed in _extractSiiirStreams(actualUrl, html)) {
        if (!seenStreams.add(signed.url)) continue;
        all.add(
          SyriaLiveStream(
            name: signed.name,
            url: signed.url,
            forceHls: signed.forceHls,
            headers: Map<String, String>.unmodifiable(<String, String>{
              'User-Agent': _userAgent,
              'Origin': _origin(actualUrl),
              'Referer': actualUrl,
            }),
          ),
        );
        if (all.length >= _maxServers) break;
      }
      if (all.length >= _maxServers) break;

      final document = html_parser.parse(html, sourceUrl: actualUrl);
      final links = <String>[];
      if (job.depth == 0) {
        for (final iframe in document.querySelectorAll(
          '#stream-iframe, .match-stream-box iframe',
        )) {
          final src = iframe.attributes['data-litespeed-src'] ??
              iframe.attributes['data-src'] ??
              iframe.attributes['src'] ??
              '';
          final resolved = _resolveUrl(actualUrl, src);
          if (resolved.isNotEmpty && resolved != 'about:blank')
            links.add(resolved);
        }
        final openLink =
            document.querySelector('#stream-open-link')?.attributes['href'];
        if (openLink != null) {
          final resolved = _resolveUrl(actualUrl, openLink);
          if (resolved.isNotEmpty) links.add(resolved);
        }
      }

      for (final link in document.querySelectorAll(
        'ul.aplr-menu li a.aplr-link',
      )) {
        final resolved = _resolveUrl(actualUrl, link.attributes['href'] ?? '');
        if (resolved.isNotEmpty) links.add(resolved);
      }
      for (final button in document.querySelectorAll('.servers a[onclick]')) {
        final onClick = button.attributes['onclick'] ?? '';
        final match =
            RegExp(r'''setURL\(\s*['"]([^'"]+)['"]''').firstMatch(onClick);
        if (match != null) {
          final resolved = _resolveUrl(actualUrl, match.group(1) ?? '');
          if (resolved.isNotEmpty) links.add(resolved);
        }
      }
      // Match the extension flow: discover every player/server candidate,
      // even when another (possibly dead) iframe was already present.
      links.addAll(_extractPlayerLinks(actualUrl, html));

      final orderedLinks = links.toSet().toList()
        ..sort((a, b) => _linkScore(b).compareTo(_linkScore(a)));
      for (final link in orderedLinks) {
        final directMedia = _validMediaUrl(link);
        if (directMedia != null) {
          if (seenStreams.add(directMedia)) {
            all.add(
              SyriaLiveStream(
                name: 'البث ${all.length + 1}',
                url: directMedia,
                headers: Map<String, String>.unmodifiable(<String, String>{
                  'User-Agent': _userAgent,
                  'Referer': actualUrl,
                  'Origin': _origin(actualUrl),
                }),
              ),
            );
          }
          if (all.length >= _maxServers) break;
          continue;
        }
        if (queue.length + seenPages.length >= _maxPagesPerMatch) break;
        final target = Uri.tryParse(link);
        if (target == null || target.host.isEmpty) continue;
        if (!seenPages.contains(link)) {
          queue.add(_PageJob(link, referer: actualUrl, depth: job.depth + 1));
        }
      }
    }

    // تحقق فعلي من كل رابط مستخرج: التالف لا يُعرض للمستخدم أبداً.
    final checks = await Future.wait(
      all.take(_maxServers).map((stream) async {
        try {
          return await _streamVerifier(stream.url, headers: stream.headers)
              .timeout(const Duration(seconds: 8), onTimeout: () => false);
        } catch (_) {
          return false;
        }
      }),
    );
    final verified = <SyriaLiveStream>[
      for (var i = 0; i < checks.length; i++)
        if (checks[i]) all[i],
    ]..sort((a, b) {
        int rank(SyriaLiveStream s) =>
            s.forceHls || s.url.toLowerCase().contains('.m3u8') ? 0 : 1;
        return rank(a).compareTo(rank(b));
      });
    final result = List<SyriaLiveStream>.unmodifiable(verified);
    if (result.isNotEmpty) {
      _streamCache[match.url] = result;
      _streamCacheAt[match.url] = DateTime.now();
    }
    return result;
  }

  Future<void> _discoverCurrentRoot() async {
    final checkedAt = _sourceDiscoveryAt;
    if (checkedAt != null &&
        DateTime.now().difference(checkedAt) < const Duration(hours: 6)) {
      return;
    }
    final previousRoot = _cachedRoot;
    _sourceDiscoveryAt = DateTime.now();
    for (final sourceUrl in _sourceCodeUrls) {
      try {
        final source = await _getPage(sourceUrl);
        if (source == null) continue;
        final rawRoot = RegExp(
          r'''override\s+var\s+mainUrl\s*=\s*["'](https?://[^"']+)["']''',
        ).firstMatch(source.body)?.group(1);
        final uri = rawRoot == null ? null : Uri.tryParse(rawRoot.trim());
        if (uri != null &&
            uri.hasAuthority &&
            (uri.isScheme('https') || uri.isScheme('http'))) {
          _cachedRoot = '${uri.scheme}://${uri.authority}';
          return;
        }
      } catch (_) {
        // The fixed root list below remains the fallback if GitHub is unavailable.
      }
    }
    _cachedRoot = previousRoot;
  }

  Future<_FetchedPage?> _getPage(String rawUrl, {String referer = ''}) async {
    final parsed = Uri.tryParse(rawUrl.trim());
    if (parsed == null ||
        !parsed.hasAuthority ||
        !(parsed.isScheme('https') || parsed.isScheme('http'))) {
      return null;
    }
    final pageFetcher = _pageFetcher;
    if (pageFetcher != null) {
      try {
        final page = await pageFetcher(rawUrl, referer: referer);
        if (page == null) return null;
        final finalUri = Uri.tryParse(page.url);
        if (finalUri == null ||
            !finalUri.hasAuthority ||
            !(finalUri.isScheme('https') || finalUri.isScheme('http'))) {
          return null;
        }
        return _FetchedPage(page.body, finalUri.toString());
      } catch (_) {
        return null;
      }
    }
    final candidates = <Uri>[parsed];
    if (parsed.scheme == 'https') {
      candidates.add(parsed.replace(scheme: 'http'));
    } else {
      candidates.add(parsed.replace(scheme: 'https'));
    }

    for (final candidate in candidates) {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 9)
        ..idleTimeout = const Duration(seconds: 10)
        ..autoUncompress = true;
      try {
        final request =
            await client.getUrl(candidate).timeout(const Duration(seconds: 12));
        request.headers.set(HttpHeaders.userAgentHeader, _userAgent);
        request.headers.set(
          HttpHeaders.acceptHeader,
          'text/html,application/xhtml+xml,application/json;q=0.9,*/*;q=0.8',
        );
        request.headers.set(
          HttpHeaders.acceptLanguageHeader,
          'ar-IQ,ar;q=0.9,en;q=0.7',
        );
        if (referer.isNotEmpty)
          request.headers.set(HttpHeaders.refererHeader, referer);
        final response = await request.close().timeout(
              const Duration(seconds: 14),
            );
        if (response.statusCode < 200 || response.statusCode >= 300) continue;
        final body = await _readBody(response, client);
        var finalUri = candidate;
        for (final redirect in response.redirects) {
          finalUri = finalUri.resolveUri(redirect.location);
        }
        return _FetchedPage(body, finalUri.toString());
      } catch (_) {
        // Try the other scheme before returning an error to the screen.
      } finally {
        client.close(force: true);
      }
    }
    return null;
  }

  Future<String> _readBody(
    HttpClientResponse response,
    HttpClient client,
  ) async {
    final bytes = <int>[];
    await for (final chunk in response.timeout(const Duration(seconds: 16))) {
      if (bytes.length + chunk.length > _maxPageBytes) {
        client.close(force: true);
        throw const FormatException(
          'Match page exceeds the configured size limit.',
        );
      }
      bytes.addAll(chunk);
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  List<String> _extractDirectMedia(String html, String pageUrl) {
    final result = <String>[];
    final normal = _normaliseHtml(html);
    final regex = RegExp(
      r'''(?:https?://|//|/)[^\s"'<>\\]+?\.(?:m3u8|m3u|mp4|mpd)(?:\?[^\s"'<>\\]*)?''',
      caseSensitive: false,
    );
    for (final match in regex.allMatches(normal)) {
      final value = (match.group(0) ?? '').trim().replaceAll(
            RegExp(r'[,;]+$'),
            '',
          );
      final url = _validMediaUrl(_resolveUrl(pageUrl, value));
      if (url != null && !result.contains(url)) result.add(url);
    }
    return result;
  }

  /// Collect nested player URLs the same way the extension contract does:
  /// iframe lazy attributes, server buttons, JS assignments, and encoded URLs.
  List<String> _extractPlayerLinks(String pageUrl, String html) {
    final normal = _normaliseHtml(html);
    final document = html_parser.parse(normal, sourceUrl: pageUrl);
    final output = <String>{};

    bool isBlockedHost(String host) {
      final value = host.toLowerCase();
      return const <String>[
        'doubleclick.net',
        'googleadservices.com',
        'googlesyndication.com',
        'facebook.com',
        'instagram.com',
        't.me',
        'telegram.me',
      ].any((domain) => value == domain || value.endsWith('.$domain'));
    }

    void add(String raw) {
      var value = _normaliseHtml(raw).trim();
      value = value.replaceAll(RegExp(r'''^[\s"'`]+|[\s"'`,;\)\]}]+$'''), '');
      if (value.isEmpty ||
          value == '#' ||
          value == 'about:blank' ||
          value.startsWith('javascript:') ||
          value.startsWith('blob:') ||
          value.startsWith('data:')) {
        return;
      }
      final resolved = _resolveUrl(pageUrl, value);
      final uri = Uri.tryParse(resolved);
      if (uri == null ||
          !uri.hasAuthority ||
          !(uri.isScheme('https') || uri.isScheme('http')) ||
          isBlockedHost(uri.host)) {
        return;
      }
      // Ignore static images/styles/scripts found in page markup, but keep
      // direct media and extensionless player endpoints for deeper resolution.
      if (RegExp(
        r'\.(?:jpe?g|png|gif|webp|svg|ico|css|js|woff2?|ttf|eot|pdf|zip|rar)(?:$)',
        caseSensitive: false,
      ).hasMatch(uri.path)) {
        return;
      }
      output.add(uri.removeFragment().toString());
    }

    const playerAttributes = <String>[
      'src',
      'data',
      'content',
      'data-src',
      'data-litespeed-src',
      'data-lazy-src',
      'data-player',
      'data-player-url',
      'data-iframe',
      'data-embed',
      'data-server',
      'data-watch',
      'data-stream',
      'data-stream-url',
      'data-video-url',
      'data-url',
      'data-href',
      'data-link',
      'data-file',
      'data-video',
      'data-hls',
      'data-m3u8',
    ];
    final candidates = document.querySelectorAll(
      'iframe, embed[src], object[data], video[src], video[data-src], '
      'source[src], source[data-src], source[data-file], source[data-hls], '
      'meta[property*="og:video"], meta[name*="twitter:player"], '
      '[data-player], [data-player-url], [data-iframe], [data-embed], '
      '[data-server], [data-watch], [data-stream], [data-stream-url], '
      '[data-video-url], [data-url], [data-href], [data-link], [data-file], '
      '[data-video], [data-hls], [data-m3u8], .servers [onclick], '
      '.aplr-link[onclick], #stream-open-link, [id*="player"], '
      '[class*="player"], [id*="server"], [class*="server"]',
    );
    final jsUrlPattern = RegExp(
      r'''(?:https?:)?//[A-Za-z0-9._~:/?#\[\]@!$&()*+,;=%-]+|/(?!/)[A-Za-z0-9._~:/?#\[\]@!$&()*+,;=%-]+''',
    );
    final quotedArgumentPattern = RegExp(
      r'''(?:setURL|openPlayer|loadPlayer|changeServer|playVideo|window\.open|location(?:\.href)?|src|file)\s*(?:=|\()\s*["']([^"']+)["']''',
      caseSensitive: false,
    );

    for (final element in candidates) {
      final tag = (element.localName ?? '').toLowerCase();
      final identity =
          '${element.id} ${element.className} ${element.text}'.toLowerCase();
      final hasPlayerAttribute = const <String>[
        'data-player',
        'data-player-url',
        'data-iframe',
        'data-embed',
        'data-server',
        'data-watch',
        'data-stream',
        'data-stream-url',
        'data-video-url',
        'data-url',
        'data-href',
        'data-link',
        'data-file',
        'data-video',
        'data-hls',
        'data-m3u8',
      ].any(element.attributes.containsKey);
      final metaContext = tag == 'meta' &&
          RegExp(r'og:video|twitter:player', caseSensitive: false).hasMatch(
            '${element.attributes['property'] ?? ''} ${element.attributes['name'] ?? ''}',
          );
      final playerContext = tag == 'iframe' ||
          tag == 'embed' ||
          tag == 'object' ||
          tag == 'video' ||
          tag == 'source' ||
          metaContext ||
          hasPlayerAttribute ||
          RegExp(r'player|server|embed|watch|stream|video|broadcast|iframe')
              .hasMatch(identity);
      if (!playerContext) continue;
      for (final key in playerAttributes) {
        final raw = element.attributes[key];
        if (raw != null && raw.trim().isNotEmpty) add(raw);
      }
      final onClick = element.attributes['onclick'] ?? '';
      if (onClick.isNotEmpty) {
        for (final match in quotedArgumentPattern.allMatches(onClick)) {
          add(match.group(1) ?? '');
        }
        for (final match in jsUrlPattern.allMatches(_normaliseHtml(onClick))) {
          add(match.group(0) ?? '');
        }
      }
    }

    for (final anchor in document.querySelectorAll(
      'ul.aplr-menu li a.aplr-link, #stream-open-link, .servers a[href], '
      'a.aplr-link, a[href*="player"], a[href*="embed"], '
      'a[href*="server"], a[href*="watch"], a[href*="stream"], '
      'a[data-watch], a[data-server], a[data-url], a[data-src], '
      'a[data-embed], a[data-href], a[data-link]',
    )) {
      final href = anchor.attributes['href'];
      if (href != null) add(href);
      for (final key in playerAttributes.skip(1)) {
        final raw = anchor.attributes[key];
        if (raw != null) add(raw);
      }
      final onClick = anchor.attributes['onclick'] ?? '';
      for (final match in quotedArgumentPattern.allMatches(onClick)) {
        add(match.group(1) ?? '');
      }
      for (final match in jsUrlPattern.allMatches(_normaliseHtml(onClick))) {
        add(match.group(0) ?? '');
      }
    }

    final assignmentPattern = RegExp(
      r'''(?:file|src|source|hls|m3u8|mp4|embed|player|url|link|server)\s*[:=]\s*["']([^"']{4,})["']''',
      caseSensitive: false,
    );
    final encodedPattern = RegExp(
      r'''(?:atob|AlbaPlayerControl|Base64\.decode)\s*\(\s*["']([A-Za-z0-9+/_=-]{12,})["']''',
      caseSensitive: false,
    );
    for (final script in document.querySelectorAll('script')) {
      final source = _normaliseHtml(script.text);
      for (final match in assignmentPattern.allMatches(source)) {
        add(match.group(1) ?? '');
      }
      for (final match in jsUrlPattern.allMatches(source)) {
        add(match.group(0) ?? '');
      }
      for (final match in encodedPattern.allMatches(source)) {
        try {
          var encoded =
              (match.group(1) ?? '').replaceAll('-', '+').replaceAll('_', '/');
          encoded = encoded.padRight(
            encoded.length + ((4 - encoded.length % 4) % 4),
            '=',
          );
          final decoded = _normaliseHtml(
            utf8.decode(
              base64.decode(base64.normalize(encoded)),
              allowMalformed: true,
            ),
          );
          for (final urlMatch in jsUrlPattern.allMatches(decoded)) {
            add(urlMatch.group(0) ?? '');
          }
          for (final valueMatch in assignmentPattern.allMatches(decoded)) {
            add(valueMatch.group(1) ?? '');
          }
        } catch (_) {
          // One malformed encoded server must not discard other mirrors.
        }
      }
    }
    return output.toList(growable: false);
  }

  List<SyriaLiveStream> _extractSiiirStreams(String pageUrl, String html) {
    if (!html.contains('tabsConfig') || !html.contains('_0x')) return const [];
    try {
      final config = _firstGroup(
        html,
        RegExp(r'''var\s+_0x\s*=\s*["']([^"']+)["']'''),
      );
      final xorKey = _firstGroup(
        html,
        RegExp(r'''var\s+k\s*=\s*["']([^"']+)["']'''),
      );
      final encodedSecret = _firstGroup(
        html,
        RegExp(r'''var\s+_e\s*=\s*["']([^"']+)["']'''),
      );
      if (config == null ||
          xorKey == null ||
          encodedSecret == null ||
          xorKey.isEmpty) {
        return const [];
      }
      final configBytes = base64.decode(
        base64.normalize(config.replaceAll(RegExp(r'\s'), '')),
      );
      final keyBytes = utf8.encode(xorKey);
      final decoded = String.fromCharCodes(
        List<int>.generate(
          configBytes.length,
          (i) => configBytes[i] ^ keyBytes[i % keyBytes.length],
        ),
      );
      final secret = utf8
          .decode(
            base64.decode(
              base64.normalize(encodedSecret.replaceAll(RegExp(r'\s'), '')),
            ),
            allowMalformed: true,
          )
          .trim();
      final json = jsonDecode(decoded);
      if (json is! Map) return const [];
      final tabs = json['tabs'];
      if (tabs is! List) return const [];
      final activeDomains = _stringList(json['activeDomains']);
      final cfDomains = _stringList(json['cfDomains']);
      final cfPools = json['cfPools'];
      final results = <SyriaLiveStream>[];
      for (var i = 0; i < tabs.length; i++) {
        final tab = tabs[i];
        if (tab is! Map) continue;
        final name = _string(tab['name'])
            .replaceAll(RegExp(r'\[flag:[^\]]+\]'), '')
            .trim();
        final rawPath = _string(tab['path']).isNotEmpty
            ? _string(tab['path'])
            : _string(tab['mobile_path']);
        if (rawPath.isEmpty) continue;
        final streamUrl = _signSiiirPath(
          rawPath: rawPath,
          secret: secret,
          activeDomains: activeDomains,
          cfDomains: cfDomains,
          cfPools: cfPools,
        );
        if (streamUrl == null) continue;
        final streamUri = Uri.tryParse(streamUrl);
        if (streamUri == null ||
            !streamUri.hasAuthority ||
            !(streamUri.isScheme('http') || streamUri.isScheme('https'))) {
          continue;
        }
        results.add(
          SyriaLiveStream(
            name: name.isEmpty ? 'السيرفر ${i + 1}' : name,
            url: streamUrl,
            headers: <String, String>{
              'Origin': _origin(pageUrl),
              'User-Agent': _userAgent,
            },
            forceHls: true,
          ),
        );
      }
      return results;
    } catch (_) {
      return const [];
    }
  }

  String? _signSiiirPath({
    required String rawPath,
    required String secret,
    required List<String> activeDomains,
    required List<String> cfDomains,
    required dynamic cfPools,
  }) {
    var path = rawPath.trim().replaceFirst(RegExp(r'^/+'), '');
    final cfw = RegExp(r'^(cfw\d+)/(.+)$').firstMatch(path);
    if (cfw != null && cfPools is Map) {
      final pool = cfPools[cfw.group(1)];
      if (pool is List && pool.isNotEmpty) {
        final selectedPoolHost = pool[Random.secure().nextInt(pool.length)];
        final domain =
            _string(selectedPoolHost).replaceFirst(RegExp(r'/+$'), '');
        final signed = _signedPath(
          domain,
          'kooora/${cfw.group(2)}',
          false,
          secret,
        );
        if (signed != null) return signed;
      }
    }
    if (path.startsWith('http://') || path.startsWith('https://')) return path;
    if (path.startsWith('kooora/')) path = path.substring(7);
    if (path.startsWith('lc/')) path = 'loco/${path.substring(3)}';

    const prefixes = <String, String>{
      'nmx/': '_nmx',
      'adx/': '_adx',
      'tvv/': '_tvv',
      'ttd/': '_ttd',
      'am/': '_hlv',
      'tw/': '_hlv',
      'mx/': '_mux',
      'bg/': '_bg',
      'kc/': '_kc',
      'loco/': '_loco',
      'sc/': '_sc',
    };
    var isCloudflarePath = false;
    var specialQuality = false;
    var finalPath = 'kooora/$path';
    String? suffix;
    for (final entry in prefixes.entries) {
      if (path.startsWith(entry.key)) {
        suffix = entry.value;
        path = path.substring(entry.key.length);
        break;
      }
    }
    if (suffix != null) {
      finalPath = 'kooora/${path}${suffix}_hd';
      specialQuality = true;
    } else if (path.startsWith('cf/')) {
      isCloudflarePath = true;
      finalPath = 'kooora/${path.substring(3)}';
    }
    final domains =
        isCloudflarePath && cfDomains.isNotEmpty ? cfDomains : activeDomains;
    if (domains.isEmpty) return null;
    return _signedPath(domains.last, finalPath, !specialQuality, secret);
  }

  String? _signedPath(
    String domain,
    String rawPath,
    bool addM3u8,
    String secret,
  ) {
    final cleanDomain = domain.trim().replaceFirst(RegExp(r'/+$'), '');
    if (Uri.tryParse(cleanDomain)?.hasAuthority != true) return null;
    var tokenPath = rawPath.replaceFirst(RegExp(r'^/+'), '');
    if (!tokenPath.startsWith('kooora/')) tokenPath = 'kooora/$tokenPath';
    if (tokenPath.endsWith('.m3u8'))
      tokenPath = tokenPath.substring(0, tokenPath.length - 5);
    final ts = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    const chars =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
    final random = Random.secure();
    final random4 = String.fromCharCodes(
      List<int>.generate(
        4,
        (_) => chars.codeUnitAt(random.nextInt(chars.length)),
      ),
    );
    final nonce = '$random4${(ts % 100000).toRadixString(36)}';
    const hexChars = '0123456789abcdef';
    final sid = String.fromCharCodes(
      List<int>.generate(
        32,
        (_) => hexChars.codeUnitAt(random.nextInt(hexChars.length)),
      ),
    );
    final token = md5.convert(utf8.encode('$tokenPath$sid$secret')).toString();
    final urlPath =
        addM3u8 && !tokenPath.endsWith('.m3u8') ? '$tokenPath.m3u8' : tokenPath;
    return '$cleanDomain/$urlPath?ts=$ts&nonce=$nonce&token=$token&sid=$sid';
  }

  /// أولوية روابط المشغّل الحقيقية على روابط التنقل/الأخبار في الصفحة،
  /// حتى لا تستهلك الصفحات العشوائية مهلة الاستخراج قبل السيرفر الصحيح.
  int _linkScore(String link) {
    final lower = link.toLowerCase();
    var score = 0;
    // Real player pages first: junk navigation links must not consume
    // the extraction deadline before the actual server page is visited.
    if (lower.contains('albaplayer') || lower.contains('siiir')) {
      score += 30;
    }
    if (lower.contains('playerv') || lower.contains('?serv=')) score += 12;
    for (final key in const [
      'player',
      'embed',
      'server',
      'stream',
      'watch',
      'alba',
      'siiir',
      'aplr',
      'iframe',
      'broadcast',
      'live',
    ]) {
      if (lower.contains(key)) score += 3;
    }
    for (final key in const [
      '/match',
      '/matches',
      '/category',
      '/tag/',
      '/news',
      '/page/',
      'facebook',
      'twitter',
      'telegram',
      'whatsapp',
      'ads',
      'banner',
    ]) {
      if (lower.contains(key)) score -= 6;
    }
    return score;
  }

  /// فحص فعلي سريع: استجابة ناجحة، وقائمة HLS تبدأ بـ #EXTM3U إن قُرئت.
  static Future<bool> _probeStream(
    String url, {
    required Map<String, String> headers,
  }) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasAuthority) return false;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 6)
      ..autoUncompress = true;
    try {
      final request =
          await client.getUrl(uri).timeout(const Duration(seconds: 7));
      request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-2047');
      request.headers.set(HttpHeaders.userAgentHeader, _userAgent);
      headers.forEach((key, value) {
        try {
          request.headers.set(key, value);
        } catch (_) {}
      });
      var response = await request.close().timeout(
            const Duration(seconds: 7),
          );
      if (response.statusCode != 200 && response.statusCode != 206) {
        await response.drain<void>().catchError((_) {});
        // Some HLS origins reject Range probes but serve the playlist
        // normally; retry once without Range before discarding a
        // working stream as dead.
        final retry = await client.getUrl(uri).timeout(
              const Duration(seconds: 7),
            );
        retry.headers.set(HttpHeaders.userAgentHeader, _userAgent);
        headers.forEach((key, value) {
          try {
            retry.headers.set(key, value);
          } catch (_) {}
        });
        response = await retry.close().timeout(const Duration(seconds: 7));
        if (response.statusCode != 200 && response.statusCode != 206) {
          await response.drain<void>().catchError((_) {});
          return false;
        }
      }
      final bytes = <int>[];
      await for (final chunk in response.timeout(
        const Duration(seconds: 7),
      )) {
        bytes.addAll(chunk);
        if (bytes.length >= 2048) break;
      }
      final isHls = uri.path.toLowerCase().contains('.m3u8') ||
          uri.query.toLowerCase().contains('m3u8');
      if (isHls && bytes.isNotEmpty) {
        final prefix = utf8.decode(bytes, allowMalformed: true).trimLeft();
        // قائمة تشغيل حقيقية فقط؛ صفحة HTML/خطأ متنكرة تُرفض.
        if (!prefix.startsWith('#EXTM3U')) return false;
      }
      return true;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  String _matchStatus(String classes, String stat) {
    final lowerClasses = classes.toLowerCase();
    final lowerStatus = stat.toLowerCase();
    if (lowerClasses
            .split(RegExp(r'\s+'))
            .any((c) => <String>{'finished', 'ended', 'done'}.contains(c)) ||
        lowerStatus.contains('انتهت') ||
        lowerStatus.contains('إنتهت')) {
      return 'finished';
    }
    const liveWords = <String>[
      'جارية',
      'مباشر',
      'الآن',
      'الشوط',
      'شوط',
      'استراحة',
      'بين الشوطين',
      'إضافي',
      'ترجيح',
    ];
    if (lowerClasses.split(RegExp(r'\s+')).any(
              (c) => <String>{
                'live',
                'now',
                'started',
                'playing',
                'inplay',
              }.contains(c),
            ) ||
        liveWords.any(lowerStatus.contains)) {
      return 'live';
    }
    return 'upcoming';
  }

  String? _validMediaUrl(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null ||
        !uri.hasAuthority ||
        !(uri.isScheme('https') || uri.isScheme('http'))) {
      return null;
    }
    final path = uri.path.toLowerCase();
    final query = uri.query.toLowerCase();
    final isMedia = path.endsWith('.m3u8') ||
        path.endsWith('.m3u') ||
        path.endsWith('.mp4') ||
        path.endsWith('.mpd') ||
        path.contains('.m3u8/') ||
        path.contains('/hls/') ||
        path.endsWith('/playlist') ||
        query.contains('m3u8');
    if (!isMedia) return null;
    return uri.toString();
  }

  String _resolveUrl(String base, String target) {
    final clean = target.trim();
    if (clean.isEmpty ||
        clean == 'about:blank' ||
        clean.startsWith('javascript:')) return '';
    if (clean.startsWith('//')) {
      final scheme = Uri.tryParse(base)?.scheme ?? 'https';
      return '$scheme:$clean';
    }
    final uri = Uri.tryParse(clean);
    if (uri != null &&
        uri.hasAuthority &&
        (uri.isScheme('https') || uri.isScheme('http'))) {
      return uri.toString();
    }
    return Uri.tryParse(base)?.resolve(clean).toString() ?? '';
  }

  String _origin(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasAuthority) return _cachedRoot;
    return '${uri.scheme}://${uri.authority}';
  }

  String _normaliseHtml(String input) => input
      .replaceAll(r'\\/', '/')
      .replaceAll(r'\/', '/')
      .replaceAll(r'\\u0026', '&')
      .replaceAll(r'\u0026', '&')
      .replaceAll(r'\\u003d', '=')
      .replaceAll(r'\u003d', '=')
      .replaceAll(r'\\u003a', ':')
      .replaceAll(r'\u003a', ':')
      .replaceAll(r'\\u002f', '/')
      .replaceAll(r'\u002f', '/')
      .replaceAll(r'\x2f', '/')
      .replaceAll(r'\x3a', ':')
      .replaceAll('&amp;', '&')
      .replaceAll('&#038;', '&')
      .replaceAll('&quot;', '"')
      .replaceAllMapped(
        RegExp(r'\\x([0-9a-fA-F]{2})'),
        (m) => String.fromCharCode(int.parse(m.group(1)!, radix: 16)),
      );

  String _text(dynamic element) => element?.text?.trim() ?? '';
  String _string(dynamic value) => value?.toString().trim() ?? '';

  String? _firstGroup(String source, RegExp regex) =>
      regex.firstMatch(source)?.group(1);

  List<String> _stringList(dynamic value) {
    if (value is! List) return const [];
    return value
        .map(_string)
        .where((s) => s.isNotEmpty)
        .toList(growable: false);
  }
}

class _FetchedPage {
  const _FetchedPage(this.body, this.url);
  final String body;
  final String url;
}

class _PageJob {
  const _PageJob(this.url, {required this.referer, required this.depth});
  final String url;
  final String referer;
  final int depth;
}
