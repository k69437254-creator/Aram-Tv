import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../core/theme/app_theme.dart';
import '../../services/cinema/cinema_catalog_connectors.dart';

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
  final Set<String> _attempted = <String>{};
  final Set<String> _visitedPlayerPages = <String>{};
  final IoCinemaTransport _probeTransport = IoCinemaTransport();
  late final CinemaPlaybackResolutionEngine _mediaValidator =
      CinemaPlaybackResolutionEngine(_probeTransport);
  String _currentUrl = '';
  String? _pageError;
  bool _loading = true;
  bool _processingCandidates = false;
  bool _waitingForPlayerPage = false;
  bool _resolved = false;
  int _pageDepth = 0;
  DateTime? _deadlineAt;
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
        const initiator = /^(video|audio|media|source|iframe|server-direct)$/i.test(String(kind || ''));
        const contentType = String(mime || '').toLowerCase();
        const mediaMime = contentType.startsWith('video/') ||
          contentType.includes('mpegurl') || contentType.includes('dash+xml');
        if (!extension && !initiator && !mediaMime) return;
        const key = url.href;
        if (reported.has(key)) return;
        reported.add(key);
        window.__aramLastCapturedAt = Date.now();
        const entry = [url.href, String(kind || ''), String(mime || '')];
        const bridge = window.flutter_inappwebview;
        if (bridge && typeof bridge.callHandler === 'function') {
          bridge.callHandler('aramMediaCaptured', ...entry);
        } else {
          window.__aramMediaQueue.push(entry);
        }
      } catch (_) {}
    };

    // Inspect JSON/text player responses. Some hosts expose extensionless
    // streamUrl values only through AJAX and never place them in the DOM.
    const inspectPayload = (raw) => {
      try {
        let text = String(raw || '')
          .replace(/\\\//g, '/')
          .replace(/\\u0026/gi, '&')
          .replace(/&amp;/gi, '&');
        const packed = /(?:atob|AlbaPlayerControl)\(\s*['"]([A-Za-z0-9+/=]{16,})['"]\s*\)/g;
        let packedMatch;
        while ((packedMatch = packed.exec(text)) !== null) {
          try { text += '\n' + atob(packedMatch[1]); } catch (_) {}
        }
        const mediaFields = /['"]?(?:file|src|source|hls|mp4|m3u8|dash|streamUrl|videoUrl|mediaUrl|hlsUrl|fileUrl|playUrl)['"]?\s*[:=]\s*['"]([^'"]{4,})['"]/gi;
        let match;
        while ((match = mediaFields.exec(text)) !== null) {
          candidate(match[1], 'video', '');
        }
        const playerFields = /['"]?(?:embed|player|iframe|watchUrl)['"]?\s*[:=]\s*['"]([^'"]{4,})['"]/gi;
        while ((match = playerFields.exec(text)) !== null) {
          candidate(match[1], 'iframe', '');
        }
      } catch (_) {}
    };

    // Anime-Phoenix stores its actual server URL in a Base64 data-server
    // attribute. CloudStream decodes this before handing it to loadExtractor;
    // the hidden WebView must mirror that hand-off rather than inspect only
    // video/iframe elements already present in the DOM.
    const parseServerPayload = (raw) => {
      const value = String(raw || '').trim();
      if (!value) return null;
      const variants = [value];
      try {
        let base64 = value.replace(/-/g, '+').replace(/_/g, '/').replace(/\s/g, '');
        base64 += '='.repeat((4 - (base64.length % 4)) % 4);
        const binary = atob(base64);
        let escaped = '';
        for (let index = 0; index < binary.length; index++) {
          escaped += '%' + binary.charCodeAt(index).toString(16).padStart(2, '0');
        }
        try { variants.unshift(decodeURIComponent(escaped)); }
        catch (_) { variants.unshift(binary); }
      } catch (_) {}

      const candidates = [];
      for (const variant of variants) {
        const trimmed = String(variant || '').replace(/^\uFEFF/, '').trim();
        if (!trimmed) continue;
        candidates.push(trimmed);
        try { candidates.push(decodeURIComponent(trimmed.replace(/\+/g, '%20'))); }
        catch (_) {}
      }
      for (const candidateText of candidates) {
        try {
          let parsed = JSON.parse(candidateText);
          if (typeof parsed === 'string') parsed = JSON.parse(parsed);
          if (parsed && typeof parsed === 'object') return parsed;
        } catch (_) {}
      }
      return null;
    };

    const serverTargetFromValue = (raw) => {
      const value = String(raw || '').trim();
      if (!value || value === '#' || /^javascript:/i.test(value)) return '';
      const values = [value];
      try { values.push(decodeURIComponent(value)); } catch (_) {}
      // Some refreshed server buttons carry a JSON/Base64 payload under a
      // different data-* attribute instead of the legacy data-server name.
      const payload = parseServerPayload(value);
      if (payload && typeof payload === 'object') {
        values.unshift(payload.link || payload.url || payload.src || '');
      }
      for (const candidateValue of values) {
        const candidateText = String(candidateValue || '').trim();
        if (!candidateText || candidateText === '#') continue;
        try {
          const url = new URL(candidateText, location.href);
          if ((url.protocol === 'http:' || url.protocol === 'https:') &&
              url.href !== location.href) {
            return url.href;
          }
        } catch (_) {}
        const match = candidateText.match(/(?:https?:)?\/\/[^\s"'<>\\]+/i);
        if (match) {
          try {
            const url = new URL(match[0], location.href);
            if (url.protocol === 'http:' || url.protocol === 'https:') return url.href;
          } catch (_) {}
        }
      }
      return '';
    };

    const inspectServerLink = (element) => {
      try {
        if (!element) return false;
        const info = parseServerPayload(element.getAttribute('data-server'));
        const type = String(info && info.type || '').toLowerCase();
        let target = info
          ? String(info.link || info.url || info.src || '').trim()
          : '';
        if (!target) {
          const attributes = [
            'data-server-url', 'data-url', 'data-src', 'data-embed-url',
            'data-embed', 'data-link', 'data-watch', 'data-href', 'href'
          ];
          for (const attribute of attributes) {
            target = serverTargetFromValue(element.getAttribute(attribute));
            if (target) break;
          }
        }
        if (!target) {
          const onclick = element.getAttribute('onclick') || '';
          target = serverTargetFromValue(onclick);
        }
        if (!target) return false;
        if (/<iframe\b/i.test(target)) {
          const parsed = new DOMParser().parseFromString(target, 'text/html');
          target = parsed.querySelector('iframe[src]')?.getAttribute('src') || '';
        }
        target = serverTargetFromValue(target);
        if (!target) return false;
        let hasMediaExtension = false;
        try {
          hasMediaExtension = /\.(m3u8?|mpd|mp4|m4v|webm|mov|mkv|ts)(?:$|\?)/i
            .test(new URL(target, location.href).href);
        } catch (_) {}
        const isDirect = type === 'direct' || hasMediaExtension;
        candidate(target, isDirect ? 'server-direct' : 'iframe', '');
        return true;
      } catch (_) { return false; }
    };

    const scanServerLinks = () => {
      try {
        document.querySelectorAll('[data-server], .server-link').forEach(inspectServerLink);
      } catch (_) {}
    };

    const autoStart = () => {
      try {
        document.querySelectorAll('video, audio').forEach((media) => {
          const promise = media.play();
          if (promise && typeof promise.catch === 'function') promise.catch(() => {});
        });

        // مشغلات تحمل الفيديو بلا src وتجلب رابطه عند أول ضغطة
        // (مثل carateen: video.vod-video preload=none): اضغط
        // الفيديو نفسه وزر التشغيل فوقه حتى يصدر طلب الوسائط
        // فيلتقطه المراقب، بدل انتظار مهلة بلا أي طلب.
        if (!window.__aramEmptyVideoActivated) {
          const emptyVideo = Array.from(document.querySelectorAll('video'))
            .find((v) => !v.currentSrc && !v.getAttribute('src') &&
              !v.querySelector('source[src]'));
          if (emptyVideo) {
            window.__aramEmptyVideoActivated = true;
            try { emptyVideo.click(); } catch (_) {}
            const holder = emptyVideo.parentElement;
            if (holder) {
              const control = holder.querySelector(
                'button, [role="button"], [class*="play"]');
              if (control) {
                try { control.click(); } catch (_) {}
              }
            }
          }
        }

        // The current Anime-Phoenix page exposes nine .server-link controls but
        // no data-server attributes. Activate those controls anyway: their
        // handlers may create an iframe or request the actual player URL.
        const phoenixServers = Array.from(document.querySelectorAll(
          'a.server-link, button.server-link, [role="button"].server-link'
        ));
        if (phoenixServers.length && !window.__aramServerSelected) {
          window.__aramServerSelected = true;
          // Harvest every server target BEFORE any click. Clicking a plain
          // anchor navigates the main frame to that hoster and destroys the
          // episode page (and the timers below), stranding the resolver on
          // one possibly-dead server page with the rest of the list lost.
          // Only controls with no harvestable target are clicked, because
          // their handlers may build an iframe or request the player URL.
          const unharvested = phoenixServers.filter(
            (server) => !inspectServerLink(server)
          );
          const activateNext = (index) => {
            const server = unharvested[index];
            if (!server || index >= 8) return;
            const capturedBeforeClick = window.__aramLastCapturedAt || 0;
            try {
              server.dispatchEvent(new MouseEvent('click', {
                bubbles: true, cancelable: true, view: window
              }));
            } catch (_) {
              try { server.click(); } catch (_) {}
            }
            window.setTimeout(() => {
              scanServerLinks();
              if ((window.__aramLastCapturedAt || 0) > capturedBeforeClick) return;
              // Give the selected server a short chance to build its iframe or
              // issue AJAX requests before trying the next mirror.
              activateNext(index + 1);
            }, 2600);
          };
          activateNext(0);
          return;
        }

        if (window.__aramServerSelected) return;
        // Hoster pages often need one visible play/continue activation before
        // any media request exists. Click at most one clearly-labelled
        // control, and only when the page has no media/iframe yet.
        if (!window.__aramPlayActivated &&
            !document.querySelector('video, iframe[src]')) {
          const playControls = Array.from(document.querySelectorAll(
            'button, a, [role="button"], .play-button, [class*="play-btn"]'
          )).filter((el) => {
            const label = String(el.innerText || el.getAttribute('aria-label') || '')
              .trim().toLowerCase();
            const cls = String(el.className || '').toLowerCase();
            return /^(play|watch now|continue|تشغيل|مشاهدة|متابعة)$/.test(label) ||
              /(^|[-_ ])play($|[-_ ])/.test(cls);
          });
          if (playControls.length) {
            window.__aramPlayActivated = true;
            try { playControls[0].click(); } catch (_) {}
            return;
          }
        }
        const selectors = [
          'ul#episode-servers li[data-watch]',
          'ul.aplr-menu li a.aplr-link',
          '.servers a[onclick]',
          'ul#watch li[data-watch]',
          'div.embeding li[data-embed]',
          '#stream-open-link'
        ];
        for (const selector of selectors) {
          const servers = Array.from(document.querySelectorAll(selector));
          if (!servers.length) continue;
          window.__aramServerSelected = true;
          servers.slice(0, 8).forEach((server, index) => {
            window.setTimeout(() => {
              try { server.click(); } catch (_) {}
            }, index * 850);
          });
          break;
        }
      } catch (_) {}
    };

    window.__aramScanServerLinks = scanServerLinks;
    window.__aramActivateServerLinks = autoStart;
    window.__aramGetDiagnostics = () => {
      try {
        const nodes = Array.from(document.querySelectorAll('[data-server]'));
        let decodedCount = 0;
        let decodeFailedCount = 0;
        let directCount = 0;
        let externalCount = 0;
        const targetHosts = [];
        for (const node of nodes) {
          const info = parseServerPayload(node.getAttribute('data-server'));
          if (!info) {
            decodeFailedCount++;
            continue;
          }
          decodedCount++;
          const type = String(info.type || '').toLowerCase();
          let target = String(info.link || info.url || info.src || '').trim();
          if (/<iframe\b/i.test(target)) {
            const parsed = new DOMParser().parseFromString(target, 'text/html');
            target = parsed.querySelector('iframe[src]')?.getAttribute('src') || '';
          }
          if (!target) continue;
          let parsedUrl;
          try { parsedUrl = new URL(target, location.href); } catch (_) { continue; }
          if (parsedUrl.protocol !== 'http:' && parsedUrl.protocol !== 'https:') continue;
          const hasMediaExtension = /\.(m3u8?|mpd|mp4|m4v|webm|mov|mkv|ts)(?:$|\?)/i.test(parsedUrl.href);
          if (type === 'direct' || hasMediaExtension) directCount++;
          else externalCount++;
          targetHosts.push(parsedUrl.host);
        }
        return JSON.stringify({
          scriptInstalled: true,
          page: location.host + location.pathname,
          dataServerCount: nodes.length,
          serverAnchorCount: document.querySelectorAll('a.server-link').length,
          decodedCount,
          decodeFailedCount,
          directCount,
          externalCount,
          targetHosts: Array.from(new Set(targetHosts)).slice(0, 8),
          videoElements: document.querySelectorAll('video, audio, source').length,
          iframeElements: document.querySelectorAll('iframe').length,
          resourceCount: performance.getEntriesByType('resource').length
        });
      } catch (_) {
        return JSON.stringify({scriptInstalled: true, diagnosticError: true});
      }
    };

    const scan = () => {
      try {
        scanServerLinks();
        document.querySelectorAll('video, audio, source').forEach((element) => {
          const raw = element.currentSrc || element.src ||
            element.getAttribute('data-src') ||
            element.getAttribute('data-file') ||
            element.getAttribute('data-hls') || '';
          const parent = element.closest('video, audio');
          const kind = parent ? parent.tagName.toLowerCase() : element.tagName.toLowerCase();
          if (raw) candidate(raw, kind, element.getAttribute('type') || '');
        });
        document.querySelectorAll('iframe[src], iframe[data-src], iframe[data-lazy-src], [data-embed], [data-player], [data-embed-url]').forEach((element) => {
          const raw = element.getAttribute('data-src') ||
            element.getAttribute('data-lazy-src') ||
            element.getAttribute('data-embed') ||
            element.getAttribute('data-player') ||
            element.getAttribute('data-embed-url') ||
            element.getAttribute('src') || '';
          if (raw) candidate(raw, 'iframe', '');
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
            try { response.clone().text().then(inspectPayload).catch(() => {}); } catch (_) {}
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
          try {
            const payload = this.responseType === 'json'
              ? JSON.stringify(this.response)
              : this.responseText;
            inspectPayload(payload);
          } catch (_) {}
        });
        return originalSend.apply(this, args);
      };
    } catch (_) {}

    try {
      new MutationObserver(scan).observe(document.documentElement || document, {
        childList: true, subtree: true, attributes: true,
        attributeFilter: ['src', 'href', 'onclick', 'data-src', 'data-file', 'data-hls', 'data-server', 'data-url', 'data-link', 'data-embed', 'data-embed-url', 'data-watch', 'data-server-url']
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
    _probeTransport.close();
    super.dispose();
  }

  void _armDeadline() {
    _deadlineTimer?.cancel();
    _deadlineAt = DateTime.now().add(const Duration(seconds: 75));
    _deadlineTimer = Timer(const Duration(seconds: 75), () {
      unawaited(_finishDeadlineWithDiagnostics());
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
              'تهيئة البث للمشغّل الداخلي',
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
                        injectionTime:
                            UserScriptInjectionTime.AT_DOCUMENT_START,
                        forMainFrameOnly: false,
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
                    if (mounted) {
                      setState(() {
                        _loading = true;
                        _pageError = null;
                      });
                    }
                  },
                  onLoadStop: (controller, url) async {
                    if (url != null) _currentUrl = url.toString();
                    _waitingForPlayerPage = false;
                    if (mounted) setState(() => _loading = false);
                    await _inspectPage(controller);
                    _scheduleCandidateProcessing();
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
                    _waitingForPlayerPage = false;
                    setState(() {
                      _loading = false;
                      _pageError =
                          'تعذر تحميل صفحة المستضيف: ${error.description}';
                    });
                    _scheduleCandidateProcessing();
                  },
                ),
              ),
            ),
          ),
          // شاشة انتظار صامتة: مؤشر صغير فقط أثناء الفحص، وبلا أي
          // عبارة شرح؛ عند العثور على رابط يُفتح المشغّل فوراً.
          // النص يظهر فقط عند خطأ فعلي مع إعادة محاولة/عودة.
          Positioned.fill(
            child: ColoredBox(
              color: AppColors.backgroundDeep,
              child: SafeArea(
                child: Center(
                  child: _pageError == null
                      ? const SizedBox(
                          width: 36,
                          height: 36,
                          child: CircularProgressIndicator(
                            strokeWidth: 3,
                            color: AppColors.accentGold,
                          ),
                        )
                      : Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              const Icon(
                                Icons.link_off_rounded,
                                size: 42,
                                color: AppColors.warning,
                              ),
                              const SizedBox(height: 18),
                              const Text(
                                'تعذّر استخراج رابط التشغيل',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: AppColors.textPrimary,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                _pageError!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: AppColors.textMuted,
                                  fontSize: 12,
                                  height: 1.6,
                                ),
                              ),
                              const SizedBox(height: 18),
                              OutlinedButton.icon(
                                onPressed: _retry,
                                icon: const Icon(Icons.refresh_rounded),
                                label: const Text('إعادة المحاولة'),
                              ),
                              TextButton(
                                onPressed: () =>
                                    Navigator.of(context).maybePop(),
                                child: const Text('العودة'),
                              ),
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
    _attempted.clear();
    _visitedPlayerPages.clear();
    _media.clear();
    _pageDepth = 0;
    _waitingForPlayerPage = false;
    _resolved = false;
    setState(() {
      _loading = true;
      _pageError = null;
      _currentUrl = widget.initialUrl;
    });
    _armDeadline();
    _controller?.reload();
  }

  Future<void> _finishDeadlineWithDiagnostics() async {
    if (!mounted || _resolved) return;
    final diagnostics = await _collectPhoenixDiagnostics();
    if (!mounted || _resolved) return;
    final baseMessage = _media.isEmpty
        ? 'لم يكشف المصدر رابط وسائط خلال المهلة.'
        : 'لم يجتز أي رابط فحص الوسائط؛ تم رفض صفحات HTML وروابط المشغّلات غير المباشرة.';
    setState(() {
      _loading = false;
      _pageError = diagnostics == null || diagnostics.isEmpty
          ? baseMessage
          : '$baseMessage\n\nتشخيص Anime-Phoenix: $diagnostics';
    });
  }

  Future<String?> _collectPhoenixDiagnostics() async {
    try {
      final raw = await _controller?.evaluateJavascript(
        source: r'''(() => {
          if (typeof window.__aramGetDiagnostics === 'function') {
            return window.__aramGetDiagnostics();
          }
          return JSON.stringify({
            scriptInstalled: false,
            page: location.host + location.pathname,
            dataServerCount: document.querySelectorAll('[data-server]').length,
            serverAnchorCount: document.querySelectorAll('a.server-link').length,
            videoElements: document.querySelectorAll('video, audio, source').length,
            iframeElements: document.querySelectorAll('iframe').length,
            resourceCount: performance.getEntriesByType('resource').length
          });
        })()''',
      ).timeout(const Duration(seconds: 3));
      dynamic decoded = raw;
      if (decoded is String) decoded = jsonDecode(decoded);
      if (decoded is! Map) return null;
      String value(String key) => (decoded[key] ?? '-').toString();
      final page = value('page');
      final hosts = decoded['targetHosts'] is List
          ? (decoded['targetHosts'] as List)
              .map((item) => item.toString())
              .where((item) => item.isNotEmpty)
              .take(8)
              .map((item) => '\u2066$item\u2069')
              .join(', ')
          : '';
      final pageIsolated = '\u2066$page\u2069';
      final parts = <String>[
        'script=${value('scriptInstalled')}',
        'page=$pageIsolated',
        'data-server=${value('dataServerCount')}',
        'server-links=${value('serverAnchorCount')}',
        'decoded=${value('decodedCount')}',
        'decode-failed=${value('decodeFailedCount')}',
        'direct=${value('directCount')}',
        'external=${value('externalCount')}',
        'video-tags=${value('videoElements')}',
        'iframes=${value('iframeElements')}',
        'resources=${value('resourceCount')}',
      ];
      if (hosts.isNotEmpty) parts.add('hosts=$hosts');
      return parts.join(' | ');
    } catch (error) {
      return 'تعذر قراءة سجل DOM: ${error.runtimeType}';
    }
  }

  Future<void> _inspectPage(InAppWebViewController controller) async {
    try {
      final raw = await controller.evaluateJavascript(
        source: r'''(() => {
          if (typeof window.__aramScanServerLinks === 'function') {
            window.__aramScanServerLinks();
          }
          if (typeof window.__aramActivateServerLinks === 'function') {
            window.__aramActivateServerLinks();
          }
          const found = [];
          const add = (url, kind, mime) => {
            if (url) found.push({url, kind: kind || '', mime: mime || ''});
          };
          document.querySelectorAll('video, audio, source').forEach((e) => {
            add(e.currentSrc || e.src || e.getAttribute('data-src') ||
              e.getAttribute('data-file') || e.getAttribute('data-hls') || '',
              e.tagName.toLowerCase(), e.getAttribute('type') || '');
          });
          document.querySelectorAll('iframe[src], iframe[data-src], iframe[data-lazy-src], [data-embed], [data-player], [data-embed-url]').forEach((e) => {
            add(e.getAttribute('data-src') || e.getAttribute('data-lazy-src') ||
              e.getAttribute('data-embed') || e.getAttribute('data-player') ||
              e.getAttribute('data-embed-url') || e.getAttribute('src') || '',
              'iframe', '');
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
    final mediaInitiator = initiator == 'video' ||
        initiator == 'audio' ||
        initiator == 'media' ||
        initiator == 'source' ||
        initiator == 'iframe' ||
        initiator == 'server-direct';
    final mediaMime = mime.startsWith('video/') ||
        mime.contains('mpegurl') ||
        mime.contains('dash+xml');
    if (!knownExtension && !mediaInitiator && !mediaMime) {
      return;
    }

    final key = '${uri.toString()}\n$_currentUrl';
    if (!_seen.add(key) || _media.length >= 30 || !mounted) return;

    final kind = _kindFor(path, mime, uri.queryParameters);
    setState(() {
      _pageError = null;
      _loading = true;
      _media.add(
        _WebMediaCandidate(
          url: uri.toString(),
          pageUrl: _currentUrl.isEmpty ? widget.initialUrl : _currentUrl,
          kind: kind,
          initiatorType: initiator,
        ),
      );
    });
    _scheduleCandidateProcessing();
  }

  void _scheduleCandidateProcessing() {
    if (!mounted || _resolved || _processingCandidates || _media.isEmpty) {
      return;
    }
    // فوري بلا تأخير مصطنع: أول مرشح يُفحص حالاً، والبقية تنتظر
    // دورها داخل الطابور نفسه.
    _selectionTimer?.cancel();
    _selectionTimer = null;
    unawaited(_processCandidateQueue());
  }

  Future<Map<String, String>> _headersFor(_WebMediaCandidate item) async {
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
    return headers;
  }

  bool _hasMediaExtension(Uri uri) => RegExp(
        r'\.(?:m3u8?|mpd|mp4|m4v|webm|mov|mkv|ts)$',
        caseSensitive: false,
      ).hasMatch(uri.path);

  bool _isPlayerPageCandidate(_WebMediaCandidate item, Uri uri) {
    if (_hasMediaExtension(uri)) return false;
    final path = uri.path.toLowerCase();
    final playerPath = RegExp(
      r'/(?:embed|embed-|player|watch|video|stream|server|e|v|f|d)(?:[-/]|$)',
    ).hasMatch(path);
    final initiator = item.initiatorType.toLowerCase();
    return playerPath ||
        const <String>{'video', 'audio', 'media', 'source', 'iframe'}
            .contains(initiator);
  }

  Future<void> _processCandidateQueue() async {
    if (!mounted || _resolved || _processingCandidates) return;
    _processingCandidates = true;
    try {
      final currentPageCandidates = _media
          .where((item) => item.pageUrl == _currentUrl)
          .toList(growable: false);
      final otherPageCandidates = _media
          .where((item) => item.pageUrl != _currentUrl)
          .toList(growable: false);
      final pending = <_WebMediaCandidate>[
        ...currentPageCandidates,
        ...otherPageCandidates,
      ];
      for (final item in pending) {
        if (!mounted || _resolved) return;
        final deadline = _deadlineAt;
        if (deadline == null || !DateTime.now().isBefore(deadline)) return;
        final attemptKey = '${item.url}\n${item.pageUrl}';
        if (!_attempted.add(attemptKey)) continue;
        final uri = Uri.tryParse(item.url);
        if (uri == null || !uri.hasAuthority) continue;
        final headers = await _headersFor(item);
        CinemaMediaValidation? validation;
        final isHosterPage = !_hasMediaExtension(uri) &&
            item.initiatorType.toLowerCase() == 'iframe';
        try {
          if (!isHosterPage) {
            validation = await _mediaValidator
                .validate(
                  uri,
                  headers: headers,
                  explicitMedia: _hasMediaExtension(uri),
                )
                .timeout(const Duration(seconds: 12));
          }
        } catch (_) {
          validation = null;
        }

        if (validation != null) {
          var manifestIsValid = true;
          if (validation.format == CinemaStreamFormat.hls) {
            try {
              final response = await _probeTransport
                  .get(uri, headers: headers)
                  .timeout(const Duration(seconds: 12));
              manifestIsValid = response.statusCode >= 200 &&
                  response.statusCode < 400 &&
                  response.body.trimLeft().startsWith('#EXTM3U');
            } catch (_) {
              manifestIsValid = false;
            }
          } else if (validation.format == CinemaStreamFormat.dash) {
            try {
              final response = await _probeTransport
                  .get(uri, headers: headers)
                  .timeout(const Duration(seconds: 12));
              final body = response.body.toLowerCase();
              manifestIsValid = response.statusCode >= 200 &&
                  response.statusCode < 400 &&
                  (body.contains('<mpd') || body.contains(':mpd'));
            } catch (_) {
              manifestIsValid = false;
            }
          }

          final stillWithinDeadline =
              _deadlineAt != null && DateTime.now().isBefore(_deadlineAt!);
          if (manifestIsValid && stillWithinDeadline) {
            _resolved = true;
            _deadlineTimer?.cancel();
            _selectionTimer?.cancel();
            final name = validation.format == CinemaStreamFormat.hls
                ? 'قائمة بث HLS'
                : validation.format == CinemaStreamFormat.dash
                    ? 'بث MPEG-DASH'
                    : 'ملف فيديو مباشر';
            if (mounted) {
              Navigator.of(context).pop(
                WebResolvedMedia(
                  url: item.url,
                  name: name,
                  headers: Map<String, String>.unmodifiable(headers),
                ),
              );
            }
            return;
          }
        }

        // CloudStream's provider plugins pass non-media server URLs to a
        // second extractor. Mirror that hand-off by loading the hoster page
        // inside this concealed WebView and observing its actual media requests.
        if (_isPlayerPageCandidate(item, uri) &&
            _pageDepth < 12 &&
            _visitedPlayerPages.add(uri.toString())) {
          final controller = _controller;
          if (controller != null) {
            _pageDepth++;
            _waitingForPlayerPage = true;
            if (mounted) setState(() => _loading = true);
            try {
              await controller.loadUrl(
                urlRequest: URLRequest(
                  url: WebUri(item.url),
                  headers: headers,
                ),
              );
              return;
            } catch (_) {
              _waitingForPlayerPage = false;
              if (_pageDepth >= 12) break;
            }
          }
        }
      }

      final hasUntested = _media.any(
        (item) => !_attempted.contains('${item.url}\n${item.pageUrl}'),
      );
      if (!hasUntested && mounted && !_resolved) {
        setState(() {
          _loading = false;
          _pageError =
              'لم يتم العثور على رابط وسائط صالح. تم رفض صفحات HTML وروابط المشغّلات غير المباشرة.';
        });
      }
    } finally {
      _processingCandidates = false;
      if (mounted &&
          !_resolved &&
          !_waitingForPlayerPage &&
          _media.any(
              (item) => !_attempted.contains('${item.url}\n${item.pageUrl}'))) {
        _scheduleCandidateProcessing();
      }
    }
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
}

class _WebMediaCandidate {
  const _WebMediaCandidate({
    required this.url,
    required this.pageUrl,
    required this.kind,
    required this.initiatorType,
  });

  final String url;
  final String pageUrl;
  final String kind;
  final String initiatorType;
}
