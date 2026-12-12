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
  Timer? _autoPlayTimer;
  Timer? _stateTimer;

  bool _loading = true;
  bool _failed = false;
  bool _playing = false;
  bool _landscape = true;
  int _autoPlayAttempts = 0;
  List<int> _servers = const [1, 2];
  List<Map<String, dynamic>> _qualities = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_enterLandscape());
    // Built-in rules are ready immediately. Remote EasyList updates continue
    // without delaying the player page or autoplay.
    unawaited(_adFilter.initialize());
  }

  Future<void> _enterLandscape() async {
    try {
      if (!widget.isTv) {
        await SystemChrome.setPreferredOrientations(const [
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
      }
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } catch (_) {
      // Some TV launchers do not allow orientation or immersive-mode changes.
    }
  }

  Future<void> _restoreSystemUi() async {
    try {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    } catch (_) {
      // Keep navigation safe even when the host platform rejects restoration.
    }
  }

  @override
  void dispose() {
    _autoPlayTimer?.cancel();
    _stateTimer?.cancel();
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

  Future<void> _injectMainFrameScript(InAppWebViewController controller) async {
    try {
      await controller.evaluateJavascript(source: _playerDomScript);
    } catch (_) {
      // The document may have navigated while the script was being installed.
    }
  }

  void _startAutoplay() {
    _autoPlayTimer?.cancel();
    _autoPlayAttempts = 0;
    _autoPlayTimer = Timer.periodic(const Duration(milliseconds: 1100), (timer) {
      if (!mounted || _playing || _autoPlayAttempts >= 35) {
        timer.cancel();
        return;
      }
      _autoPlayAttempts++;
      unawaited(_sendCommand('autoplay'));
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
      // The page can still be loading its player script.
    }
    return <String, dynamic>{};
  }

  Future<Map<String, dynamic>> _readPlayerState() async {
    final controller = _controller;
    if (controller == null) return <String, dynamic>{};

    await controller.evaluateJavascript(
      source: 'window.__aramRefreshState && window.__aramRefreshState();',
    );
    await Future<void>.delayed(const Duration(milliseconds: 320));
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

    setState(() {
      _playing = state['playing'] == true;
      _servers = servers.isEmpty ? const [1, 2] : servers;
      _qualities = qualities;
    });
    if (_playing) _autoPlayTimer?.cancel();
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
      await Future<void>.delayed(const Duration(milliseconds: 350));
      await _refreshPlayerState();
    } catch (_) {
      // The player may be navigating between server frames.
    }
  }

  Future<void> _togglePlayback() async {
    await _sendCommand(_playing ? 'pause' : 'play');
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
              for (final number in const [1, 2])
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => Navigator.of(sheetContext).pop(number),
                      icon: Icon(
                        _servers.contains(number)
                            ? Icons.wifi_rounded
                            : Icons.wifi_tethering_rounded,
                      ),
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
    _showMessage('أُرسل طلب اختيار السيرفر $selected إلى المشغّل.');
  }

  Future<void> _chooseQuality() async {
    await _refreshPlayerState();
    if (!mounted) return;
    if (_qualities.isEmpty) {
      _showMessage('هذا البث لا يوفّر خيارات جودة يدوية حالياً.');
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
    _showMessage('تم إرسال طلب تغيير جودة البث.');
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

  Widget _roundControl({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
    double size = 46,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: const Color(0xB8000000),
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
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          InAppWebView(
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
              supportMultipleWindows: true,
              mediaPlaybackRequiresUserGesture: false,
              allowsInlineMediaPlayback: true,
              isElementFullscreenEnabled: true,
              thirdPartyCookiesEnabled: true,
              safeBrowsingEnabled: true,
              useShouldOverrideUrlLoading: true,
              useShouldInterceptRequest: true,
            ),
            onWebViewCreated: (controller) {
              _controller = controller;
            },
            onLoadStart: (controller, url) {
              if (mounted) {
                setState(() {
                  _loading = true;
                  _failed = false;
                });
              }
            },
            onLoadStop: (controller, url) {
              if (!mounted) return;
              setState(() => _loading = false);
              // Fallback for Android System WebView versions that do not
              // support document-end user scripts in every embedded frame.
              unawaited(_injectMainFrameScript(controller));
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
            onCreateWindow: (controller, action) async {
              return false;
            },
            shouldOverrideUrlLoading:
                (controller, navigationAction) async {
              final rawUrl =
                  navigationAction.request.url?.toString() ?? '';
              final uri = Uri.tryParse(rawUrl);
              if (uri == null ||
                  (uri.scheme != 'https' && uri.scheme != 'http')) {
                return NavigationActionPolicy.CANCEL;
              }
              if (_adFilter.shouldBlock(uri)) {
                return NavigationActionPolicy.CANCEL;
              }
              return NavigationActionPolicy.ALLOW;
            },
            shouldInterceptRequest: (controller, request) async {
              if (request.isForMainFrame == true) return null;
              final uri = Uri.tryParse(request.url.toString());
              if (uri == null || !_adFilter.shouldBlock(uri)) return null;
              return _emptyBlockedResponse();
            },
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
                    'تعذّر تحميل البث. تحقق من الاتصال أو بدّل السيرفر.',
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
          Positioned(
            top: 10,
            left: 12,
            right: 12,
            child: Row(
              children: [
                _roundControl(
                  icon: Icons.arrow_back_rounded,
                  tooltip: 'العودة للمباريات',
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    widget.matchTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      shadows: [Shadow(color: Colors.black, blurRadius: 8)],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                _roundControl(
                  icon: Icons.dns_rounded,
                  tooltip: 'اختيار السيرفر',
                  onPressed: _chooseServer,
                ),
                const SizedBox(width: 7),
                _roundControl(
                  icon: Icons.hd_rounded,
                  tooltip: 'جودة البث',
                  onPressed: _chooseQuality,
                ),
                const SizedBox(width: 7),
                if (!widget.isTv)
                  _roundControl(
                    icon: Icons.screen_rotation_alt_rounded,
                    tooltip: _landscape
                        ? 'تدوير إلى الوضع العمودي'
                        : 'تدوير بالعرض',
                    onPressed: _toggleOrientation,
                  ),
              ],
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 12,
            child: Center(
              child: _roundControl(
                icon: _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                tooltip: _playing ? 'إيقاف مؤقت' : 'تشغيل البث',
                onPressed: _togglePlayback,
                size: 58,
              ),
            ),
          ),
        ],
      ),
    );
  }

  static const String _playerDomScript = r'''(function () {
    if (window.__aramMajedUiInstalled) return;
    window.__aramMajedUiInstalled = true;

    const CHANNEL = 'aram-majed-player-v2';
    const frameId = Math.random().toString(36).slice(2);
    const promoText = /توقعات|المراهنات|مراهنات|رهانات|615\s*ألف|ربح\s*يومي|انضم\s*الآن|قناة\s*المراهنات|telegram|sports?\s*betting|bet\s*now|casino|bookmaker|إعلان|اعلان|دعائي|رعاية|sponsored|advertisement/i;
    const shareText = /share|sharing|مشاركة|مشاركه|telegram\s*share/i;
    const toolText = /<\s*\/?\s*>|embed|source\s*code|تحديث\s*المصدر|refresh\s*player|reload\s*player/i;
    const frameStates = window.top === window ? (window.__aramFrameStates || {}) : null;
    if (window.top === window) window.__aramFrameStates = frameStates;

    function cleanText(value) {
      return String(value || '').replace(/\s+/g, ' ').trim();
    }

    function labelOf(element) {
      return cleanText([
        element.innerText,
        element.textContent,
        element.getAttribute('aria-label'),
        element.getAttribute('title'),
        element.getAttribute('alt'),
        element.id,
        element.className && String(element.className)
      ].filter(Boolean).join(' '));
    }

    function isVisible(element) {
      if (!element || !element.getBoundingClientRect) return false;
      const rect = element.getBoundingClientRect();
      const style = window.getComputedStyle(element);
      return rect.width > 0 && rect.height > 0 &&
        style.display !== 'none' && style.visibility !== 'hidden';
    }

    function hideElement(element) {
      if (!element || element === document.body || element === document.documentElement) return;
      if (element.dataset && element.dataset.aramHidden === '1') return;
      if (element.dataset) element.dataset.aramHidden = '1';
      element.style.setProperty('display', 'none', 'important');
      element.style.setProperty('visibility', 'hidden', 'important');
      element.style.setProperty('pointer-events', 'none', 'important');
    }

    function serverNumber(element) {
      const raw = cleanText(
        element.innerText || element.textContent ||
        element.getAttribute('aria-label') || element.getAttribute('title')
      );
      const text = raw
        .replace(/^[^\p{L}\p{N}]*/u, '')
        .replace(/[^\p{L}\p{N}]*$/u, '');
      const match = text.match(/^(?:server|سيرفر)\s*([12١٢])$/i);
      if (!match) return 0;
      const value = match[1].replace('١', '1').replace('٢', '2');
      return Number(value) === 1 || Number(value) === 2 ? Number(value) : 0;
    }

    function collectServerButtons() {
      const selectors = 'button,a,[role="button"],[onclick],[tabindex],input[type="button"],[class*="server" i],[id*="server" i]';
      const result = {1: [], 2: []};
      const seen = new Set();
      for (const element of document.querySelectorAll(selectors)) {
        const number = serverNumber(element);
        if (!number) continue;
        const clickable = element.closest('button,a,[role="button"],[onclick]') || element;
        if (seen.has(clickable)) continue;
        seen.add(clickable);
        result[number].push(clickable);
      }
      return result;
    }

    function hideServerRows(buttons) {
      for (const number of [1, 2]) {
        for (const button of buttons[number]) {
          let parent = button.parentElement;
          for (let depth = 0; parent && depth < 5; depth++, parent = parent.parentElement) {
            const rect = parent.getBoundingClientRect();
            const parentText = cleanText(parent.innerText || parent.textContent);
            const hasServerOne = /(?:server|سيرفر)\s*1|(?:server|سيرفر)\s*١/i.test(parentText);
            const hasServerTwo = /(?:server|سيرفر)\s*2|(?:server|سيرفر)\s*٢/i.test(parentText);
            if (rect.height > 0 && rect.height < 190 && rect.width > 110 &&
                !parent.querySelector('video,iframe') && hasServerOne && hasServerTwo) {
              hideElement(parent);
              break;
            }
          }
        }
      }
    }

    function removeKnownAdContainers() {
      const selectors = [
        '.adsbygoogle', 'ins.adsbygoogle',
        '[id*="ad-container" i]', '[class*="ad-container" i]',
        '[id*="advert" i]', '[class*="advert" i]',
        '[id*="popunder" i]', '[class*="popunder" i]',
        '[id*="sponsor" i]', '[class*="sponsor" i]',
        'iframe[src*="doubleclick" i]',
        'iframe[src*="googlesyndication" i]',
        'iframe[src*="popads" i]', 'iframe[src*="popcash" i]'
      ].join(',');
      for (const element of document.querySelectorAll(selectors)) {
        if (element.tagName === 'IFRAME') {
          hideElement(element);
        } else if (!element.querySelector('video,iframe')) {
          hideElement(element);
        }
      }
    }

    function removePromotionalOverlays() {
      const candidates = document.querySelectorAll('div,section,aside,article,dialog,a');
      for (const element of candidates) {
        if (element.dataset && element.dataset.aramPromoChecked === '1') continue;
        const text = cleanText(element.innerText || element.textContent);
        if (!text || text.length > 2600 || !promoText.test(text)) continue;
        if (element.querySelector('video,iframe')) continue;
        if (element.dataset) element.dataset.aramPromoChecked = '1';
        let target = element;
        for (let depth = 0; target && depth < 7; depth++, target = target.parentElement) {
          if (target === document.body || target === document.documentElement) break;
          if (target.querySelector && target.querySelector('video,iframe')) break;
          const style = window.getComputedStyle(target);
          const rect = target.getBoundingClientRect();
          const marker = ((target.id || '') + ' ' + String(target.className || '')).toLowerCase();
          const overlayLike = style.position === 'fixed' || style.position === 'absolute' ||
            /popup|modal|advert|banner|promo|sponsor|overlay|telegram/i.test(marker) ||
            Number(style.zIndex || 0) >= 10;
          if (overlayLike && rect.width > 70 && rect.height > 35 &&
              rect.width < window.innerWidth * 1.02 && rect.height < window.innerHeight * 0.92) {
            hideElement(target);
            break;
          }
        }
      }
    }

    function removeOtherPlayerControls() {
      const selectors = [
        '.vjs-control-bar button', '.vjs-control-bar .vjs-control',
        '.plyr__controls button', '.plyr__controls [data-plyr]',
        '.jw-controlbar button', '.jw-controlbar .jw-icon',
        '.mejs-controls button', '.fp-controls button',
        '[class*="control-bar" i] button', '[class*="controlbar" i] button'
      ].join(',');
      for (const element of document.querySelectorAll(selectors)) {
        const textLabel = cleanText(
          element.innerText || element.textContent ||
          element.getAttribute('aria-label') || element.getAttribute('title')
        ).toLowerCase();
        const marker = ((element.id || '') + ' ' + String(element.className || '') +
          ' ' + (element.getAttribute('data-plyr') || '')).toLowerCase();
        const isPlayPause = /^(play|pause|تشغيل|إيقاف مؤقت|إيقاف البث|تشغيل البث)$/i.test(textLabel) ||
          /vjs-play-control|plyr__control--overlaid|jw-icon-play|jw-icon-pause|mejs-playpause-button/i.test(marker);
        if (!isPlayPause || window.__aramPlaybackActive) hideElement(element);
      }
      for (const video of document.querySelectorAll('video[controls]')) {
        try { video.controls = false; } catch (_) {}
      }
    }

    function removeShareAndUtilityButtons() {
      const selectors = 'button,a,[role="button"],[onclick],[class*="share" i],[id*="share" i],[class*="social" i],[class*="embed" i],[class*="source" i]';
      for (const element of document.querySelectorAll(selectors)) {
        const label = labelOf(element);
        const marker = ((element.id || '') + ' ' + String(element.className || '')).toLowerCase();
        const rect = element.getBoundingClientRect();
        const smallTool = rect.width <= 130 && rect.height <= 85;
        const isShare = shareText.test(label) || /share|social/i.test(marker) ||
          /(?:t\.me\/share|facebook\.com\/sharer|wa\.me\/|twitter\.com\/intent)/i.test(element.href || '');
        const isCodeOrRefresh = toolText.test(label) ||
          (smallTool && /embed|source|refresh|reload|share/i.test(marker));
        const isPlayerControl = /play|pause|تشغيل|إيقاف/i.test(label) ||
          /play|pause/i.test(marker);
        if ((isShare || isCodeOrRefresh) && !isPlayerControl) hideElement(element);
      }
    }

    function collectQualityOptions() {
      const options = [];
      try {
        if (typeof window.jwplayer === 'function') {
          const player = window.jwplayer();
          if (player && typeof player.getQualityLevels === 'function') {
            const levels = player.getQualityLevels() || [];
            levels.forEach((level, index) => options.push({
              key: 'jwplayer', index: index,
              label: level.label || (level.height ? level.height + 'p' : (level.bitrate ? Math.round(level.bitrate / 1000) + ' kbps' : 'جودة ' + (index + 1)))
            }));
          }
        }
      } catch (_) {}
      try {
        if (window.videojs && typeof window.videojs.getPlayers === 'function') {
          const players = Object.values(window.videojs.getPlayers() || {});
          players.forEach((player, playerIndex) => {
            if (typeof player.qualityLevels !== 'function') return;
            const levels = player.qualityLevels();
            for (let index = 0; index < levels.length; index++) {
              const level = levels[index];
              options.push({
                key: 'videojs:' + playerIndex,
                index: index,
                label: level.height ? level.height + 'p' : (level.bitrate ? Math.round(level.bitrate / 1000) + ' kbps' : 'جودة ' + (index + 1))
              });
            }
          });
        }
      } catch (_) {}
      try {
        const hls = window.hls || window.HlsInstance || window.__hls;
        if (hls && Array.isArray(hls.levels)) {
          hls.levels.forEach((level, index) => options.push({
            key: 'hls', index: index,
            label: level.height ? level.height + 'p' : (level.bitrate ? Math.round(level.bitrate / 1000) + ' kbps' : 'جودة ' + (index + 1))
          }));
        }
      } catch (_) {}
      for (const select of document.querySelectorAll('select')) {
        const marker = ((select.id || '') + ' ' + (select.name || '') + ' ' + (select.getAttribute('aria-label') || '')).toLowerCase();
        if (!/quality|resolution|جودة|دقة|الجودة/.test(marker)) continue;
        Array.from(select.options).forEach((option, index) => {
          options.push({key: 'select:' + select.id + ':' + select.name, index: index, label: cleanText(option.textContent)});
        });
      }
      const seen = new Set();
      return options.filter(option => {
        const key = option.key + ':' + option.index + ':' + option.label;
        if (seen.has(key)) return false;
        seen.add(key);
        return true;
      });
    }

    function setQuality(payload) {
      if (!payload) return false;
      const index = Number(payload.index);
      if (!Number.isFinite(index)) return false;
      try {
        if (payload.key === 'jwplayer' && typeof window.jwplayer === 'function') {
          const player = window.jwplayer();
          if (player && typeof player.setCurrentQuality === 'function') {
            player.setCurrentQuality(index);
            return true;
          }
        }
        if (String(payload.key || '').startsWith('videojs:') && window.videojs) {
          const playerIndex = Number(String(payload.key).split(':')[1] || 0);
          const player = Object.values(window.videojs.getPlayers() || {})[playerIndex];
          if (player && typeof player.qualityLevels === 'function') {
            const levels = player.qualityLevels();
            for (let i = 0; i < levels.length; i++) levels[i].enabled = i === index;
            return true;
          }
        }
        if (payload.key === 'hls') {
          const hls = window.hls || window.HlsInstance || window.__hls;
          if (hls && Array.isArray(hls.levels)) {
            hls.currentLevel = index;
            return true;
          }
        }
        if (String(payload.key || '').startsWith('select:')) {
          const selects = Array.from(document.querySelectorAll('select'));
          const select = selects.find(item => {
            const key = 'select:' + item.id + ':' + item.name;
            return key === payload.key;
          });
          if (select && select.options[index]) {
            select.selectedIndex = index;
            select.dispatchEvent(new Event('change', {bubbles: true}));
            return true;
          }
        }
      } catch (_) {}
      return false;
    }

    function clickServer(number) {
      const buttons = collectServerButtons()[Number(number)] || [];
      if (!buttons.length) return false;
      buttons[0].click();
      return true;
    }

    function playerApisPlaying() {
      try {
        if (typeof window.jwplayer === 'function') {
          const player = window.jwplayer();
          if (player && typeof player.getState === 'function' && player.getState() === 'playing') return true;
        }
      } catch (_) {}
      try {
        if (window.videojs && typeof window.videojs.getPlayers === 'function') {
          return Object.values(window.videojs.getPlayers() || {}).some(player =>
            player && typeof player.paused === 'function' && !player.paused());
        }
      } catch (_) {}
      return false;
    }

    function tryAutoplay() {
      const videos = Array.from(document.querySelectorAll('video'));
      let playing = videos.some(video => !video.paused && !video.ended) || playerApisPlaying();
      for (const video of videos) {
        try {
          video.autoplay = true;
          video.playsInline = true;
          video.setAttribute('playsinline', '');
          video.controls = false;
          if (video.paused && !video.ended && video.readyState >= 1) {
            const result = video.play();
            if (result && typeof result.catch === 'function') result.catch(() => {});
          }
        } catch (_) {}
      }
      if (playing) {
        window.__aramPlaybackActive = true;
        removeOtherPlayerControls();
        return true;
      }

      try {
        if (typeof window.jwplayer === 'function') {
          const player = window.jwplayer();
          if (player && typeof player.play === 'function') player.play();
        }
      } catch (_) {}
      try {
        if (window.videojs && typeof window.videojs.getPlayers === 'function') {
          Object.values(window.videojs.getPlayers() || {}).forEach(player => {
            if (player && typeof player.play === 'function' && player.paused()) player.play();
          });
        }
      } catch (_) {}

      const playSelectors = '.vjs-big-play-button,.plyr__control--overlaid,.jw-display,.play-button,.play-btn,.video-play,.btn-play,[aria-label*="play" i],[title*="play" i],[aria-label*="تشغيل"],[title*="تشغيل"]';
      const playNodes = Array.from(document.querySelectorAll(playSelectors));
      const textNodes = Array.from(document.querySelectorAll('button,a,[role="button"],[onclick],div,span'));
      const target = playNodes.find(isVisible) || textNodes.find(element => {
        if (!isVisible(element)) return false;
        const label = labelOf(element);
        return /اضغط\s*لتشغيل\s*البث|تشغيل\s*البث|watch\s*now|^play$|^تشغيل$/i.test(label) && label.length < 90;
      });
      if (target) {
        try { target.click(); return true; } catch (_) {}
      }
      return false;
    }

    function handleCommand(command, payload) {
      if (command === 'server') {
        clickServer(payload && payload.number);
        setTimeout(tryAutoplay, 700);
      } else if (command === 'quality') {
        setQuality(payload);
      } else if (command === 'play' || command === 'autoplay') {
        const video = Array.from(document.querySelectorAll('video')).find(item => item.paused || item.ended);
        if (video) {
          try { const result = video.play(); if (result && result.catch) result.catch(() => {}); } catch (_) {}
        } else if (!document.querySelector('video')) {
          tryAutoplay();
        }
      } else if (command === 'pause') {
        const videos = Array.from(document.querySelectorAll('video'));
        let hasPlayerApi = false;
        for (const video of videos) {
          try { video.pause(); } catch (_) {}
        }
        try {
          if (typeof window.jwplayer === 'function') {
            const player = window.jwplayer();
            if (player && typeof player.pause === 'function') {
              hasPlayerApi = true;
              player.pause();
            }
          }
        } catch (_) {}
        try {
          if (window.videojs && typeof window.videojs.getPlayers === 'function') {
            const players = Object.values(window.videojs.getPlayers() || {});
            if (players.length) hasPlayerApi = true;
            players.forEach(player => {
              if (player && typeof player.pause === 'function') player.pause();
            });
          }
        } catch (_) {}
        if (!videos.length && !hasPlayerApi) {
          const pauseButton = Array.from(document.querySelectorAll(
            'button,[role="button"],[aria-label],[title],[class*="pause" i]'
          )).find(element => /pause|إيقاف مؤقت/i.test(labelOf(element)));
          if (pauseButton) {
            try { pauseButton.click(); } catch (_) {}
          }
        }
      } else if (command === 'refresh') {
        tryAutoplay();
      }
    }

    function localState() {
      const videos = Array.from(document.querySelectorAll('video'));
      const servers = collectServerButtons();
      const playing = videos.some(video => !video.paused && !video.ended) || playerApisPlaying();
      if (playing) {
        window.__aramPlaybackActive = true;
        removeOtherPlayerControls();
      }
      return {
        frameId: frameId,
        playing: playing,
        servers: [1, 2].filter(number => servers[number].length > 0),
        qualities: collectQualityOptions()
      };
    }

    function sendState() {
      const state = localState();
      if (window.top === window) {
        window.__aramFrameStates[frameId] = state;
      } else {
        try { window.top.postMessage({channel: CHANNEL, type: 'state', state: state}, '*'); } catch (_) {}
      }
    }

    function sendPreferredServerToFrame(frame) {
      try {
        const number = window.__aramPreferredServer || 1;
        frame.contentWindow.postMessage({
          channel: CHANNEL,
          type: 'command',
          command: 'server',
          payload: {number: number}
        }, '*');
      } catch (_) {}
    }

    function watchChildFrames() {
      for (const frame of document.querySelectorAll('iframe')) {
        if (frame.dataset.aramServerWatch === '1') continue;
        frame.dataset.aramServerWatch = '1';
        frame.addEventListener('load', function () {
          setTimeout(() => sendPreferredServerToFrame(frame), 350);
        });
        // Also cover frames that completed before the observer attached.
        setTimeout(() => sendPreferredServerToFrame(frame), 900);
      }
    }

    function scanAndClean() {
      const buttons = collectServerButtons();
      if (window.top === window && !window.__aramInitialServerClicked) {
        const preferred = window.__aramPreferredServer || 1;
        if (buttons[preferred] && buttons[preferred].length) {
          window.__aramInitialServerClicked = true;
          try { buttons[preferred][0].click(); } catch (_) {}
          setTimeout(tryAutoplay, 700);
        }
      }
      hideServerRows(buttons);
      removeShareAndUtilityButtons();
      removeOtherPlayerControls();
      removeKnownAdContainers();
      removePromotionalOverlays();
      watchChildFrames();
      sendState();
    }

    window.addEventListener('message', function (event) {
      const data = event.data;
      if (!data || data.channel !== CHANNEL) return;
      if (data.type === 'state' && window.top === window) {
        window.__aramFrameStates[data.state.frameId] = data.state;
        return;
      }
      if (data.type === 'command') {
        if (data.command === 'server' && data.payload &&
            (Number(data.payload.number) === 1 || Number(data.payload.number) === 2)) {
          window.__aramPreferredServer = Number(data.payload.number);
        }
        if (!data.payload || !data.payload.frameId || data.payload.frameId === frameId) {
          handleCommand(data.command, data.payload);
        }
        for (const frame of document.querySelectorAll('iframe')) {
          try { frame.contentWindow.postMessage(data, '*'); } catch (_) {}
        }
        sendState();
      }
      if (data.type === 'refresh-state') {
        sendState();
        for (const frame of document.querySelectorAll('iframe')) {
          try { frame.contentWindow.postMessage(data, '*'); } catch (_) {}
        }
      }
    });

    if (window.top === window) {
      window.__aramPreferredServer = window.__aramPreferredServer || 1;
      window.__aramDispatch = function (command, payload) {
        if (command === 'server' && payload && (Number(payload.number) === 1 || Number(payload.number) === 2)) {
          window.__aramPreferredServer = Number(payload.number);
        }
        window.postMessage({channel: CHANNEL, type: 'command', command: command, payload: payload || null}, '*');
      };
      window.__aramRefreshState = function () {
        scanAndClean();
        for (const frame of document.querySelectorAll('iframe')) {
          try { frame.contentWindow.postMessage({channel: CHANNEL, type: 'refresh-state'}, '*'); } catch (_) {}
        }
      };
      window.__aramGetState = function () {
        const states = Object.values(window.__aramFrameStates || {});
        const qualities = [];
        const servers = new Set();
        let playing = false;
        for (const state of states) {
          playing = playing || state.playing === true;
          (state.servers || []).forEach(number => servers.add(number));
          (state.qualities || []).forEach(option => qualities.push(Object.assign({}, option, {frameId: state.frameId})));
        }
        return {playing: playing, servers: Array.from(servers), qualities: qualities};
      };
    }

    scanAndClean();
    const observer = new MutationObserver(function () {
      if (window.__aramScanPending) return;
      window.__aramScanPending = true;
      setTimeout(function () {
        window.__aramScanPending = false;
        scanAndClean();
      }, 180);
    });
    try { observer.observe(document.documentElement, {childList: true, subtree: true}); } catch (_) {}

    let tries = 0;
    const autoTimer = setInterval(function () {
      tries++;
      const didPlay = tryAutoplay();
      if (didPlay || tries >= 35) clearInterval(autoTimer);
      scanAndClean();
    }, 900);
    setInterval(sendState, 1600);
  })();''';
}
