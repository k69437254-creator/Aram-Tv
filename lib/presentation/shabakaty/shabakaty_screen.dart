import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../core/theme/app_theme.dart';
import '../../services/cinema/cinema_catalog_connectors.dart';
import '../cinema/cinema_player_screen.dart';

/// Shabakaty integration hosted inside Aram TV.
///
/// The official page is used for catalogue navigation, while detectable direct
/// HLS/DASH/MP4 sources are handed to Aram TV's native CinemaPlayerScreen.
/// The site's own subtitles are passed to the native player when an external
/// VTT/SRT track is exposed by the page. No player URL is fabricated.
class ShabakatyScreen extends StatefulWidget {
  const ShabakatyScreen({super.key, required this.isTv});

  final bool isTv;

  static const String homeUrl = 'https://cinemana.shabakaty.com/home';

  static final ValueNotifier<bool> phoneBottomBarVisible =
      ValueNotifier<bool>(true);
  static final ValueNotifier<bool> tvRailVisible = ValueNotifier<bool>(true);

  @override
  State<ShabakatyScreen> createState() => _ShabakatyScreenState();
}

class _ShabakatyScreenState extends State<ShabakatyScreen> {
  static const Set<String> _blockedAdHosts = <String>{
    'doubleclick.net',
    'googlesyndication.com',
    'googleadservices.com',
    'adservice.google.com',
    'adnxs.com',
    'taboola.com',
    'outbrain.com',
    'popads.net',
    'popcash.net',
    'exoclick.com',
    'propellerads.com',
    'adsterra.com',
    'criteo.com',
    'moatads.com',
    'adroll.com',
    'amazon-adsystem.com',
  };

  InAppWebViewController? _controller;
  Timer? _catalogRefreshTimer;
  Timer? _nativeLaunchTimer;
  Timer? _playIntentExpiryTimer;
  String _currentUrl = ShabakatyScreen.homeUrl;
  String _currentTitle = 'شبكتي';
  bool _loading = true;
  bool _isFullscreen = false;
  bool _refreshing = false;
  bool _nativePlaybackPending = false;
  bool _launchingNativePlayer = false;
  bool _nativePlaybackFailed = false;
  double _progress = 0;
  double _refreshScrollY = 0;
  String? _errorMessage;
  String? _subtitleUrl;
  int? _skipIntroStartMilliseconds;
  int? _skipIntroEndMilliseconds;
  final Map<String, _ShabakatyMediaCandidate> _mediaCandidates =
      <String, _ShabakatyMediaCandidate>{};

