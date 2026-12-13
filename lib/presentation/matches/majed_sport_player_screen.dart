import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../services/sports/majed_sport_ad_filter.dart';

class MajedSportPlayerScreen extends StatefulWidget {
  const MajedSportPlayerScreen({
    super.key,
    required this.playerUri,
    required this.matchTitle,
    this.isTv = false,
  });

  final Uri playerUri;
  final String matchTitle;
  final bool isTv;

  @override
  State<MajedSportPlayerScreen> createState() =>
      _MajedSportPlayerScreenState();
}

class _MajedSportPlayerScreenState extends State<MajedSportPlayerScreen> {
  final MajedSportAdFilter _adFilter = MajedSportAdFilter.instance;
  InAppWebViewController? _controller;
  Timer? _autoplayTimer;
  Timer? _stateTimer;
  Timer? _playbackHintTimer;

  bool _webViewReady = false;
  bool _loading = true;
  bool _failed = false;
  bool _playing = false;
  // Only show a delayed-start warning when the page exposes a recognizable
  // media player. Cross-origin frames can play video without exposing media state.
  bool _playerStateKnown = false;
  bool _showPlaybackHint = false;
  bool _landscape = false;
  int _autoplayAttempts = 0;
  int _blockedRequests = 0;
  List<int> _servers = const [1, 2];
  List<Map<String, dynamic>> _qualities = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_preparePlayerSurface());
    // Network rules are initialized in parallel. They never delay WebView creation.
    unawaited(_adFilter.initialize());
  }

  Future<void> _preparePlayerSurface() async {
    try {
      if (!widget.isTv) {
        await SystemChrome.setPreferredOrientations(const [
          DeviceOrientation.portraitUp,
          DeviceOrientation.portraitDown,
        ]);
      }
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      // Start in portrait. The viewer can rotate to landscape using the control.
      await Future<void>.delayed(const Duration(milliseconds: 450));
      await WidgetsBinding.instance.endOfFrame;
    } catch (_) {
      // Continue with the current orientation if the platform refuses it.
    }
    if (mounted) setState(() => _webViewReady = true);
  }

  Future<void> _restoreSystemUi() async {
    try {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    } catch (_) {
      // Keep navigation safe if the launcher rejects orientation restoration.
    }
  }

  @override
  void dispose() {
    _autoplayTimer?.cancel();
    _stateTimer?.cancel();
    _playbackHintTimer?.cancel();
    unawaited(_restoreSystemUi());
    super.dispose();
  }

  WebResourceResponse _emptyBlockedResponse() => WebResourceResponse(
        contentType: 'text/plain',
        contentEncoding: 'utf-8',
        data: Uint8List(0),
        statusCode: 204,
        reasonPhrase: 'No Content',
        headers: const {'Cache-Control': 'no-store'},
      );

  String _headerValue(Map<String, String>? headers, String wanted) {
    if (headers == null) return '';
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == wanted.toLowerCase()) return entry.value;
    }
    return '';
  }

  bool _isHtmlDocumentRequest(WebResourceRequest request) {
    final accept = _headerValue(request.headers, 'accept').toLowerCase();
    return accept.contains('text/html') ||
        accept.contains('application/xhtml+xml');
  }

  void _recordBlockedRequest() {
    _blockedRequests++;
    if (mounted && (_blockedRequests == 1 || _blockedRequests % 10 == 0)) {
      setState(() {});
    }
  }

  Future<void> _injectPlayerScript(InAppWebViewController controller) async {
    try {
      await controller.evaluateJavascript(source: _playerDomScript);
    } catch (_) {
      // A frame may be navigating while the helper is installed.
    }
  }

  void _startAutoplay() {
    _autoplayTimer?.cancel();
    _autoplayAttempts = 0;
    if (mounted) {
      setState(() {
        _playerStateKnown = false;
        _showPlaybackHint = false;
      });
    }
    _autoplayTimer = Timer.periodic(const Duration(milliseconds: 1100), (timer) {
      if (!mounted || _playing || _autoplayAttempts >= 6) {
        timer.cancel();
        return;
      }
      _autoplayAttempts++;
      unawaited(_sendCommand('autoplay'));
    });
    _playbackHintTimer?.cancel();
    _playbackHintTimer = Timer(const Duration(seconds: 18), () {
      // Avoid a false warning for providers whose cross-origin frame does not
      // expose media state to the embedding WebView.
      if (mounted && !_playing && _playerStateKnown) {
        setState(() => _showPlaybackHint = true);
      }
    });
  }

  void _startStatePolling() {
    _stateTimer?.cancel();
    _stateTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      unawaited(_refreshPlayerState());
    });
  }

  Map<String, dynamic> _decodeMap(Object? raw) {
    try {
      final value = raw is String ? jsonDecode(raw) : raw;
      if (value is Map) return Map<String, dynamic>.from(value);
    } catch (_) {
      // State is temporarily absent while the provider switches a frame.
    }
    return <String, dynamic>{};
  }

  Future<Map<String, dynamic>> _readPlayerState() async {
    final controller = _controller;
    if (controller == null) return <String, dynamic>{};
    await controller.evaluateJavascript(
      source: 'window.__aramRefreshState && window.__aramRefreshState();',
    );
    await Future<void>.delayed(const Duration(milliseconds: 250));
    final raw = await controller.evaluateJavascript(
      source: 'JSON.stringify(window.__aramGetState ? '
          'window.__aramGetState() : {});',
    );
    return _decodeMap(raw);
  }

  Future<void> _refreshPlayerState() async {
    if (!mounted || _controller == null) return;
    final state = await _readPlayerState();
    if (!mounted || state.isEmpty) return;

    final rawServers = state['servers'];
    final servers = rawServers is List
        ? rawServers
            .map((value) => int.tryParse(value.toString()))
            .whereType<int>()
            .where((value) => value == 1 || value == 2)
            .toSet()
            .toList()
        : <int>[];
    final rawQualities = state['qualities'];
    final qualities = rawQualities is List
        ? rawQualities
            .whereType<Map>()
            .map((value) => Map<String, dynamic>.from(value))
            .toList()
        : <Map<String, dynamic>>[];
    final playing = state['playing'] == true;
    final playerStateKnown = state['playerDetected'] == true;

    final nextServers = servers.isEmpty ? const [1, 2] : servers;
    // State polling runs in the background; avoid rebuilding the platform WebView
    // every two seconds when nothing has actually changed.
    final stateChanged = _playing != playing ||
        _playerStateKnown != playerStateKnown ||
        _servers.join(',') != nextServers.join(',') ||
        jsonEncode(_qualities) != jsonEncode(qualities) ||
        (playing && _showPlaybackHint);
    if (stateChanged && mounted) {
      setState(() {
        _playing = playing;
        _playerStateKnown = playerStateKnown;
        _servers = nextServers;
        _qualities = qualities;
        if (playing) _showPlaybackHint = false;
      });
    }
    if (playing) {
      _autoplayTimer?.cancel();
      _playbackHintTimer?.cancel();
    }
  }

  Future<void> _sendCommand(String command, [Object? payload]) async {
    final controller = _controller;
    if (controller == null) return;
    final encodedCommand = jsonEncode(command);
    final encodedPayload = jsonEncode(payload);
    try {
      await controller.evaluateJavascript(
        source: 'window.__aramDispatch && '
            'window.__aramDispatch($encodedCommand, $encodedPayload);',
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await _refreshPlayerState();
    } catch (_) {
      // The provider can replace its iframe during server selection.
    }
  }

  Future<void> _togglePlayback() async {
    final wasPlaying = _playing;
    await _sendCommand(wasPlaying ? 'pause' : 'play');
    if (!wasPlaying) _startAutoplay();
  }

  Future<void> _toggleOrientation() async {
    final nextLandscape = !_landscape;
    try {
      await SystemChrome.setPreferredOrientations(
        nextLandscape
            ? const [
                DeviceOrientation.landscapeLeft,
                DeviceOrientation.landscapeRight,
              ]
            : const [
                DeviceOrientation.portraitUp,
                DeviceOrientation.portraitDown,
              ],
      );
      await Future<void>.delayed(const Duration(milliseconds: 350));
      if (mounted) setState(() => _landscape = nextLandscape);
    } catch (_) {
      _showMessage('تعذّر تغيير اتجاه الشاشة على هذا الجهاز.');
    }
  }

  Future<void> _chooseServer() async {
    final selected = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: const Color(0xFF111827),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 26),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'اختيار سيرفر البث',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 14),
              for (final number in _servers)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => Navigator.of(sheetContext).pop(number),
                      icon: const Icon(Icons.dns_rounded),
                      label: Text('السيرفر $number'),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (selected == null || !mounted) return;
    await _sendCommand('server', {'number': selected});
    _startAutoplay();
    _showMessage('تم طلب تشغيل السيرفر $selected.');
  }

  Future<void> _chooseQuality() async {
    await _refreshPlayerState();
    if (!mounted) return;
    if (_qualities.isEmpty) {
      _showMessage('مصدر هذه المباراة لا يوفّر قائمة جودة يدوية.');
      return;
    }
    final selected = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      backgroundColor: const Color(0xFF111827),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 26),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'جودة البث',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 14),
              for (final quality in _qualities)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.hd_rounded, color: Colors.white),
                  title: Text(
                    quality['label']?.toString() ?? 'جودة متاحة',
                    style: const TextStyle(color: Colors.white),
                  ),
                  onTap: () => Navigator.of(sheetContext).pop(quality),
                ),
            ],
          ),
        ),
      ),
    );
    if (selected == null || !mounted) return;
    await _sendCommand('quality', selected);
  }

  void _showMessage(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(value, textAlign: TextAlign.center),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Widget _control({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
    double size = 48,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: const Color(0x88000000),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(icon, color: Colors.white, size: size * 0.52),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      onPopInvoked: (didPop) {
        if (didPop) unawaited(_restoreSystemUi());
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            if (_webViewReady)
              InAppWebView(
                key: const ValueKey<String>('majed-player-webview'),
                initialUrlRequest: URLRequest(
                  url: WebUri(widget.playerUri.toString()),
                ),
                initialUserScripts: UnmodifiableListView<UserScript>([
                  UserScript(
                    source: _playerDomScript,
                    injectionTime: UserScriptInjectionTime.AT_DOCUMENT_END,
                    forMainFrameOnly: false,
                  ),
                ]),
                initialSettings: InAppWebViewSettings(
                  javaScriptEnabled: true,
                  javaScriptCanOpenWindowsAutomatically: false,
                  supportMultipleWindows: false,
                  mediaPlaybackRequiresUserGesture: false,
                  allowsInlineMediaPlayback: true,
                  isElementFullscreenEnabled: true,
                  thirdPartyCookiesEnabled: true,
                  safeBrowsingEnabled: true,
                  useShouldOverrideUrlLoading: true,
                  useShouldInterceptRequest: true,
                  transparentBackground: false,
                ),
                onWebViewCreated: (controller) => _controller = controller,
                onLoadStart: (controller, url) {
                  if (!mounted) return;
                  setState(() {
                    _loading = true;
                    _failed = false;
                    _playing = false;
                    _playerStateKnown = false;
                    _showPlaybackHint = false;
                  });
                },
                onLoadStop: (controller, url) {
                  if (!mounted) return;
                  setState(() => _loading = false);
                  unawaited(_injectPlayerScript(controller));
                  _startAutoplay();
                  _startStatePolling();
                  unawaited(_refreshPlayerState());
                },
                onReceivedError: (controller, request, error) {
                  if (request.isForMainFrame == true && mounted) {
                    setState(() {
                      _loading = false;
                      _failed = true;
                    });
                  }
                },
                onCreateWindow: (controller, action) async => false,
                shouldOverrideUrlLoading:
                    (controller, navigationAction) async {
                  final raw = navigationAction.request.url?.toString() ?? '';
                  final uri = Uri.tryParse(raw);
                  if (uri == null ||
                      (uri.scheme != 'https' && uri.scheme != 'http')) {
                    return NavigationActionPolicy.CANCEL;
                  }
                  // Do not cancel provider iframe navigations: these frequently
                  // contain the actual stream document. Popups remain disabled.
                  if (!navigationAction.isForMainFrame) {
                    return NavigationActionPolicy.ALLOW;
                  }
                  if (_adFilter.shouldBlock(uri)) {
                    _recordBlockedRequest();
                    return NavigationActionPolicy.CANCEL;
                  }
                  return NavigationActionPolicy.ALLOW;
                },
                shouldInterceptRequest: (controller, request) async {
                  if (request.isForMainFrame == true) return null;
                  final uri = Uri.tryParse(request.url.toString());
                  if (uri == null) return null;
                  // The provider can refuse playback when any child request is
                  // blocked by the ad filter. The compatibility policy allows
                  // player frames and their resources; DOM cleanup still hides
                  // known promotional elements and WebView popups remain disabled.
                  if (_isHtmlDocumentRequest(request)) {
                    if (!_adFilter.shouldBlockEmbeddedDocument(uri)) return null;
                  } else if (!_adFilter.shouldBlockPlayerSubresource(uri)) {
                    return null;
                  }
                  _recordBlockedRequest();
                  return _emptyBlockedResponse();
                },
              )
            else
              const Center(
                child: CircularProgressIndicator(color: Color(0xFFC9A75B)),
              ),
            if (_loading)
              const Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: LinearProgressIndicator(
                  minHeight: 2,
                  color: Color(0xFFC9A75B),
                  backgroundColor: Colors.white12,
                ),
              ),
            if (_failed)
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.cloud_off_rounded,
                        color: Colors.white70, size: 42),
                    const SizedBox(height: 10),
                    const Text(
                      'تعذّر تحميل صفحة المشغّل. تحقق من الاتصال.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: () {
                        setState(() {
                          _failed = false;
                          _loading = true;
                        });
                        _controller?.reload();
                      },
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('إعادة المحاولة'),
                    ),
                  ],
                ),
              ),
            if (_showPlaybackHint && !_playing && !_loading)
              Positioned(
                left: 18,
                right: 18,
                bottom: 82,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0xD9101724),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white24),
                  ),
                  child: const Padding(
                    padding: EdgeInsets.all(10),
                    child: Text(
                      'تأخر بدء الفيديو. استخدم اختيار السيرفر لإعادة المحاولة.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                  ),
                ),
              ),
            if (_blockedRequests > 0)
              Positioned(
                top: 8,
                right: 10,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: const Color(0xA9000000),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5,
                      ),
                      child: Text(
                        'حماية الإعلانات $_blockedRequests',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 10,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            Positioned(
              left: 12,
              right: 12,
              bottom: 8,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  // Keep the actions, but remove the wide black capsule behind them.
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      if (!widget.isTv)
                        _control(
                          icon: Icons.screen_rotation_alt_rounded,
                          tooltip: _landscape ? 'الوضع العمودي' : 'تدوير بالعرض',
                          onPressed: _toggleOrientation,
                        ),
                      _control(
                        icon: Icons.hd_rounded,
                        tooltip: 'جودة البث',
                        onPressed: _chooseQuality,
                      ),
                      _control(
                        icon: Icons.dns_rounded,
                        tooltip: 'اختيار السيرفر',
                        onPressed: _chooseServer,
                      ),
                      _control(
                        icon: _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                        tooltip: _playing ? 'إيقاف مؤقت' : 'تشغيل البث',
                        onPressed: _togglePlayback,
                        size: 56,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static const String _playerDomScript = r'''(function () {
    if (window.__aramMajedUiInstalled) return;
    window.__aramMajedUiInstalled = true;

    const CHANNEL = 'aram-majed-player-v3';
    const frameId = Math.random().toString(36).slice(2);
    const promoText = /توقعات|المراهنات|مراهنات|رهانات|615\s*ألف|ربح\s*يومي|انضم\s*الآن|قناة\s*المراهنات|تلجرام|تيليجرام|telegram|sports?\s*betting|bet\s*now|casino|bookmaker|sponsored|advertisement/i;
    const shareText = /share|sharing|مشاركة|مشاركه|telegram\s*share/i;
    const toolText = /<\s*\/?\s*>|embed|source\s*code|تحديث\s*المصدر|refresh\s*player|reload\s*player/i;

    function cleanText(value) {
      return String(value || '').replace(/\s+/g, ' ').trim();
    }
    function labelOf(element) {
      return cleanText([element.innerText, element.textContent,
        element.getAttribute('aria-label'), element.getAttribute('title'),
        element.getAttribute('alt'), element.id,
        element.className && String(element.className)].filter(Boolean).join(' '));
    }
    function isVisible(element) {
      if (!element || !element.getBoundingClientRect) return false;
      const rect = element.getBoundingClientRect();
      const style = getComputedStyle(element);
      return rect.width > 0 && rect.height > 0 && style.display !== 'none' && style.visibility !== 'hidden';
    }
    function hideElement(element) {
      if (!element || element === document.body || element === document.documentElement) return;
      if (element.dataset && element.dataset.aramHidden === '1') return;
      if (element.dataset) element.dataset.aramHidden = '1';
      element.style.setProperty('display', 'none', 'important');
      element.style.setProperty('visibility', 'hidden', 'important');
      element.style.setProperty('pointer-events', 'none', 'important');
    }
    function isPlayerContainer(element) {
      return element.matches('video,iframe,canvas') || !!element.querySelector('video,iframe,canvas');
    }
    function serverNumber(element) {
      const raw = cleanText([element.innerText, element.textContent,
        element.getAttribute('aria-label'), element.getAttribute('title')].filter(Boolean).join(' '));
      const match = raw.match(/(?:server|سيرفر)\s*([12١٢])/i);
      if (!match) return 0;
      const value = match[1].replace('١', '1').replace('٢', '2');
      return Number(value);
    }
    function collectServerButtons() {
      const result = {1: [], 2: []};
      const seen = new Set();
      const selector = 'button,a,[role="button"],[onclick],[tabindex],input[type="button"],[class*="server" i],[id*="server" i]';
      for (const element of document.querySelectorAll(selector)) {
        const number = serverNumber(element);
        if (!number) continue;
        const clickable = element.closest('button,a,[role="button"],[onclick]') || element;
        if (!seen.has(clickable)) { seen.add(clickable); result[number].push(clickable); }
      }
      return result;
    }
    function hideServerRows(buttons) {
      for (const number of [1, 2]) {
        for (const button of buttons[number]) {
          let parent = button.parentElement;
          for (let depth = 0; parent && depth < 4; depth++, parent = parent.parentElement) {
            const rect = parent.getBoundingClientRect();
            const text = cleanText(parent.innerText || parent.textContent);
            const one = /(?:server|سيرفر)\s*1|(?:server|سيرفر)\s*١/i.test(text);
            const two = /(?:server|سيرفر)\s*2|(?:server|سيرفر)\s*٢/i.test(text);
            if (rect.width > 100 && rect.height > 0 && rect.height < 190 && one && two && !isPlayerContainer(parent)) {
              hideElement(parent);
              break;
            }
          }
        }
      }
    }
    function removeKnownAdContainers() {
      const selectors = [
        '.adsbygoogle','ins.adsbygoogle','[id*="ad-container" i]','[class*="ad-container" i]',
        '[id*="popunder" i]','[class*="popunder" i]','[id*="sponsor" i]','[class*="sponsor" i]',
        '[id*="advertisement" i]','[class*="advertisement" i]',
        'iframe[src*="doubleclick" i]','iframe[src*="googlesyndication" i]',
        'iframe[src*="popads" i]','iframe[src*="popcash" i]'
      ].join(',');
      for (const element of document.querySelectorAll(selectors)) {
        // An iframe selected by an explicit ad-host selector is an ad frame;
        // non-iframe containers are hidden only when they do not wrap a player.
        if (element.tagName !== 'IFRAME' && isPlayerContainer(element)) continue;
        hideElement(element);
      }
    }
    function removePromotionalOverlays() {
      for (const element of document.querySelectorAll('div,section,aside,article,dialog,a')) {
        if (element.dataset && element.dataset.aramPromoChecked === '1') continue;
        const text = cleanText(element.innerText || element.textContent);
        if (!text || text.length > 900 || !promoText.test(text)) continue;
        const rect = element.getBoundingClientRect();
        const marker = ((element.id || '') + ' ' + String(element.className || '')).toLowerCase();
        const marked = /popup|modal|advert|banner|promo|sponsor|overlay|telegram|betting/i.test(marker);
        // Avoid hiding a player wrapper, but allow an explicitly marked promo
        // overlay to be removed even if the site nests an ad iframe inside it.
        if (isPlayerContainer(element) && !marked) continue;
        if (rect.width > 80 && rect.height > 30 &&
            rect.width < window.innerWidth * 1.02 && rect.height < window.innerHeight * 0.9) {
          if (element.dataset) element.dataset.aramPromoChecked = '1';
          hideElement(element);
        }
      }
    }
    function removeShareAndUtilityButtons() {
      const selector = 'button,a,[role="button"],[onclick],[class*="share" i],[id*="share" i],[class*="social" i],[class*="embed" i],[class*="source" i]';
      for (const element of document.querySelectorAll(selector)) {
        const label = labelOf(element);
        const marker = ((element.id || '') + ' ' + String(element.className || '')).toLowerCase();
        const rect = element.getBoundingClientRect();
        const small = rect.width <= 130 && rect.height <= 85;
        const share = shareText.test(label) || /share|social/i.test(marker) ||
          /(?:t\.me\/share|facebook\.com\/sharer|wa\.me\/|twitter\.com\/intent)/i.test(element.href || '');
        const utility = toolText.test(label) || (small && /embed|source|refresh|reload/i.test(marker));
        const play = /play|pause|تشغيل|إيقاف/i.test(label) || /play|pause/i.test(marker);
        if ((share || utility) && !play && !isPlayerContainer(element)) hideElement(element);
      }
    }
    function removeProviderControlsAfterPlay() {
      if (!window.__aramPlaybackActive) return;
      const selectors = [
        '.vjs-control-bar button','.vjs-control-bar .vjs-control',
        '.plyr__controls button','.plyr__controls [data-plyr]',
        '.jw-controlbar button','.jw-controlbar .jw-icon',
        '.mejs-controls button','.fp-controls button',
        '[class*="control-bar" i] button','[class*="controlbar" i] button'
      ].join(',');
      for (const element of document.querySelectorAll(selectors)) {
        const label = labelOf(element).toLowerCase();
        const marker = (String(element.className || '') + ' ' + (element.getAttribute('data-plyr') || '')).toLowerCase();
        const playPause = /^(play|pause|تشغيل|إيقاف مؤقت)$/i.test(label) || /play-control|icon-play|icon-pause/i.test(marker);
        if (!playPause) hideElement(element);
      }
      for (const video of document.querySelectorAll('video[controls]')) {
        try { video.controls = false; } catch (_) {}
      }
    }
    function collectQualityOptions() {
      const options = [];
      try {
        if (typeof window.jwplayer === 'function') {
          const p = window.jwplayer();
          if (p && typeof p.getQualityLevels === 'function') {
            (p.getQualityLevels() || []).forEach((level,index) => options.push({
              key:'jwplayer',index:index,label:level.label || (level.height ? level.height+'p' : 'جودة '+(index+1))}));
          }
        }
      } catch (_) {}
      try {
        if (window.videojs && typeof window.videojs.getPlayers === 'function') {
          Object.values(window.videojs.getPlayers() || {}).forEach((p,playerIndex) => {
            if (typeof p.qualityLevels !== 'function') return;
            const levels = p.qualityLevels();
            for (let index=0; index<levels.length; index++) {
              const level = levels[index];
              options.push({key:'videojs:'+playerIndex,index:index,label:level.height ? level.height+'p' : 'جودة '+(index+1)});
            }
          });
        }
      } catch (_) {}
      try {
        const hls = window.hls || window.HlsInstance || window.__hls;
        if (hls && Array.isArray(hls.levels)) hls.levels.forEach((level,index) =>
          options.push({key:'hls',index:index,label:level.height ? level.height+'p' : 'جودة '+(index+1)}));
      } catch (_) {}
      for (const select of document.querySelectorAll('select')) {
        const marker = ((select.id || '')+' '+(select.name || '')+' '+(select.getAttribute('aria-label') || '')).toLowerCase();
        if (!/quality|resolution|جودة|دقة|الجودة/.test(marker)) continue;
        Array.from(select.options).forEach((option,index) => options.push({
          key:'select:'+select.id+':'+select.name,index:index,label:cleanText(option.textContent)}));
      }
      const seen = new Set();
      return options.filter(item => { const key=item.key+':'+item.index+':'+item.label; if(seen.has(key)) return false; seen.add(key); return true; });
    }
    function setQuality(payload) {
      if (!payload) return false;
      const index = Number(payload.index);
      if (!Number.isFinite(index)) return false;
      try {
        if (payload.key === 'jwplayer' && typeof window.jwplayer === 'function') {
          const p=window.jwplayer(); if(p && typeof p.setCurrentQuality==='function'){p.setCurrentQuality(index);return true;}
        }
        if (String(payload.key || '').startsWith('videojs:') && window.videojs) {
          const i=Number(String(payload.key).split(':')[1] || 0);
          const p=Object.values(window.videojs.getPlayers() || {})[i];
          if(p && typeof p.qualityLevels==='function'){const levels=p.qualityLevels();for(let n=0;n<levels.length;n++)levels[n].enabled=n===index;return true;}
        }
        if (payload.key === 'hls') {
          const h=window.hls || window.HlsInstance || window.__hls;
          if(h && Array.isArray(h.levels)){h.currentLevel=index;return true;}
        }
        if (String(payload.key || '').startsWith('select:')) {
          const s=Array.from(document.querySelectorAll('select')).find(x=>'select:'+x.id+':'+x.name===payload.key);
          if(s && s.options[index]){s.selectedIndex=index;s.dispatchEvent(new Event('change',{bubbles:true}));return true;}
        }
      } catch (_) {}
      return false;
    }
    function playerIsPlaying() {
      if (Array.from(document.querySelectorAll('video')).some(v=>!v.paused&&!v.ended)) return true;
      try { if(typeof window.jwplayer==='function'){const p=window.jwplayer();if(p&&p.getState&&p.getState()==='playing')return true;} } catch (_) {}
      try { if(window.videojs&&window.videojs.getPlayers)return Object.values(window.videojs.getPlayers()||{}).some(p=>p&&typeof p.paused==='function'&&!p.paused()); } catch (_) {}
      return false;
    }
    function hasRecognizablePlayer() {
      if (document.querySelector('video, audio')) return true;
      try { if (typeof window.jwplayer === 'function' && window.jwplayer()) return true; } catch (_) {}
      try {
        if (window.videojs && typeof window.videojs.getPlayers === 'function' &&
            Object.keys(window.videojs.getPlayers() || {}).length > 0) return true;
      } catch (_) {}
      try {
        const hls = window.hls || window.HlsInstance || window.__hls;
        if (hls) return true;
      } catch (_) {}
      return false;
    }
    function tryAutoplay() {
      const videos=Array.from(document.querySelectorAll('video'));
      for(const video of videos){
        try { video.autoplay=true;video.playsInline=true;video.setAttribute('playsinline','');
          if(video.paused&&!video.ended&&video.readyState>=1){const p=video.play();if(p&&p.catch)p.catch(()=>{});} } catch (_) {}
      }
      try { if(typeof window.jwplayer==='function'){const p=window.jwplayer();if(p&&p.play)p.play();} } catch (_) {}
      try { if(window.videojs&&window.videojs.getPlayers)Object.values(window.videojs.getPlayers()||{}).forEach(p=>{if(p&&p.play)p.play();}); } catch (_) {}
      if(!playerIsPlaying()){
        const selectors='.vjs-big-play-button,.plyr__control--overlaid,.jw-display,.play-button,.play-btn,.video-play,.btn-play,[aria-label*="play" i],[title*="play" i],[aria-label*="تشغيل"],[title*="تشغيل"]';
        const nodes=Array.from(document.querySelectorAll(selectors));
        const start=nodes.find(isVisible) || Array.from(document.querySelectorAll('button,a,[role="button"],[onclick],div,span')).find(el=>
          isVisible(el) && /اضغط\s*لتشغيل\s*البث|تشغيل\s*البث|watch\s*now|^play$|^تشغيل$/i.test(labelOf(el)) && labelOf(el).length<100);
        // Prevent repeated taps on the provider's play overlay from restarting
        // the player while the native retry timer is still active.
        if(start && Date.now() - (window.__aramPlayClickAt || 0) > 5000){
          window.__aramPlayClickAt=Date.now();
          try{start.click();}catch(_){}
        }
      }
      const playing=playerIsPlaying();
      if(playing){window.__aramPlaybackActive=true;removeProviderControlsAfterPlay();}
      return playing;
    }
    function clickServer(number) {
      const buttons=collectServerButtons()[Number(number)] || [];
      if(!buttons.length)return false;
      try{buttons[0].click();return true;}catch(_){return false;}
    }
    function localState() {
      const buttons=collectServerButtons();
      const playing=playerIsPlaying();
      if(playing){window.__aramPlaybackActive=true;removeProviderControlsAfterPlay();}
      return {frameId:frameId,playing:playing,playerDetected:hasRecognizablePlayer(),servers:[1,2].filter(n=>buttons[n].length>0),qualities:collectQualityOptions()};
    }
    function sendState() {
      const state=localState();
      if(window.top===window){window.__aramFrameStates=window.__aramFrameStates||{};window.__aramFrameStates[frameId]=state;}
      else{try{window.top.postMessage({channel:CHANNEL,type:'state',state:state},'*');}catch(_){} }
    }
    function scanAndClean() {
      const buttons=collectServerButtons();
      // Do not click Server 1 on page initialization. Some providers navigate or
      // reload when a server tab is clicked, which can create a refresh loop.
      if(buttons[1].length && buttons[2].length)hideServerRows(buttons);
      removeShareAndUtilityButtons();
      removeKnownAdContainers();
      removePromotionalOverlays();
      removeProviderControlsAfterPlay();
      sendState();
    }
    function dispatch(command,payload) {
      if(command==='server'){clickServer(payload&&payload.number);setTimeout(tryAutoplay,750);}
      else if(command==='quality')setQuality(payload);
      else if(command==='play'||command==='autoplay')tryAutoplay();
      else if(command==='pause'){
        document.querySelectorAll('video').forEach(v=>{try{v.pause();}catch(_){}});
        try{if(typeof window.jwplayer==='function'){const p=window.jwplayer();if(p&&p.pause)p.pause();}}catch(_){}
        try{if(window.videojs&&window.videojs.getPlayers)Object.values(window.videojs.getPlayers()||{}).forEach(p=>{if(p&&p.pause)p.pause();});}catch(_){}
      }
    }
    window.addEventListener('message',function(event){
      const data=event.data;if(!data||data.channel!==CHANNEL)return;
      if(data.type==='state'&&window.top===window){window.__aramFrameStates=window.__aramFrameStates||{};window.__aramFrameStates[data.state.frameId]=data.state;return;}
      if(data.type==='command'){
        if(!data.payload||!data.payload.frameId||data.payload.frameId===frameId)dispatch(data.command,data.payload);
        document.querySelectorAll('iframe').forEach(frame=>{try{frame.contentWindow.postMessage(data,'*');}catch(_){}});
        sendState();
      }
      if(data.type==='refresh-state'){
        sendState();document.querySelectorAll('iframe').forEach(frame=>{try{frame.contentWindow.postMessage(data,'*');}catch(_){}});
      }
    });
    if(window.top===window){
      window.__aramFrameStates=window.__aramFrameStates||{};
      window.__aramDispatch=(command,payload)=>window.postMessage({channel:CHANNEL,type:'command',command:command,payload:payload||null},'*');
      window.__aramRefreshState=()=>{scanAndClean();document.querySelectorAll('iframe').forEach(f=>{try{f.contentWindow.postMessage({channel:CHANNEL,type:'refresh-state'},'*');}catch(_){}});};
      window.__aramGetState=()=>{const states=Object.values(window.__aramFrameStates||{});const qualities=[];const servers=new Set();let playing=false;let playerDetected=false;for(const s of states){playing=playing||s.playing===true;playerDetected=playerDetected||s.playerDetected===true;(s.servers||[]).forEach(n=>servers.add(n));(s.qualities||[]).forEach(q=>qualities.push(Object.assign({},q,{frameId:s.frameId})));}return {playing:playing,playerDetected:playerDetected,servers:Array.from(servers),qualities:qualities};};
    }
    scanAndClean();
    try{new MutationObserver(()=>{if(window.__aramScanPending)return;window.__aramScanPending=true;setTimeout(()=>{window.__aramScanPending=false;scanAndClean();},260);}).observe(document.documentElement,{childList:true,subtree:true});}catch(_){}
    // Use a small number of delayed retries instead of clicking the player
    // every second for 35 seconds. Native code also performs bounded retries.
    setTimeout(()=>{tryAutoplay();scanAndClean();sendState();},800);
    setTimeout(()=>{if(!playerIsPlaying())tryAutoplay();sendState();},2400);
    setInterval(sendState,2400);
  })();''';
}
