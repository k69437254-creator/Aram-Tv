import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../core/theme/app_theme.dart';

/// A media URL intercepted from a source page and handed to Aram's native player.
class WebResolvedMedia {
  const WebResolvedMedia({
    required this.url,
    required this.name,
    required this.headers,
  });

  final String url;
  final String name;
  final Map<String, String> headers;
}

/// Uses an invisible in-app WebView only as a temporary extraction engine.
/// The source website is never shown as the playback UI.
class WebStreamResolverScreen extends StatefulWidget {
  const WebStreamResolverScreen({
    super.key,
    required this.title,
    required this.initialUrl,
    this.initialHeaders = const <String, String>{},
  });

  final String title;
  final String initialUrl;
  final Map<String, String> initialHeaders;

  @override
  State<WebStreamResolverScreen> createState() =>
      _WebStreamResolverScreenState();
}

class _WebStreamResolverScreenState extends State<WebStreamResolverScreen> {
  InAppWebViewController? _controller;
  final List<_WebMediaCandidate> _media = <_WebMediaCandidate>[];
  final Set<String> _seen = <String>{};
  String _currentUrl = '';
  String? _pageError;
  bool _loading = true;
  Timer? _deadlineTimer;
  Timer? _selectionTimer;

  static const String _observerScript = r'''(() => {
    if (window.__aramNativeMediaObserverInstalled) return;
    window.__aramNativeMediaObserverInstalled = true;
    window.__aramMediaQueue = window.__aramMediaQueue || [];
    const reported = new Set();

    const candidate = (raw, kind, mime) => {
      try {
        const url = new URL(raw, location.href);
        if (url.protocol !== 'http:' && url.protocol !== 'https:') return;
        const path = url.pathname.toLowerCase();
        const extension = /\.(m3u8?|mpd|mp4|m4v|webm|mov|mkv)$/i.test(path);
        const initiator = /^(video|audio|media)$/i.test(String(kind || ''));
        const contentType = String(mime || '').toLowerCase();
        const mediaMime = contentType.startsWith('video/') ||
          contentType.includes('mpegurl') || contentType.includes('dash+xml');
        if (!extension && !initiator && !mediaMime) return;
        const key = url.href;
        if (reported.has(key)) return;
        reported.add(key);
        const entry = [url.href, String(kind || ''), String(mime || '')];
        const bridge = window.flutter_inappwebview;
        if (bridge && typeof bridge.callHandler === 'function') {
          bridge.callHandler('aramMediaCaptured', ...entry);
        } else {
          window.__aramMediaQueue.push(entry);
        }
      } catch (_) {}
    };

    const autoStart = () => {
      try {
        document.querySelectorAll('video, audio').forEach((media) => {
          const promise = media.play();
          if (promise && typeof promise.catch === 'function') promise.catch(() => {});
        });
        if (window.__aramServerSelected) return;
        const selectors = [
          '#stream-open-link',
          'ul.aplr-menu li a.aplr-link',
          '.servers a[onclick]',
          'ul#episode-servers li[data-watch]',
          'ul#watch li[data-watch]',
          'div.embeding li[data-embed]'
        ];
        for (const selector of selectors) {
          const server = document.querySelector(selector);
          if (!server) continue;
          window.__aramServerSelected = true;
          server.click();
          break;
        }
      } catch (_) {}
    };

    const scan = () => {
      try {
        document.querySelectorAll('video, audio, source').forEach((element) => {
          const raw = element.currentSrc || element.src ||
            element.getAttribute('data-src') ||
            element.getAttribute('data-file') ||
            element.getAttribute('data-hls') || '';
          const parent = element.closest('video, audio');
          const kind = parent ? parent.tagName.toLowerCase() : element.tagName.toLowerCase();
          if (raw) candidate(raw, kind, element.getAttribute('type') || '');
        });
        performance.getEntriesByType('resource').forEach((entry) => {
          candidate(entry.name, entry.initiatorType, '');
        });
        if (typeof window.jwplayer === 'function') {
          const player = window.jwplayer();
          const playlist = player && player.getPlaylist ? player.getPlaylist() : [];
          (Array.isArray(playlist) ? playlist : []).forEach((item) => {
            (item.sources || []).forEach((source) => {
              candidate(source.file || source.src, 'video', source.type || '');
            });
            candidate(item.file, 'video', item.type || '');
          });
        }
        autoStart();
      } catch (_) {}
    };

    try {
      const originalFetch = window.fetch;
      if (originalFetch) {
        window.fetch = function(...args) {
          const raw = args[0] && (args[0].url || args[0]);
          candidate(raw, 'fetch', '');
          return originalFetch.apply(this, args).then((response) => {
            let mime = '';
            try { mime = response.headers.get('content-type') || ''; } catch (_) {}
            candidate(response.url || raw, 'fetch', mime);
            return response;
          });
        };
      }
    } catch (_) {}

    try {
      const originalOpen = XMLHttpRequest.prototype.open;
      XMLHttpRequest.prototype.open = function(method, url, ...rest) {
        this.__aramRequestUrl = url;
        return originalOpen.call(this, method, url, ...rest);
      };
      const originalSend = XMLHttpRequest.prototype.send;
      XMLHttpRequest.prototype.send = function(...args) {
        this.addEventListener('loadend', () => {
          let mime = '';
          try { mime = this.getResponseHeader('content-type') || ''; } catch (_) {}
          candidate(this.responseURL || this.__aramRequestUrl, 'xhr', mime);
        });
        return originalSend.apply(this, args);
      };
    } catch (_) {}

    try {
      new MutationObserver(scan).observe(document.documentElement || document, {
        childList: true, subtree: true, attributes: true,
        attributeFilter: ['src', 'data-src', 'data-file', 'data-hls']
      });
    } catch (_) {}
    scan();
    window.setInterval(scan, 700);
  })();''';