  static const String _siteEnhancementScript = r'''(() => {
    if (window.__aramShabakatyBridgeInstalled) return true;
    window.__aramShabakatyBridgeInstalled = true;

    const styleId = 'aram-shabakaty-ad-cleanup';
    const css = `
      iframe[src*="doubleclick.net"], iframe[src*="googlesyndication.com"],
      iframe[src*="googleadservices.com"], iframe[src*="taboola.com"],
      iframe[src*="outbrain.com"], iframe[src*="exoclick.com"],
      iframe[src*="popads.net"], iframe[src*="propellerads.com"],
      .adsbygoogle, .ad-container, .ad-banner, .advertisement,
      .advertising, [data-ad-slot], [id^="google_ads_"],
      [class~="ad-slot"], [class~="ad-banner"], [class~="advertisement"] {
        display: none !important; visibility: hidden !important;
        pointer-events: none !important; max-height: 0 !important;
      }
    `;
    if (!document.getElementById(styleId)) {
      const style = document.createElement('style');
      style.id = styleId;
      style.textContent = css;
      (document.head || document.documentElement).appendChild(style);
    }

    const looksLikeMedia = (raw) => {
      try {
        const u = new URL(raw, location.href);
        const p = u.pathname.toLowerCase();
        const q = (u.search || '').toLowerCase();
        return /\.(m3u8|mpd|mp4|m4v|webm|mov)(?:$)/i.test(p) ||
          /(?:format|type|mime)=?(?:hls|dash|mpegurl|mp4|video)/i.test(q);
      } catch (_) { return false; }
    };
    const collect = () => {
      const out = [], seen = new Set();
      const add = (raw) => {
        try {
          const u = new URL(raw, location.href).href;
          if (!seen.has(u) && looksLikeMedia(u)) { seen.add(u); out.push(u); }
        } catch (_) {}
      };
      document.querySelectorAll('video, video source, source[type*="video"], source[type*="mpegurl"]')
        .forEach((el) => add(el.currentSrc || el.src || el.getAttribute('src') || ''));
      return out.slice(0, 16);
    };
    const subtitle = () => {
      const tracks = Array.from(document.querySelectorAll('video track[src], track[kind="subtitles"][src], track[kind="captions"][src]'));
      if (!tracks.length) return '';
      const ranked = tracks.sort((a, b) => {
        const rank = (t) => /^(ar|ara|arabic)(-|$)/i.test(t.srclang || '') ? 0 :
          /^(en|eng|english)(-|$)/i.test(t.srclang || '') ? 1 : 2;
        return rank(a) - rank(b);
      });
      return ranked[0].src || '';
    };
    const title = () => {
      const h = document.querySelector('h1, [itemprop="name"]');
      return (h && h.textContent && h.textContent.trim()) ||
        document.querySelector('meta[property="og:title"]')?.content ||
        document.title || 'شبكتي';
    };
    const timeMs = (raw) => {
      if (raw == null || raw === '') return null;
      const value = String(raw).trim();
      if (/^\d{1,2}:\d{2}(?::\d{2})?(?:[.,]\d+)?$/.test(value)) {
        const parts = value.replace(',', '.').split(':');
        let seconds = 0;
        for (const part of parts) seconds = seconds * 60 + Number(part);
        return Number.isFinite(seconds) ? Math.round(seconds * 1000) : null;
      }
      const n = Number(value);
      if (!Number.isFinite(n) || n < 0) return null;
      return Math.round(n > 100000 ? n : n * 1000);
    };
    const skipIntro = () => {
      const nodes = Array.from(document.querySelectorAll('[data-skip-intro-start], [data-intro-start], [data-skip-start], [data-intro-start-time], [data-skip-intro-end], [data-intro-end], [data-skip-end], [data-intro-end-time]'));
      const node = nodes.find((el) => {
        const start = el.getAttribute('data-skip-intro-start') || el.getAttribute('data-intro-start') || el.getAttribute('data-skip-start') || el.getAttribute('data-intro-start-time');
        const end = el.getAttribute('data-skip-intro-end') || el.getAttribute('data-intro-end') || el.getAttribute('data-skip-end') || el.getAttribute('data-intro-end-time');
        return start != null && end != null;
      });
      if (!node) return {startMs: null, endMs: null};
      const start = timeMs(node.getAttribute('data-skip-intro-start') || node.getAttribute('data-intro-start') || node.getAttribute('data-skip-start') || node.getAttribute('data-intro-start-time'));
      const end = timeMs(node.getAttribute('data-skip-intro-end') || node.getAttribute('data-intro-end') || node.getAttribute('data-skip-end') || node.getAttribute('data-intro-end-time'));
      return start != null && end != null && end > start ? {startMs: start, endMs: end} : {startMs: null, endMs: null};
    };
    const send = (kind) => {
      try {
        const skip = skipIntro();
        window.flutter_inappwebview.callHandler('aramShabakatyBridge', {
          kind, title: title(), media: collect(), subtitleUrl: subtitle(),
          skipIntroStartMs: skip.startMs, skipIntroEndMs: skip.endMs,
          url: location.href
        });
      } catch (_) {}
    };

    let lastPlayClick = 0;
    document.addEventListener('click', (event) => {
      const target = event.target && event.target.closest ?
        event.target.closest('button, a, [role="button"], video, [class*="play"], [aria-label], [title]') : null;
      if (!target) return;
      const label = [target.innerText, target.textContent, target.getAttribute('aria-label'),
        target.getAttribute('title'), target.getAttribute('data-action'),
        target.className].filter(Boolean).join(' ').toLowerCase();
      const playControl = target.tagName === 'VIDEO' ||
        /\b(play|watch|stream|episode)\b|مشاهدة|تشغيل|ابدأ المشاهدة|عرض الحلقة|شاهد الآن|ابدأ/.test(label);
      if (playControl) {
        lastPlayClick = Date.now();
        send('play');
      }
    }, true);

    document.addEventListener('playing', (event) => {
      if (event.target && /^(VIDEO|AUDIO)$/.test(event.target.tagName || '') &&
          Date.now() - lastPlayClick < 10000) send('play');
    }, true);

    const observer = new MutationObserver(() => {
      if (!document.getElementById(styleId) && document.documentElement) {
        const style = document.createElement('style');
        style.id = styleId; style.textContent = css;
        (document.head || document.documentElement).appendChild(style);
      }
    });
    observer.observe(document.documentElement, {childList: true, subtree: true});
    send('state');
    return true;
  })()''';

  static const String _pageMediaScript = r'''(() => {
    const out = [], seen = new Set();
    const add = (raw) => {
      try {
        const u = new URL(raw, location.href).href;
        const p = new URL(u).pathname.toLowerCase();
        if (/\.(m3u8|mpd|mp4|m4v|webm|mov)$/.test(p) && !seen.has(u)) {
          seen.add(u); out.push(u);
        }
      } catch (_) {}
    };
    document.querySelectorAll('video, video source, source[type*="video"], source[type*="mpegurl"]')
      .forEach((el) => add(el.currentSrc || el.src || el.getAttribute('src') || ''));
    const tracks = Array.from(document.querySelectorAll('video track[src], track[kind="subtitles"][src], track[kind="captions"][src]'));
      const ranked = tracks.sort((a,b) => {
        const rank = (t) => /^(ar|ara|arabic)(-|$)/i.test(t.srclang || '') ? 0 :
          /^(en|eng|english)(-|$)/i.test(t.srclang || '') ? 1 : 2;
        return rank(a) - rank(b);
      });
    const timeMs = (raw) => {
      if (raw == null || raw === '') return null;
      const value = String(raw).trim();
      if (/^\d{1,2}:\d{2}(?::\d{2})?(?:[.,]\d+)?$/.test(value)) {
        const parts = value.replace(',', '.').split(':');
        let seconds = 0;
        for (const part of parts) seconds = seconds * 60 + Number(part);
        return Number.isFinite(seconds) ? Math.round(seconds * 1000) : null;
      }
      const n = Number(value);
      if (!Number.isFinite(n) || n < 0) return null;
      return Math.round(n > 100000 ? n : n * 1000);
    };
    const nodes = Array.from(document.querySelectorAll('[data-skip-intro-start], [data-intro-start], [data-skip-start], [data-intro-start-time], [data-skip-intro-end], [data-intro-end], [data-skip-end], [data-intro-end-time]'));
    const node = nodes.find((el) => (el.getAttribute('data-skip-intro-start') || el.getAttribute('data-intro-start') || el.getAttribute('data-skip-start') || el.getAttribute('data-intro-start-time')) != null && (el.getAttribute('data-skip-intro-end') || el.getAttribute('data-intro-end') || el.getAttribute('data-skip-end') || el.getAttribute('data-intro-end-time')) != null);
    const startMs = node ? timeMs(node.getAttribute('data-skip-intro-start') || node.getAttribute('data-intro-start') || node.getAttribute('data-skip-start') || node.getAttribute('data-intro-start-time')) : null;
    const endMs = node ? timeMs(node.getAttribute('data-skip-intro-end') || node.getAttribute('data-intro-end') || node.getAttribute('data-skip-end') || node.getAttribute('data-intro-end-time')) : null;
    return JSON.stringify({media: out.slice(0,16), subtitleUrl: ranked[0]?.src || '', skipIntroStartMs: startMs, skipIntroEndMs: endMs});
  })()''';

  @override
  void initState() {
    super.initState();
    _syncShellVisibility(_currentUrl);
    _catalogRefreshTimer = Timer.periodic(
      const Duration(minutes: 5),
      (_) => unawaited(_refreshCatalogIfSafe()),
    );
  }

  @override
  void dispose() {
    _catalogRefreshTimer?.cancel();
    _nativeLaunchTimer?.cancel();
    _playIntentExpiryTimer?.cancel();
    ShabakatyScreen.phoneBottomBarVisible.value = true;
    ShabakatyScreen.tvRailVisible.value = true;
    if (_isFullscreen) unawaited(_restoreSystemChrome());
    super.dispose();
  }

  bool _isAdHost(String host) {
    final normalized = host.toLowerCase().replaceFirst(RegExp(r'\.$'), '');
    return _blockedAdHosts.any(
      (domain) => normalized == domain || normalized.endsWith('.$domain'),
    );
  }