  @override
  void initState() {
    super.initState();
    _currentUrl = widget.initialUrl;
    _armDeadline();
  }

  @override
  void dispose() {
    _deadlineTimer?.cancel();
    _selectionTimer?.cancel();
    super.dispose();
  }

  void _armDeadline() {
    _deadlineTimer?.cancel();
    _deadlineTimer = Timer(const Duration(seconds: 30), () {
      if (!mounted || _media.isNotEmpty) return;
      setState(() {
        _loading = false;
        _pageError =
            'لم يكشف المصدر رابط فيديو مباشرًا خلال المهلة. لم يتم فتح صفحة الموقع كمشغّل.';
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundDeep,
      appBar: AppBar(
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              widget.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
            ),
            const Text(
              'استخراج رابط للمشغّل الداخلي',
              style: TextStyle(fontSize: 10, color: AppColors.textMuted),
            ),
          ],
        ),
        actions: <Widget>[
          IconButton(
            tooltip: 'إعادة الاستخراج',
            onPressed: _retry,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Stack(
        children: <Widget>[
          Positioned.fill(
            child: Opacity(
              opacity: 0.01,
              child: IgnorePointer(
                child: InAppWebView(
                  initialUrlRequest: URLRequest(
                    url: WebUri(widget.initialUrl),
                    headers: widget.initialHeaders,
                  ),
                  initialSettings: InAppWebViewSettings(
                    javaScriptEnabled: true,
                    domStorageEnabled: true,
                    cacheEnabled: true,
                    mediaPlaybackRequiresUserGesture: false,
                    allowsInlineMediaPlayback: true,
                    supportMultipleWindows: false,
                  ),
                  initialUserScripts: UnmodifiableListView<UserScript>(
                    <UserScript>[
                      UserScript(
                        source: _observerScript,
                        injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
                      ),
                    ],
                  ),
                  onWebViewCreated: (controller) {
                    _controller = controller;
                    controller.addJavaScriptHandler(
                      handlerName: 'aramMediaCaptured',
                      callback: (args) {
                        if (args.isNotEmpty) {
                          _captureMedia(
                            args[0]?.toString(),
                            initiatorType:
                                args.length > 1 ? args[1]?.toString() : null,
                            contentType:
                                args.length > 2 ? args[2]?.toString() : null,
                          );
                        }
                        return null;
                      },
                    );
                  },
                  onLoadStart: (controller, url) {
                    if (url != null) _currentUrl = url.toString();
                    if (mounted) setState(() => _loading = true);
                  },
                  onLoadStop: (controller, url) async {
                    if (url != null) _currentUrl = url.toString();
                    if (mounted) setState(() => _loading = false);
                    await _inspectPage(controller);
                  },
                  onUpdateVisitedHistory: (controller, url, isReload) async {
                    if (url != null) _currentUrl = url.toString();
                    await _inspectPage(controller);
                  },
                  onLoadResource: (controller, resource) {
                    _captureMedia(
                      resource.url?.toString(),
                      initiatorType: resource.initiatorType,
                    );
                  },
                  onReceivedError: (controller, request, error) {
                    if (!mounted || request.isForMainFrame != true) return;
                    setState(() {
                      _loading = false;
                      _pageError =
                          'تعذر تحميل صفحة استخراج الرابط: ${error.description}';
                    });
                  },
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: ColoredBox(
              color: AppColors.backgroundDeep,
              child: SafeArea(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        if (_pageError == null && _media.isEmpty)
                          const SizedBox(
                            width: 42,
                            height: 42,
                            child: CircularProgressIndicator(
                              strokeWidth: 3,
                              color: AppColors.accentGold,
                            ),
                          )
                        else
                          Icon(
                            _pageError == null
                                ? Icons.video_file_rounded
                                : Icons.link_off_rounded,
                            size: 42,
                            color: _pageError == null
                                ? AppColors.accentGold
                                : AppColors.warning,
                          ),
                        const SizedBox(height: 18),
                        Text(
                          _pageError != null
                              ? 'تعذّر استخراج رابط التشغيل'
                              : _media.isNotEmpty
                                  ? 'تم العثور على رابط، يجري فتح المشغّل'
                                  : 'يجري استخراج رابط الفيديو',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _pageError ??
                              'تُحلّل طلبات المشغّل داخل التطبيق، ثم يُمرّر رابط الوسائط إلى مشغّل أرام. لن تظهر صفحة المصدر.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 12,
                            height: 1.6,
                          ),
                        ),
                        if (_pageError != null) ...<Widget>[
                          const SizedBox(height: 18),
                          OutlinedButton.icon(
                            onPressed: _retry,
                            icon: const Icon(Icons.refresh_rounded),
                            label: const Text('إعادة المحاولة'),
                          ),
                          TextButton(
                            onPressed: () => Navigator.of(context).maybePop(),
                            child: const Text('العودة'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _retry() {
    if (!mounted) return;
    _selectionTimer?.cancel();
    _seen.clear();
    _media.clear();
    setState(() {
      _loading = true;
      _pageError = null;
      _currentUrl = widget.initialUrl;
    });
    _armDeadline();
    _controller?.reload();
  }

  Future<void> _inspectPage(InAppWebViewController controller) async {
    try {
      final raw = await controller.evaluateJavascript(
        source: r'''(() => {
          const found = [];
          const add = (url, kind, mime) => {
            if (url) found.push({url, kind: kind || '', mime: mime || ''});
          };
          document.querySelectorAll('video, audio, source').forEach((e) => {
            add(e.currentSrc || e.src || e.getAttribute('data-src') ||
              e.getAttribute('data-file') || e.getAttribute('data-hls') || '',
              e.tagName.toLowerCase(), e.getAttribute('type') || '');
          });
          (window.__aramMediaQueue || []).forEach((entry) => {
            add(entry[0], entry[1], entry[2]);
          });
          performance.getEntriesByType('resource').forEach((entry) => {
            add(entry.name, entry.initiatorType, '');
          });
          return JSON.stringify(found);
        })()''',
      );
      dynamic decoded = raw;
      if (decoded is String) {
        try {
          decoded = jsonDecode(decoded);
        } catch (_) {
          decoded = null;
        }
      }
      if (decoded is List) {
        for (final item in decoded) {
          if (item is Map) {
            _captureMedia(
              item['url']?.toString(),
              initiatorType: item['kind']?.toString(),
              contentType: item['mime']?.toString(),
            );
          } else {
            _captureMedia(item?.toString());
          }
        }
      }
    } catch (_) {
      // Resource callbacks and the injected observer remain active.
    }
  }

  void _captureMedia(
    String? rawUrl, {
    String? initiatorType,
    String? contentType,
  }) {
    final value = (rawUrl ?? '').trim();
    if (value.isEmpty) return;
    final uri = Uri.tryParse(value);
    if (uri == null ||
        !uri.hasAuthority ||
        !(uri.isScheme('http') || uri.isScheme('https'))) {
      return;
    }

    final path = uri.path.toLowerCase();
    final mime = (contentType ?? '').toLowerCase();
    final initiator = (initiatorType ?? '').toLowerCase();
    final knownExtension = RegExp(
      r'\.(?:m3u8?|mpd|mp4|m4v|webm|mov|mkv)$',
      caseSensitive: false,
    ).hasMatch(path);
    final mediaInitiator =
        initiator == 'video' || initiator == 'audio' || initiator == 'media';
    final mediaMime = mime.startsWith('video/') ||
        mime.contains('mpegurl') ||
        mime.contains('dash+xml');
    if (!knownExtension && !mediaInitiator && !mediaMime) {
      return;
    }

    final key = '${uri.toString()}\n$_currentUrl';
    if (!_seen.add(key) || _media.length >= 20 || !mounted) return;

    final kind = _kindFor(path, mime, uri.queryParameters);
    setState(() {
      _media.add(
        _WebMediaCandidate(
          url: uri.toString(),
          pageUrl: _currentUrl.isEmpty ? widget.initialUrl : _currentUrl,
          kind: kind,
        ),
      );
    });

    _selectionTimer ??= Timer(const Duration(milliseconds: 650), () {
      if (!mounted || _media.isEmpty) return;
      final selected = _media.firstWhere(
        (item) => item.kind == 'قائمة بث HLS',
        orElse: () => _media.firstWhere(
          (item) => item.kind == 'بث MPEG-DASH',
          orElse: () => _media.first,
        ),
      );
      unawaited(_selectMedia(selected));
    });
  }

  String _kindFor(String path, String mime, Map<String, String> query) {
    final normalizedQuery = query.map(
      (key, value) => MapEntry(key.toLowerCase(), value.toLowerCase()),
    );
    if (path.endsWith('.m3u8') ||
        path.endsWith('.m3u') ||
        mime.contains('mpegurl') ||
        normalizedQuery.values.any((value) => value.contains('m3u8'))) {
      return 'قائمة بث HLS';
    }
    if (path.endsWith('.mpd') || mime.contains('dash+xml')) {
      return 'بث MPEG-DASH';
    }
    return 'ملف فيديو مباشر';
  }

  Future<void> _selectMedia(_WebMediaCandidate item) async {
    final headers = <String, String>{
      ...widget.initialHeaders,
      'Accept': '*/*',
      'Referer': item.pageUrl,
    };
    final pageUri = Uri.tryParse(item.pageUrl);
    if (pageUri != null && pageUri.hasAuthority) {
      headers['Origin'] = '${pageUri.scheme}://${pageUri.authority}';
    }
    try {
      final rawAgent = await _controller?.evaluateJavascript(
        source: 'navigator.userAgent',
      );
      final agent = rawAgent?.toString().replaceAll('"', '').trim() ?? '';
      if (agent.isNotEmpty) headers['User-Agent'] = agent;
    } catch (_) {}
    try {
      final cookies = await CookieManager.instance().getCookies(
        url: WebUri(item.url),
      );
      if (cookies.isNotEmpty) {
        headers['Cookie'] = cookies
            .map((cookie) => '${cookie.name}=${cookie.value}')
            .join('; ');
      }
    } catch (_) {}
    if (!mounted) return;
    _deadlineTimer?.cancel();
    _selectionTimer?.cancel();
    Navigator.of(context).pop(
      WebResolvedMedia(
        url: item.url,
        name: item.kind,
        headers: Map<String, String>.unmodifiable(headers),
      ),
    );
  }
}

class _WebMediaCandidate {
  const _WebMediaCandidate({
    required this.url,
    required this.pageUrl,
    required this.kind,
  });

  final String url;
  final String pageUrl;
  final String kind;
}