  bool _isMediaUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) {
      return false;
    }
    final path = uri.path.toLowerCase();
    final query = uri.query.toLowerCase();
    return const <String>[
          '.m3u8', '.mpd', '.mp4', '.m4v', '.webm', '.mov',
        ].any(path.endsWith) ||
        RegExp(r'(?:format|type|mime)=(?:hls|dash|mpegurl|mp4|video)',
                caseSensitive: false)
            .hasMatch(query);
  }

  bool _isSubtitleUrl(String rawUrl) {
    final path = Uri.tryParse(rawUrl)?.path.toLowerCase() ?? '';
    return path.endsWith('.vtt') || path.endsWith('.srt');
  }

  bool _isPlaybackUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return false;
    const segments = <String>{'watch', 'play', 'episode', 'stream', 'player'};
    return uri.pathSegments.any((segment) => segments.contains(segment.toLowerCase()));
  }

  bool _isRefreshableCatalogUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return false;
    return uri.path == '/home' || uri.path == '/' ||
        uri.path.toLowerCase().contains('/category') ||
        uri.path.toLowerCase().contains('/catalog') ||
        uri.path.toLowerCase().contains('/movies') ||
        uri.path.toLowerCase().contains('/series') ||
        uri.path.toLowerCase().contains('/anime');
  }

  void _syncShellVisibility(String rawUrl) {
    final visible = !_isFullscreen && !_isPlaybackUrl(rawUrl);
    final notifier = widget.isTv
        ? ShabakatyScreen.tvRailVisible
        : ShabakatyScreen.phoneBottomBarVisible;
    if (notifier.value != visible) notifier.value = visible;
  }

  void _onWebViewPointerDown(PointerDownEvent _) {
    // Avoid arming playback for ordinary catalogue scrolling/taps. The native
    // bridge handles same-page play controls; this is only a fallback on known
    // episode/player routes where the video may live in a cross-origin iframe.
    if (_isPlaybackUrl(_currentUrl)) _armNativePlayback();
  }

  void _armNativePlayback() {
    if (_launchingNativePlayer || !mounted) return;
    if (!_nativePlaybackPending) {
      _nativePlaybackPending = true;
      if (_nativePlaybackFailed && mounted) {
        setState(() => _nativePlaybackFailed = false);
      } else {
        _nativePlaybackFailed = false;
      }
    }
    _playIntentExpiryTimer?.cancel();
    _playIntentExpiryTimer = Timer(const Duration(seconds: 12), () {
      if (!mounted || _launchingNativePlayer) return;
      if (_mediaCandidates.isEmpty) {
        // Never silently leave the user in an HTML video player when the
        // site does not expose a direct stream URL to the native player.
        unawaited(_controller?.evaluateJavascript(source: '''(() => {
          document.querySelectorAll('video,audio').forEach((media) => { try { media.pause(); } catch (_) {} });
          document.querySelectorAll('iframe').forEach((frame) => {
            if (/player|watch|stream|video|embed/i.test(frame.src || '')) {
              try { frame.src = 'about:blank'; } catch (_) {}
            }
          });
          return true;
        })()'''));
        setState(() => _nativePlaybackFailed = true);
      }
      _nativePlaybackPending = false;
    });
    _scheduleNativeLaunchIfReady();
  }

  void _handleBridgeMessage(dynamic raw) {
    final dynamic decoded = _decodeBridgeValue(raw);
    if (decoded is! Map) return;
    final map = Map<String, dynamic>.from(decoded);
    if (map['kind'] == 'play') _armNativePlayback();
    final title = (map['title'] ?? '').toString().trim();
    if (title.isNotEmpty && title.length < 220 && title != _currentTitle && mounted) {
      setState(() => _currentTitle = title);
    }
    final startValue = map['skipIntroStartMs'];
    final endValue = map['skipIntroEndMs'];
    final startMs = startValue is num ? startValue.round() : int.tryParse('$startValue');
    final endMs = endValue is num ? endValue.round() : int.tryParse('$endValue');
    if (startMs != null && endMs != null && startMs >= 0 && endMs > startMs) {
      _skipIntroStartMilliseconds = startMs;
      _skipIntroEndMilliseconds = endMs;
    }
    final subtitle = (map['subtitleUrl'] ?? '').toString().trim();
    if (_isSubtitleUrl(subtitle)) _subtitleUrl = subtitle;
    final media = map['media'];
    if (media is List) {
      for (final item in media) {
        _captureMedia(item.toString());
      }
    }
  }

  void _captureMedia(String rawUrl) {
    if (_isSubtitleUrl(rawUrl)) {
      _subtitleUrl ??= rawUrl;
      return;
    }
    if (!_isMediaUrl(rawUrl)) return;
    if (Uri.tryParse(rawUrl) == null) return;
    _mediaCandidates.putIfAbsent(rawUrl, () => _ShabakatyMediaCandidate(
      url: rawUrl,
      // Avoid showing any page address in Aram's native player.
      title: _currentTitle,
    ));
    if (_nativePlaybackPending) _scheduleNativeLaunchIfReady();
  }

  void _scheduleNativeLaunchIfReady() {
    if (!_nativePlaybackPending || _mediaCandidates.isEmpty ||
        _launchingNativePlayer || !mounted) return;
    _nativeLaunchTimer?.cancel();
    _nativeLaunchTimer = Timer(const Duration(milliseconds: 650), () {
      unawaited(_launchNativePlayer());
    });
  }

  int _mediaPriority(_ShabakatyMediaCandidate candidate) {
    final path = Uri.tryParse(candidate.url)?.path.toLowerCase() ?? '';
    if (path.endsWith('.m3u8') &&
        RegExp(r'(master|index|playlist|manifest|hls)', caseSensitive: false)
            .hasMatch(path)) return 0;
    if (path.endsWith('.m3u8')) return 1;
    if (path.endsWith('.mpd')) return 2;
    return 3;
  }

  CinemaStreamFormat _streamFormatFor(String rawUrl) {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return CinemaStreamFormat.progressive;
    final path = uri.path.toLowerCase();
    final query = uri.query.toLowerCase();
    if (path.endsWith('.m3u8') ||
        query.contains('format=hls') ||
        query.contains('type=hls') ||
        query.contains('mime=application/vnd.apple.mpegurl')) {
      return CinemaStreamFormat.hls;
    }
    if (path.endsWith('.mpd') ||
        query.contains('format=dash') ||
        query.contains('type=dash') ||
        query.contains('mime=application/dash+xml')) {
      return CinemaStreamFormat.dash;
    }
    return CinemaStreamFormat.progressive;
  }

  int? _qualityFor(String rawUrl) {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return null;
    final candidates = <String>[
      uri.path,
      uri.query,
      uri.fragment,
    ].join(' ').toLowerCase();
    final match = RegExp(
      r'(?:^|[^0-9])(2160|1440|1080|960|900|864|720|576|540|480|360|240)(?:p|px)?(?:[^0-9]|$)',
    ).firstMatch(candidates);
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  String _candidateName(String rawUrl, int fallbackIndex) {
    final quality = _qualityFor(rawUrl);
    if (quality != null) return '$quality' + 'p';
    final format = _streamFormatFor(rawUrl);
    final formatName = switch (format) {
      CinemaStreamFormat.hls => 'HLS',
      CinemaStreamFormat.dash => 'DASH',
      CinemaStreamFormat.progressive => 'فيديو مباشر',
    };
    return '$formatName • مصدر بديل $fallbackIndex';
  }

  Future<Map<String, String>> _headersFor(String mediaUrl) async {
    final headers = <String, String>{'Referer': _currentUrl};
    final pageUri = Uri.tryParse(_currentUrl);
    if (pageUri != null) headers['Origin'] = pageUri.origin;
    try {
      final rawAgent = await _controller?.evaluateJavascript(source: 'navigator.userAgent');
      final agent = rawAgent?.toString().replaceAll('"', '').trim() ?? '';
      if (agent.isNotEmpty) headers['User-Agent'] = agent;
    } catch (_) {}
    try {
      final cookies = await CookieManager.instance().getCookies(url: WebUri(mediaUrl));
      if (cookies.isNotEmpty) {
        headers['Cookie'] = cookies.map((cookie) => '${cookie.name}=${cookie.value}').join('; ');
      }
    } catch (_) {}
    return headers;
  }

  Future<void> _launchNativePlayer() async {
    if (!_nativePlaybackPending || _launchingNativePlayer ||
        _mediaCandidates.isEmpty || !mounted) return;
    _launchingNativePlayer = true;
    _nativePlaybackPending = false;
    _playIntentExpiryTimer?.cancel();
    final candidates = _mediaCandidates.values.toList()
      ..sort((a, b) => _mediaPriority(a).compareTo(_mediaPriority(b)));
    final selected = candidates.first;
    final controller = _controller;
    try {
      // Stop any HTML video/audio before opening Aram's native player.
      await controller?.evaluateJavascript(source: '''(() => {
        document.querySelectorAll('video,audio').forEach((media) => {
          try { media.pause(); media.currentTime = media.currentTime; } catch (_) {}
        });
        return true;
      })()''');
      final headers = await _headersFor(selected.url);
      final fallbackUrls = <String>[];
      final fallbackSources = <CinemaStreamSource>[];
      for (var index = 1; index < candidates.length; index++) {
        final candidate = candidates[index];
        final quality = _qualityFor(candidate.url);
        if (quality == null) {
          fallbackUrls.add(candidate.url);
          continue;
        }
        fallbackSources.add(CinemaStreamSource(
          name: _candidateName(candidate.url, index + 1),
          url: candidate.url,
          format: _streamFormatFor(candidate.url),
          headers: await _headersFor(candidate.url),
          quality: quality,
        ));
      }
      final subtitleHeaders = _subtitleUrl == null
          ? headers
          : await _headersFor(_subtitleUrl!);
      if (!mounted) return;
      await Navigator.of(context).push<void>(MaterialPageRoute<void>(
        builder: (_) => CinemaPlayerScreen(
          title: selected.title.isEmpty ? 'شبكتي' : selected.title,
          streamUrl: selected.url,
          streamFormat: _streamFormatFor(selected.url),
          streamQuality: _qualityFor(selected.url),
          fallbackUrls: fallbackUrls,
          fallbackSources: fallbackSources,
          headers: headers,
          externalSubtitleUrl: _subtitleUrl,
          externalSubtitleHeaders: subtitleHeaders,
          skipIntroStartMilliseconds: _skipIntroStartMilliseconds,
          skipIntroEndMilliseconds: _skipIntroEndMilliseconds,
        ),
      ));
      if (!mounted) return;
      setState(() {
        _nativePlaybackFailed = false;
        _mediaCandidates.clear();
      });
    } catch (error) {
      if (mounted) {
        setState(() => _nativePlaybackFailed = true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر فتح مشغّل أرام لهذا المصدر: $error')),
        );
      }
    } finally {
      _launchingNativePlayer = false;
      if (mounted) _syncShellVisibility(_currentUrl);
    }
  }

  Future<void> _refreshCatalogIfSafe() async {
    final controller = _controller;
    if (!mounted || controller == null || _loading || _isFullscreen ||
        _nativePlaybackPending || _launchingNativePlayer ||
        !_isRefreshableCatalogUrl(_currentUrl)) return;
    try {
      final url = await controller.getUrl();
      if (url == null || !_isRefreshableCatalogUrl(url.toString())) return;
      final busy = await controller.evaluateJavascript(source: r'''(() => {
        const active = document.activeElement;
        const editing = !!active && (active.tagName === 'INPUT' || active.tagName === 'TEXTAREA' || active.isContentEditable);
        const playing = Array.from(document.querySelectorAll('video,audio')).some((el) => !el.paused && !el.ended);
        const embeddedPlayer = Array.from(document.querySelectorAll('iframe')).some((el) => /player|watch|stream|video|embed/i.test(el.src || ''));
        return editing || playing || embeddedPlayer;
      })()''');
      if (busy == true || busy.toString().trim().toLowerCase() == 'true') return;
      final scrollValue = await controller.evaluateJavascript(
        source: 'window.scrollY || document.documentElement.scrollTop || 0',
      );
      _refreshScrollY = scrollValue is num ? scrollValue.toDouble() :
          double.tryParse(scrollValue?.toString() ?? '') ?? 0;
      _refreshing = true;
      await controller.reload();
    } catch (_) {
      // A transient network/JavaScript failure must not break the catalogue.
    }
  }

  Future<void> _goHome() async {
    final controller = _controller;
    if (controller == null) return;
    _nativePlaybackFailed = false;
    await controller.loadUrl(urlRequest: URLRequest(url: WebUri(ShabakatyScreen.homeUrl)));
  }

  Future<void> _goBack() async {
    final controller = _controller;
    if (controller == null) return;
    try {
      if (await controller.canGoBack()) {
        await controller.goBack();
      } else {
        await _goHome();
      }
    } catch (_) {
      await _goHome();
    }
  }

  Future<void> _reload() async {
    final controller = _controller;
    if (controller == null) return;
    setState(() {
      _loading = true;
      _progress = 0;
      _errorMessage = null;
    });
    await controller.reload();
  }

  Future<void> _setFullscreen(bool value) async {
    if (_isFullscreen == value) return;
    if (mounted) setState(() => _isFullscreen = value);
    _syncShellVisibility(_currentUrl);
    try {
      if (value) {
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
        if (!widget.isTv) {
          await SystemChrome.setPreferredOrientations(const <DeviceOrientation>[
            DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight,
          ]);
        }
      } else {
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
        if (!widget.isTv) {
          await SystemChrome.setPreferredOrientations(const <DeviceOrientation>[
            DeviceOrientation.portraitUp,
          ]);
        }
      }
    } catch (_) {}
  }

  Future<void> _restoreSystemChrome() async {
    try {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      if (!widget.isTv) {
        await SystemChrome.setPreferredOrientations(const <DeviceOrientation>[
          DeviceOrientation.portraitUp,
        ]);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final reservePhoneNavigation = !widget.isTv && !_isFullscreen &&
        !_isPlaybackUrl(_currentUrl);
    return Scaffold(
      backgroundColor: AppColors.backgroundDeep,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            if (!_isFullscreen) _buildToolbar(),
            if (_loading || _progress < 1)
              LinearProgressIndicator(
                value: _loading ? (_progress > 0 ? _progress : null) : _progress,
                minHeight: 2,
                color: AppColors.accentPrimary,
                backgroundColor: Colors.white10,
              ),
            if (_errorMessage != null)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.danger.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.danger.withOpacity(0.4)),
                ),
                child: Row(children: <Widget>[
                  const Icon(Icons.wifi_off_rounded, color: AppColors.danger, size: 20),
                  const SizedBox(width: 8),
                  Expanded(child: Text(_errorMessage!, style: const TextStyle(color: AppColors.textPrimary, fontSize: 12))),
                  TextButton(onPressed: _reload, child: const Text('إعادة')),
                ]),
              ),
            if (_nativePlaybackFailed)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.warning.withOpacity(0.10),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.warning.withOpacity(0.35)),
                ),
                child: const Text(
                  'لم يوفّر المصدر رابط فيديو مباشرًا متوافقًا مع مشغّل أرام لهذه المحاولة. حاول اختيار الحلقة ثم تشغيلها مجددًا.',
                  style: TextStyle(color: AppColors.textPrimary, fontSize: 12),
                ),
              ),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(bottom: reservePhoneNavigation ? 82 : 0),
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: _onWebViewPointerDown,
                  child: InAppWebView(
                    initialUrlRequest: URLRequest(url: WebUri(ShabakatyScreen.homeUrl)),
                    initialSettings: InAppWebViewSettings(
                      javaScriptEnabled: true,
                      domStorageEnabled: true,
                      thirdPartyCookiesEnabled: true,
                      mediaPlaybackRequiresUserGesture: true,
                      allowsInlineMediaPlayback: true,
                      supportMultipleWindows: false,
                      javaScriptCanOpenWindowsAutomatically: false,
                      useShouldOverrideUrlLoading: true,
                      useShouldInterceptRequest: true,
                      cacheEnabled: true,
                      transparentBackground: false,
                    ),
                    onWebViewCreated: (controller) {
                      _controller = controller;
                      controller.addJavaScriptHandler(
                        handlerName: 'aramShabakatyBridge',
                        callback: (args) {
                          if (args.isNotEmpty) _handleBridgeMessage(args.first);
                          return true;
                        },
                      );
                    },
                    shouldOverrideUrlLoading: (controller, action) async {
                      final target = Uri.tryParse(action.request.url?.toString() ?? '');
                      if (target == null || (target.scheme != 'https' && target.scheme != 'http')) {
                        return NavigationActionPolicy.CANCEL;
                      }
                      // Keep HTTP(S) navigation inside this app-owned view;
                      // non-web schemes cannot escape to other applications.
                      return NavigationActionPolicy.ALLOW;
                    },
                    shouldInterceptRequest: (controller, request) async {
                      final uri = Uri.tryParse(request.url.toString());
                      if (uri != null && _isAdHost(uri.host)) {
                        return WebResourceResponse(
                          data: Uint8List(0),
                          contentType: 'text/plain',
                          contentEncoding: 'utf-8',
                          statusCode: 204,
                          reasonPhrase: 'No Content',
                          headers: const <String, String>{'Cache-Control': 'no-store'},
                        );
                      }
                      return null;
                    },
                    onLoadStart: (controller, url) {
                      if (!mounted) return;
                      final next = url?.toString();
                      if (next != null && next.isNotEmpty && next != _currentUrl) {
                        _currentUrl = next;
                        _subtitleUrl = null;
                        _skipIntroStartMilliseconds = null;
                        _skipIntroEndMilliseconds = null;
                        if (!_nativePlaybackPending) _mediaCandidates.clear();
                      }
                      setState(() {
                        _loading = true;
                        _progress = 0;
                        _errorMessage = null;
                      });
                      _syncShellVisibility(_currentUrl);
                    },
                    onProgressChanged: (controller, progress) {
                      if (mounted) setState(() => _progress = progress.clamp(0, 100) / 100.0);
                    },
                    onLoadStop: (controller, url) async {
                      if (!mounted) return;
                      if (url != null) _currentUrl = url.toString();
                      setState(() {
                        _loading = false;
                        _progress = 1;
                      });
                      _syncShellVisibility(_currentUrl);
                      try {
                        await controller.evaluateJavascript(source: _siteEnhancementScript);
                        final raw = await controller.evaluateJavascript(source: _pageMediaScript);
                        final parsed = _decodeBridgeValue(raw);
                        if (parsed is Map) {
                          final media = parsed['media'];
                          if (media is List) {
                            for (final item in media) _captureMedia(item.toString());
                          }
                          final subtitle = (parsed['subtitleUrl'] ?? '').toString();
                          if (_isSubtitleUrl(subtitle)) _subtitleUrl = subtitle;
                          final startValue = parsed['skipIntroStartMs'];
                          final endValue = parsed['skipIntroEndMs'];
                          final startMs = startValue is num ? startValue.round() : int.tryParse('$startValue');
                          final endMs = endValue is num ? endValue.round() : int.tryParse('$endValue');
                          if (startMs != null && endMs != null && startMs >= 0 && endMs > startMs) {
                            _skipIntroStartMilliseconds = startMs;
                            _skipIntroEndMilliseconds = endMs;
                          }
                        }
                      } catch (_) {}
                      if (_refreshing) {
                        _refreshing = false;
                        try {
                          await controller.evaluateJavascript(
                            source: 'window.scrollTo(0, ${_refreshScrollY.toStringAsFixed(0)});',
                          );
                        } catch (_) {}
                      }
                    },
                    onUpdateVisitedHistory: (controller, url, isReload) {
                      if (url == null) return;
                      _currentUrl = url.toString();
                      _syncShellVisibility(_currentUrl);
                    },
                    onLoadResource: (controller, resource) {
                      _captureMedia(resource.url?.toString() ?? '');
                    },
                    onEnterFullscreen: (controller) => unawaited(_setFullscreen(true)),
                    onExitFullscreen: (controller) => unawaited(_setFullscreen(false)),
                    onReceivedError: (controller, request, error) {
                      if (!mounted || request.isForMainFrame != true) return;
                      setState(() {
                        _loading = false;
                        _errorMessage = 'تعذر تحميل شبكتي: ${error.description}';
                      });
                    },
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  dynamic _decodeBridgeValue(dynamic raw) {
    if (raw is Map || raw is List) return raw;
    if (raw is String) {
      try { return jsonDecode(raw); } catch (_) { return null; }
    }
    return null;
  }

  Widget _buildToolbar() {
    return Container(
      height: 58,
      padding: const EdgeInsetsDirectional.fromSTEB(14, 4, 10, 4),
      decoration: BoxDecoration(
        color: AppColors.backgroundPanel,
        border: Border(bottom: BorderSide(color: AppColors.goldHairline.withOpacity(0.28))),
      ),
      child: Row(children: <Widget>[
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: AppColors.accentPrimary.withOpacity(0.14),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.accentPrimary.withOpacity(0.3)),
          ),
          child: const Icon(Icons.movie_filter_rounded, color: AppColors.accentGold, size: 22),
        ),
        const SizedBox(width: 10),
        const Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('شبكتي', style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w800, fontSize: 15)),
              SizedBox(height: 1),
              Text('أفلام • مسلسلات • أنمي', style: TextStyle(color: AppColors.textMuted, fontSize: 10)),
            ],
          ),
        ),
        IconButton(tooltip: 'الرئيسية داخل شبكتي', onPressed: _goHome, icon: const Icon(Icons.home_rounded), color: AppColors.textPrimary),
        IconButton(tooltip: 'تحديث المحتوى', onPressed: _reload, icon: const Icon(Icons.refresh_rounded), color: AppColors.textPrimary),
        IconButton(tooltip: 'الرجوع', onPressed: _goBack, icon: const Icon(Icons.arrow_back_rounded), color: AppColors.textPrimary),
      ]),
    );
  }
}

class _ShabakatyMediaCandidate {
  const _ShabakatyMediaCandidate({required this.url, required this.title});
  final String url;
  final String title;
}
