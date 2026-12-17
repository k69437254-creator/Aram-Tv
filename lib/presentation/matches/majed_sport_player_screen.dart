import 'dart:async';
import 'dart:convert';
import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../services/sports/majed_sport_ad_filter.dart';

class MatchPlayerServerOption {
  const MatchPlayerServerOption({required this.label, required this.uri});

  final String label;
  final Uri uri;
}

class _NativeProviderServerOption {
  const _NativeProviderServerOption({required this.number, required this.label});

  final int number;
  final String label;
}

class MajedSportPlayerScreen extends StatefulWidget {
  const MajedSportPlayerScreen({
    super.key,
    required this.playerUri,
    required this.matchTitle,
    required this.referrerUri,
    this.isTv = false,
    this.serverOptions = const [],
    this.nativeProviderControls = false,
  });

  final Uri playerUri;
  final String matchTitle;
  final Uri referrerUri;
  final bool isTv;
  final List<MatchPlayerServerOption> serverOptions;
  final bool nativeProviderControls;

  @override
  State<MajedSportPlayerScreen> createState() => _MajedSportPlayerScreenState();
}

class _MajedSportPlayerScreenState extends State<MajedSportPlayerScreen> {
  final MajedSportAdFilter _adFilter = MajedSportAdFilter.instance;
  InAppWebViewController? _controller;
  bool _webViewReady = false;
  bool _loading = true;
  bool _failed = false;
  bool _sourceTwoPlaybackPending = false;
  bool _isLandscape = false;
  int _selectedServerIndex = 0;
  List<_NativeProviderServerOption> _providerServerOptions = const [];
  int _selectedProviderServerNumber = 0;
  int _navigationGeneration = 0;
  bool _providerServerUserSelected = false;
  String? _currentMainFrameUrl;
  bool _allowManualMainFrameReload = false;
  String? _broadcastLogoDataUri;
  String? _broadcastBannerDataUri;

  @override
  void initState() {
    super.initState();
    _adFilter.registerPlayerDomain(widget.playerUri);
    unawaited(_preparePlayerSurface());
    // Network rules are initialized in parallel. They never delay WebView creation.
    unawaited(_adFilter.initialize());
  }

  Future<void> _preparePlayerSurface() async {
    await _loadBroadcastBrandAssets();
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

  Future<void> _loadBroadcastBrandAssets() async {
    // Disable only app-owned broadcast branding.
    // Preserve the source-two resolver and all playback behavior.
    _broadcastLogoDataUri = null;
    _broadcastBannerDataUri = null;
  }

  String get _playerDomScriptWithAssets => _playerDomScript
      .replaceAll(
        '__ARAM_BROADCAST_LOGO_SRC__',
        _broadcastLogoDataUri ?? '',
      )
      .replaceAll(
        '__ARAM_BROADCAST_BANNER_SRC__',
        _broadcastBannerDataUri ?? '',
      )
      .replaceAll(
        '__ARAM_NATIVE_PROVIDER_CONTROLS__',
        widget.nativeProviderControls ? 'true' : 'false',
      );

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

  Future<void> _injectPlayerScript(InAppWebViewController controller) async {
    try {
      await controller.evaluateJavascript(source: _playerDomScriptWithAssets);
    } catch (_) {
      // A frame may be navigating while the helper is installed.
    }
  }

  Future<bool> _waitForSourceTwoPlayback(
    InAppWebViewController controller,
    int generation,
  ) async {
    // Bounded start attempts only; never leave a polling or autoplay loop running.
    for (var attempt = 0; attempt < 30; attempt++) {
      if (!mounted || generation != _navigationGeneration) return false;
      try {
        if (attempt == 0 || attempt % 4 == 0) {
          await controller.evaluateJavascript(
            source: "if (window.__aramDispatch) window.__aramDispatch('source-two-autoplay', {});",
          );
        }
        await controller.evaluateJavascript(
          source: "if (window.__aramRefreshState) window.__aramRefreshState();",
        );
        // Child-frame state is returned through postMessage; allow that reply
        // to reach the top document before reading the aggregated state.
        await Future<void>.delayed(const Duration(milliseconds: 180));
        final dynamic playing = await controller.evaluateJavascript(
          source: r"""(() => {
            try {
              const state = window.__aramGetState && window.__aramGetState();
              if (state && state.playing === true) return true;
            } catch (_) {}
            try {
              return Array.from(document.querySelectorAll('video')).some(video =>
                !video.paused && !video.ended && video.readyState >= 2 &&
                video.videoWidth > 0 && video.videoHeight > 0 &&
                Number(video.currentTime) > 0
              );
            } catch (_) { return false; }
          })()""",
        );
        if (playing == true || '$playing'.trim().toLowerCase() == 'true') {
          return true;
        }
      } catch (_) {
        // A player frame can be navigating while the source is being started.
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    return false;
  }

  Future<void> _monitorSourceTwoPlayback(
    InAppWebViewController controller,
    int generation,
  ) async {
    final ready = await _waitForSourceTwoPlayback(controller, generation);
    if (!mounted || generation != _navigationGeneration) return;
    setState(() {
      _loading = false;
      // A timeout means playback could not be confirmed automatically, not
      // that the provider is offline. Keep the WebView visible for a real tap.
      _failed = false;
      _sourceTwoPlaybackPending = !ready;
    });
  }

  Future<void> _selectExternalServer(int index) async {
    if (index < 0 ||
        index >= widget.serverOptions.length ||
        index == _selectedServerIndex) {
      return;
    }
    final option = widget.serverOptions[index];
    final controller = _controller;
    if (controller == null) return;

    setState(() {
      _selectedServerIndex = index;
      _loading = true;
      _failed = false;
    });
    _allowManualMainFrameReload = true;
    try {
      await controller.loadUrl(
        urlRequest: URLRequest(
          url: WebUri(option.uri.toString()),
          headers: <String, String>{
            'Referer': widget.referrerUri.toString(),
          },
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }
  Future<void> _selectProviderServer(int number) async {
    if (!widget.nativeProviderControls ||
        _loading ||
        !_providerServerOptions.any((option) => option.number == number)) {
      return;
    }
    final controller = _controller;
    if (controller == null) return;

    setState(() {
      _selectedProviderServerNumber = number;
      _providerServerUserSelected = true;
      _loading = true;
      _failed = false;
      _sourceTwoPlaybackPending = false;
    });
    try {
      await controller.evaluateJavascript(
        source: "if (window.__aramDispatch) window.__aramDispatch('server', {number: $number});",
      );
      await Future<void>.delayed(const Duration(milliseconds: 850));
      await _injectPlayerScript(controller);
      final generation = _navigationGeneration;
      if (!mounted || generation != _navigationGeneration) return;
      setState(() {
        _loading = false;
        _failed = false;
      });
      unawaited(_monitorSourceTwoPlayback(controller, generation));
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
    }
  }

  Future<void> _toggleLandscape() async {
    final nextLandscape = !_isLandscape;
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
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      if (mounted) setState(() => _isLandscape = nextLandscape);
    } catch (_) {
      // Preserve playback even when the device launcher rejects orientation.
    }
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
                    // Some providers reject direct player navigation unless the
                    // original match page is retained as the HTTP Referer.
                    headers: <String, String>{
                      'Referer': widget.referrerUri.toString(),
                    },
                  ),
                  initialUserScripts: UnmodifiableListView<UserScript>([
                    UserScript(
                      source: _playerDomScriptWithAssets,
                      injectionTime: UserScriptInjectionTime.AT_DOCUMENT_END,
                      forMainFrameOnly: false,
                    ),
                  ]),
                  initialSettings: InAppWebViewSettings(
                    javaScriptEnabled: true,
                    javaScriptCanOpenWindowsAutomatically: false,
                    supportMultipleWindows: false,
                    mediaPlaybackRequiresUserGesture: widget.nativeProviderControls ? false : true,
                    supportZoom: false,
                    builtInZoomControls: false,
                    displayZoomControls: false,
                    enableViewportScale: false,
                    allowsInlineMediaPlayback: true,
                    isElementFullscreenEnabled: true,
                    thirdPartyCookiesEnabled: true,
                    safeBrowsingEnabled: true,
                    useShouldOverrideUrlLoading: true,
                    useShouldInterceptRequest: true,
                    transparentBackground: false,
                  ),
                  onWebViewCreated: (controller) {
                    _controller = controller;
                    controller.addJavaScriptHandler(
                      handlerName: 'aramLiveHdProviderServersFound',
                      callback: (args) async {
                        if (!widget.nativeProviderControls || !mounted || args.isEmpty) {
                          return false;
                        }
                        final payload = args.first;
                        if (payload is! Map || payload['options'] is! List) {
                          return false;
                        }
                        final merged = <int, _NativeProviderServerOption>{
                          for (final option in _providerServerOptions)
                            option.number: option,
                        };
                        for (final item in payload['options'] as List) {
                          if (item is! Map) continue;
                          final number = int.tryParse('${item['number'] ?? ''}') ?? 0;
                          if (number != 1 && number != 2) continue;
                          final label = '${item['label'] ?? ''}'
                              .replaceAll(RegExp(r'\s+'), ' ')
                              .trim();
                          if (label.isEmpty || label.length > 42) continue;
                          merged.putIfAbsent(
                            number,
                            () => _NativeProviderServerOption(number: number, label: label),
                          );
                        }
                        final next = merged.values.toList()
                          ..sort((a, b) => a.number.compareTo(b.number));
                        final changed = next.length != _providerServerOptions.length ||
                            List<bool>.generate(next.length, (index) =>
                              next[index].number != _providerServerOptions[index].number ||
                              next[index].label != _providerServerOptions[index].label,
                            ).any((value) => value);
                        if (changed && next.isNotEmpty) {
                          setState(() {
                            _providerServerOptions = next;
                            if (!_providerServerUserSelected ||
                                !next.any((item) => item.number == _selectedProviderServerNumber)) {
                              _selectedProviderServerNumber = next.any((item) => item.number == 1)
                                  ? 1
                                  : next.first.number;
                            }
                          });
                        }
                        return true;
                      },
                    );
                  },
                  onLoadStart: (controller, url) {
                    _navigationGeneration++;
                    _currentMainFrameUrl = url?.toString();
                    _allowManualMainFrameReload = false;
                    if (!mounted) return;
                    setState(() {
                      _loading = true;
                      _failed = false;
                      _providerServerOptions = const [];
                      _selectedProviderServerNumber = 0;
                      _providerServerUserSelected = false;
                      _sourceTwoPlaybackPending = false;
                    });
                  },
                  onLoadStop: (controller, url) async {
                    if (!mounted) return;
                    final generation = _navigationGeneration;
                    if (!widget.nativeProviderControls) {
                      setState(() => _loading = false);
                      unawaited(_injectPlayerScript(controller));
                      return;
                    }
                    await _injectPlayerScript(controller);
                    if (!mounted || generation != _navigationGeneration) return;
                    setState(() {
                      _loading = false;
                      _failed = false;
                      _sourceTwoPlaybackPending = false;
                    });
                    // Keep the real provider surface touchable while playback
                    // is confirmed in the background. If autoplay is rejected,
                    // the viewer can use the provider's own play control.
                    unawaited(_monitorSourceTwoPlayback(controller, generation));
                  },
                  onReceivedError: (controller, request, error) {
                    if (request.isForMainFrame == true && mounted) {
                      setState(() {
                        _loading = false;
                        _failed = true;
                      });
                    }
                  },
                  shouldOverrideUrlLoading:
                      (controller, navigationAction) async {
                        final raw =
                            navigationAction.request.url?.toString() ?? '';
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
                        if (_allowManualMainFrameReload) {
                          _allowManualMainFrameReload = false;
                        } else if (_currentMainFrameUrl == raw &&
                            navigationAction.hasGesture != true &&
                            navigationAction.isRedirect != true) {
                          // Block a script-triggered reload of the same player URL.
                          // User-initiated navigations and redirects remain allowed.
                          return NavigationActionPolicy.CANCEL;
                        }
                        final isKnownServerHost = widget.serverOptions.any(
                          (server) => server.uri.host.toLowerCase() == uri.host.toLowerCase(),
                        );
                        // Trust only the player URL discovered from LiveHD's
                        // selected iframe and the explicit server-option URLs.
                        // A redirect alone is not evidence that a new host is a
                        // player: keep ad/tracker block rules active for redirects.
                        if (_adFilter.shouldBlock(uri) && !isKnownServerHost) {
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
                      if (!_adFilter.shouldBlockEmbeddedDocument(uri))
                        return null;
                    } else if (!_adFilter.shouldBlockPlayerSubresource(uri)) {
                      return null;
                    }
                    return _emptyBlockedResponse();
                  },
                )
              else
                const Center(
                  child: CircularProgressIndicator(color: Color(0xFFC9A75B)),
                ),
              if (_loading && !widget.nativeProviderControls)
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
              if (_failed && !widget.nativeProviderControls)
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.cloud_off_rounded,
                        color: Colors.white70,
                        size: 42,
                      ),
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
                          _allowManualMainFrameReload = true;
                          _controller?.reload();
                        },
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text('إعادة المحاولة'),
                      ),
                    ],
                  ),
                ),
              if (widget.serverOptions.length > 1)
                Positioned(
                  top: 12,
                  left: 10,
                  right: 10,
                  child: SafeArea(
                    top: false,
                    bottom: false,
                    child: Center(
                      child: Container(
                        constraints: BoxConstraints(
                          maxWidth: widget.isTv ? 980 : double.infinity,
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                        decoration: BoxDecoration(
                          color: const Color(0xE80D1420),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: const Color(0x665C4D30)),
                        ),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (var index = 0; index < widget.serverOptions.length; index++)
                                Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 3),
                                  child: ChoiceChip(
                                    label: Text(
                                      widget.serverOptions[index].label,
                                      style: TextStyle(
                                        color: index == _selectedServerIndex
                                            ? const Color(0xFF10141B)
                                            : Colors.white,
                                        fontSize: widget.isTv ? 15 : 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    selected: index == _selectedServerIndex,
                                    selectedColor: const Color(0xFFC9A75B),
                                    backgroundColor: const Color(0xCC1A2433),
                                    side: const BorderSide(color: Color(0x555C4D30)),
                                    showCheckmark: false,
                                    onSelected: _loading
                                        ? null
                                        : (selected) {
                                            if (selected) {
                                              unawaited(_selectExternalServer(index));
                                            }
                                          },
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (widget.nativeProviderControls && _providerServerOptions.isNotEmpty)
                Positioned(
                  top: widget.serverOptions.length > 1 ? 72 : 12,
                  left: 10,
                  right: 10,
                  child: SafeArea(
                    top: false,
                    bottom: false,
                    child: Center(
                      child: Container(
                        constraints: BoxConstraints(
                          maxWidth: widget.isTv ? 980 : double.infinity,
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                        decoration: BoxDecoration(
                          color: const Color(0xE80D1420),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: const Color(0x665C4D30)),
                        ),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (final option in _providerServerOptions)
                                Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 3),
                                  child: ChoiceChip(
                                    label: Text(
                                      option.label,
                                      style: TextStyle(
                                        color: option.number == _selectedProviderServerNumber
                                            ? const Color(0xFF10141B)
                                            : Colors.white,
                                        fontSize: widget.isTv ? 15 : 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    selected: option.number == _selectedProviderServerNumber,
                                    selectedColor: const Color(0xFFC9A75B),
                                    backgroundColor: const Color(0xCC1A2433),
                                    side: const BorderSide(color: Color(0x555C4D30)),
                                    showCheckmark: false,
                                    onSelected: _loading
                                        ? null
                                        : (selected) {
                                            if (selected) {
                                              unawaited(_selectProviderServer(option.number));
                                            }
                                          },
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (!widget.isTv)
                Positioned(
                  right: 16,
                  bottom: 14,
                  child: SafeArea(
                    top: false,
                    left: false,
                    child: _control(
                      icon: _isLandscape
                          ? Icons.fullscreen_exit_rounded
                          : Icons.fullscreen_rounded,
                      tooltip: _isLandscape
                          ? 'العودة للوضع العمودي'
                          : 'ملء الشاشة أفقياً',
                      onPressed: _toggleLandscape,
                      size: 52,
                    ),
                  ),
                ),
              if (_failed && widget.nativeProviderControls)
                const Positioned.fill(
                  child: ColoredBox(
                    color: Colors.black,
                    child: Center(
                      child: Text(
                        'المباراة غير متاحة حاليًا',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              if (_sourceTwoPlaybackPending && widget.nativeProviderControls)
                Positioned(
                  top: widget.serverOptions.length > 1 ? 72 : 12,
                  left: 10,
                  right: 10,
                  child: SafeArea(
                    bottom: false,
                    child: IgnorePointer(
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: const Color(0xD90D1420),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: const Color(0x66C9A75B)),
                          ),
                          child: const Text(
                            'لم يتأكد التشغيل التلقائي — اضغط زر التشغيل داخل المشغّل',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (_loading && widget.nativeProviderControls)
                const Positioned.fill(
                  child: ColoredBox(
                    color: Colors.black,
                    child: Center(
                      child: Text(
                        'جارٍ تجهيز مشغل المباراة',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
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
    const ARAM_NATIVE_PROVIDER_CONTROLS = __ARAM_NATIVE_PROVIDER_CONTROLS__;
    const ARAM_BROADCAST_LOGO_SRC = '__ARAM_BROADCAST_LOGO_SRC__';
    const ARAM_BROADCAST_BANNER_SRC = '__ARAM_BROADCAST_BANNER_SRC__';
    const frameId = Math.random().toString(36).slice(2);
    const promoText = /توقعات|كرة\s*القدم|المراهنات|مراهنات|رهانات|615\s*ألف|مشترك|ربح\s*يومي|انضم\s*الآن|قناة\s*المراهنات|تلجرام|تيليجرام|telegram|sports?\s*betting|bet\s*now|casino|bookmaker|sponsored|advertisement|promo|مراهنات|توقعات/i;
    const antiAdblockText = /(?:يرجى|نرجو|الرجاء)?\s*(?:تعطيل|إيقاف|اغلاق|إغلاق)\s*(?:مانع|حاجب)\s*(?:الإعلانات|الاعلانات|الإعلان|الاعلان)|(?:disable|turn\s*off|deactivate)\s+(?:your\s+)?ad[\s-]?block(?:er)?|ad[\s-]?block(?:er)?\s+(?:detected|required|enabled)/i;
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
      // The provider labels its default source "البث الرئيسي", not "Server 1".
      if (/(?:البث|بث)\s*(?:الرئيسي|الرئيس|الأساسي|الاساسي)|(?:main|primary)\s*(?:broadcast|stream)/i.test(raw)) return 1;
      if (ARAM_NATIVE_PROVIDER_CONTROLS && /(?:البث|بث)\s*(?:الأول|الاول|1|١)/i.test(raw)) return 1;
      if (/(?:البث|بث)\s*(?:الثاني|2|٢)|(?:السيرفر|سيرفر)\s*(?:الثاني|2|٢)|(?:server|stream)\s*2\b/i.test(raw)) return 2;
      if (ARAM_NATIVE_PROVIDER_CONTROLS && /(?:السيرفر|سيرفر|stream|server)\s*1\b/i.test(raw)) return 1;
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
    function hideNativeProviderServerRows(buttons) {
      // This helper is exclusive to source two's accepted native server UI.
      // Keep the source-one provider's server buttons visible and interactive.
      if (!ARAM_NATIVE_PROVIDER_CONTROLS) return;
      // Hide the actual provider buttons even when their shared wrapper also
      // contains the video iframe. The app's native server controls dispatch
      // click() to these retained DOM nodes when the user changes server.
      for (const number of [1, 2]) {
        for (const button of buttons[number]) {
          hideElement(button);
          let parent = button.parentElement;
          for (let depth = 0; parent && depth < 4; depth++, parent = parent.parentElement) {
            const rect = parent.getBoundingClientRect();
            const text = cleanText(parent.innerText || parent.textContent);
            const one = ARAM_NATIVE_PROVIDER_CONTROLS
              ? /(?:server|stream|سيرفر|بث)\s*(?:1|١)|البث\s*(?:الأول|الاول|الرئيسي)/i.test(text)
              : /(?:server|سيرفر)\s*1|(?:server|سيرفر)\s*١/i.test(text);
            const two = ARAM_NATIVE_PROVIDER_CONTROLS
              ? /(?:server|stream|سيرفر|بث)\s*(?:2|٢)|البث\s*(?:الثاني)/i.test(text)
              : /(?:server|سيرفر)\s*2|(?:server|سيرفر)\s*٢/i.test(text);
            if (isPlayerContainer(parent)) break;
            if (rect.width > 100 && rect.height > 0 && rect.height < 190 && one && two) {
              hideElement(parent);
              break;
            }
          }
        }
      }
    }
    function publishNativeProviderServers(buttons) {
      if (!ARAM_NATIVE_PROVIDER_CONTROLS) return;
      const options = [];
      for (const number of [1, 2]) {
        const button = (buttons[number] || []).find(el =>
          cleanText(el.innerText || el.textContent || el.getAttribute('aria-label') || el.getAttribute('title'))
        );
        if (!button) continue;
        const label = cleanText(
          button.innerText || button.textContent ||
          button.getAttribute('aria-label') || button.getAttribute('title')
        ).slice(0, 42);
        if (label) options.push({number: number, label: label});
      }
      if (!options.length) return;
      const signature = options.map(option => option.number + ':' + option.label).join('|');
      const bridge = window.flutter_inappwebview;
      if (!bridge || typeof bridge.callHandler !== 'function') return;
      if (window.__aramNativeProviderAcceptedSignature === signature) {
        hideNativeProviderServerRows(buttons);
        return;
      }
      if (window.__aramNativeProviderPendingSignature === signature) return;
      window.__aramNativeProviderPendingSignature = signature;
      const hideWhenAccepted = result => {
        window.__aramNativeProviderPendingSignature = '';
        if (result === true) {
          window.__aramNativeProviderAcceptedSignature = signature;
          hideNativeProviderServerRows(buttons);
        }
      };
      try {
        const result = bridge.callHandler('aramLiveHdProviderServersFound', {
          frameId: frameId,
          href: String(location.href || ''),
          options: options
        });
        if (result && typeof result.then === 'function') {
          result.then(hideWhenAccepted).catch(() => {
            window.__aramNativeProviderPendingSignature = '';
          });
        } else {
          hideWhenAccepted(result);
        }
      } catch (_) {
        window.__aramNativeProviderPendingSignature = '';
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
    function removeFloatingPromoFrames() {
      for (const frame of document.querySelectorAll('iframe')) {
        const rect = frame.getBoundingClientRect();
        if (rect.width <= 0 || rect.height <= 0) continue;
        const src = String(frame.getAttribute('src') || '').toLowerCase();
        const marker = [
          frame.id, String(frame.className || ''),
          frame.getAttribute('title'), frame.getAttribute('name'),
          frame.getAttribute('aria-label')
        ].filter(Boolean).join(' ').toLowerCase();
        const descriptor = src + ' ' + marker;
        const explicitPromo = /telegram|t\.me|casino|betting|sportsbook|advert|popunder|popup|sponsor|promo|doubleclick|googlesyndication|popads|popcash|مراهنات|توقعات/i.test(descriptor);
        const recognizablePlayer = /player|video|stream|live|jwplayer|\.m3u8|\.mpd|\.mp4|\.m4s|\.ts(?:[?#]|$)/i.test(descriptor);
        if (recognizablePlayer && !explicitPromo) continue;

        let floating = false;
        let highLayer = false;
        for (let node = frame, depth = 0; node && depth < 5; node = node.parentElement, depth++) {
          const style = getComputedStyle(node);
          const z = Number.parseInt(style.zIndex || '0', 10);
          if (style.position === 'fixed' || style.position === 'absolute') floating = true;
          if (Number.isFinite(z) && z >= 10) highLayer = true;
        }
        const mediumOverlay =
          rect.width >= Math.max(140, window.innerWidth * 0.18) &&
          rect.height >= Math.max(100, window.innerHeight * 0.12) &&
          rect.width < window.innerWidth * 0.96 &&
          rect.height < window.innerHeight * 0.96;
        // A named promotional iframe is removed directly. Unknown floating
        // overlays are removed only when layered above the player; stream frames
        // identified by their URL or player class are protected.
        if (mediumOverlay &&
            (explicitPromo || (!recognizablePlayer && floating && highLayer))) {
          hideElement(frame);
        }
      }
    }
    function promotionalRoot(element) {
      let best = element;
      for (let node = element, depth = 0;
           node && node !== document.body && node !== document.documentElement && depth < 12;
           node = node.parentElement, depth++) {
        // Never choose a node that contains the actual video, iframe, or canvas.
        // A promotional label can be nested inside the player page itself.
        if (isPlayerContainer(node)) break;
        const rect = node.getBoundingClientRect();
        const style = getComputedStyle(node);
        const marker = ((node.id || '') + ' ' + String(node.className || '')).toLowerCase();
        const role = node.getAttribute('role') || '';
        const dialog = node.matches('dialog,[role="dialog"],[aria-modal="true"]') || role === 'alertdialog';
        const marked = /popup|modal|advert|banner|promo|sponsor|overlay|telegram|betting/i.test(marker);
        const z = Number.parseInt(style.zIndex || '0', 10);
        const floating = (style.position === 'fixed' || style.position === 'absolute') &&
          Number.isFinite(z) && z >= 3;
        const suitableSize = rect.width > 100 && rect.height > 55 &&
          rect.width < window.innerWidth * 1.03 && rect.height < window.innerHeight * 0.92;
        const actionCount = node.querySelectorAll('button,a,[role="button"]').length;
        if (suitableSize && (dialog || marked || floating || actionCount > 0)) {
          best = node;
        }
      }
      return best;
    }
    function removePromotionalOverlays() {
      const selector = 'div,section,aside,article,dialog,a,button,p,span,' +
        '[role="dialog"],[role="alertdialog"],[aria-modal="true"],' +
        '[class*="popup" i],[class*="modal" i],[id*="popup" i],[id*="modal" i]';
      for (const element of document.querySelectorAll(selector)) {
        const text = cleanText([element.innerText, element.textContent,
          element.getAttribute('aria-label'), element.getAttribute('title')].filter(Boolean).join(' '));
        if (!text || text.length > 1100) continue;
        const antiAdblock = antiAdblockText.test(text);
        const promotional = promoText.test(text) || antiAdblockText.test(text);
        if (!promotional) continue;

        if (isPlayerContainer(element)) continue;
        const root = promotionalRoot(element);
        if (!root || root === document.body || root === document.documentElement ||
            isPlayerContainer(root)) continue;

        if (antiAdblock) {
          // Do not click provider retry controls or hide them automatically.
          // Some providers reload the player when Retry is clicked; leave that action to the user.
          continue;
        }
        if (root.dataset) root.dataset.aramPromoChecked = '1';
        hideElement(root);
      }
    }
    // Remove only the identifiable Telegram/betting card layered over the player.
    // The real video/player container and all of its controls are hard boundaries.
    function removeBettingTelegramOverlays() {
      const telegramSelector =
        'a[href*="t.me/" i],a[href*="telegram.me/" i],a[href^="tg:" i]';
      const bettingTerms = /مراهنات|المراهنة|1xbet|melbet|linebet|sports?\s*betting|betting|casino/i;
      const promoSignature = /615\s*ألف|نسبة\s*نجاح\s*95\s*%|قناة\s*المراهنات|انضم.{0,35}(?:مشترك|الآن)/i;
      const candidates = document.querySelectorAll(
        'body div,body section,body aside,body article,body [role="dialog"],body [aria-modal="true"]'
      );

      for (const candidate of candidates) {
        if (!candidate || isPlayerContainer(candidate)) continue;
        if (candidate.dataset && candidate.dataset.aramBettingPromoHidden === '1') continue;

        const text = cleanText(candidate.innerText || candidate.textContent || '');
        if (!text || text.length > 1600 || !bettingTerms.test(text)) continue;

        const hasTelegramLink = candidate.matches(telegramSelector) ||
          !!candidate.querySelector(telegramSelector);
        const hasPromoSignature = promoSignature.test(text);
        if (!hasTelegramLink && !hasPromoSignature) continue;

        let overlay = null;
        for (let node = candidate, depth = 0;
             node && node !== document.body && node !== document.documentElement && depth < 8;
             node = node.parentElement, depth++) {
          // Never climb into, select, or hide an ancestor containing the player.
          if (isPlayerContainer(node)) break;
          if (node.dataset && node.dataset.aramBettingPromoHidden === '1') break;

          const rect = node.getBoundingClientRect();
          const style = getComputedStyle(node);
          const marker = ((node.id || '') + ' ' + String(node.className || '')).toLowerCase();
          const roleDialog = node.matches('dialog,[role="dialog"],[aria-modal="true"]');
          const zIndex = Number.parseInt(style.zIndex || '0', 10);
          const overlayLike = style.position === 'fixed' || style.position === 'absolute' ||
            roleDialog || (Number.isFinite(zIndex) && zIndex >= 10) ||
            /popup|modal|overlay|advert|banner|promo|sponsor|telegram|betting/i.test(marker);
          const cardSized = rect.width >= Math.max(140, window.innerWidth * 0.28) &&
            rect.width <= window.innerWidth * 1.03 &&
            rect.height >= 75 && rect.height <= window.innerHeight * 0.88;

          if (overlayLike && cardSized) overlay = node;
          if (node.parentElement && isPlayerContainer(node.parentElement)) break;
        }

        if (!overlay || overlay === document.body || overlay === document.documentElement ||
            isPlayerContainer(overlay)) continue;
        if (overlay.dataset) overlay.dataset.aramBettingPromoHidden = '1';
        hideElement(overlay);
      }
    }

    function isPlaybackStartControl(element) {
      if (!element || !element.matches) return false;
      const label = labelOf(element);
      const marker = ((element.id || '') + ' ' + String(element.className || '')).toLowerCase();
      const startSelectors = [
        '.vjs-big-play-button', '.vjs-play-control',
        '.plyr__control--overlaid', '.plyr__control[data-plyr="play"]',
        '[data-plyr="play"]', '.jw-display', '.jw-display-icon-container',
        '.jw-icon-display', '.mejs-overlay-button', '.mejs-playpause-button',
        '.fp-play', '.ytp-large-play-button', '.ytp-play-button',
        '[data-testid*="play" i]', '[data-action="play"]',
        '[aria-label*="play" i]', '[title*="play" i]',
        '[aria-label*="تشغيل"]', '[title*="تشغيل"]',
        '[class*="play-button" i]', '[class*="play_button" i]',
        '[class*="playButton" i]', '[class*="play-icon" i]',
        '[class*="playIcon" i]', '[class*="start-button" i]',
        '[class*="startButton" i]',
        '[id*="play-button" i]', '[id*="play_button" i]',
        '[id*="playButton" i]'
      ].join(',');
      if (element.matches(startSelectors)) return true;
      if (/(?:\bplay\b|\bstart\b|\bwatch\b|تشغيل|ابدأ|مشاهدة)/i.test(label)) return true;
      if (/(?:^|[\s_-])(?:jwplayer|video-js|vjs|plyr|mejs|flowplayer)(?:$|[\s_-])/i.test(marker)) return true;
      return !!element.closest(
        '.video-js,.jwplayer,.jwplayer-container,.plyr,.mejs-container,.flowplayer,' +
        '[class*="player-control" i],[class*="video-control" i]'
      );
    }

    function overlapsPlayerSurface(element) {
      if (!element || !element.getBoundingClientRect) return false;
      const rect = element.getBoundingClientRect();
      if (rect.width <= 0 || rect.height <= 0) return false;
      const area = rect.width * rect.height;
      for (let node = element.parentElement, depth = 0;
           node && depth < 8; node = node.parentElement, depth++) {
        const media = node.querySelectorAll('video,iframe,canvas');
        for (const surface of media) {
          if (surface === element) continue;
          const mediaRect = surface.getBoundingClientRect();
          const width = Math.max(0, Math.min(rect.right, mediaRect.right) - Math.max(rect.left, mediaRect.left));
          const height = Math.max(0, Math.min(rect.bottom, mediaRect.bottom) - Math.max(rect.top, mediaRect.top));
          if (width * height >= area * 0.30) return true;
        }
        if (node === document.body || node === document.documentElement) break;
      }
      return false;
    }

    function isExplicitPlaybackClick(element) {
      if (!element || !element.matches) return false;
      const playSelectors = [
        '.vjs-big-play-button', '.vjs-play-control',
        '.plyr__control--overlaid', '.plyr__control[data-plyr="play"]',
        '[data-plyr="play"]', '.jw-display', '.jw-display-icon-container',
        '.jw-icon-display', '.mejs-overlay-button', '.mejs-playpause-button',
        '.fp-play', '.ytp-large-play-button', '.ytp-play-button',
        '[data-testid*="play" i]', '[data-action="play"]',
        '[aria-label*="play" i]', '[title*="play" i]',
        '[aria-label*="تشغيل"]', '[title*="تشغيل"]',
        '[class*="play-button" i]', '[class*="play_button" i]',
        '[class*="playButton" i]', '[class*="play-icon" i]',
        '[class*="playIcon" i]', '[class*="start-button" i]',
        '[class*="startButton" i]',
        '[id*="play-button" i]', '[id*="play_button" i]',
        '[id*="playButton" i]'
      ].join(',');
      if (element.matches(playSelectors)) return true;
      const label = labelOf(element);
      return /(?:اضغط\s*لتشغيل\s*البث|تشغيل\s*البث|watch\s*now|^\s*play\s*$|^\s*تشغيل\s*$|ابدأ\s*(?:البث|المشاهدة)?)/i.test(label) &&
        label.length < 180;
    }

    // A trusted tap anywhere inside the actual player surface is a manual
    // gesture too. Some providers use custom play buttons without known labels.
    // This never auto-starts playback: it only grants permission after user input.
    function isPlayerSurfaceClick(element) {
      if (!element || !element.matches) return false;
      if (element.matches('video,audio,canvas')) return true;
      try {
        return !!element.closest(
          'video,audio,canvas,.jwplayer,.jwplayer-container,.video-js,.plyr,' +
          '.mejs-container,.flowplayer,[class*="player-control" i],' +
          '[class*="video-control" i],[id*="player" i],[id*="video-player" i]'
        );
      } catch (_) {
        return false;
      }
    }

    function setMediaAudioEnabled() {
      for (const media of document.querySelectorAll('video,audio')) {
        try {
          media.autoplay = false;
          media.removeAttribute('autoplay');
          media.defaultMuted = false;
          media.removeAttribute('muted');
          media.muted = false;
          media.volume = 1;
        } catch (_) {}
      }
      try {
        if (typeof window.jwplayer === 'function') {
          const player = window.jwplayer();
          if (player && typeof player.setMute === 'function') player.setMute(false);
          if (player && typeof player.setVolume === 'function') player.setVolume(100);
        }
      } catch (_) {}
      try {
        if (window.videojs && typeof window.videojs.getPlayers === 'function') {
          Object.values(window.videojs.getPlayers() || {}).forEach(player => {
            try {
              if (player && typeof player.muted === 'function') player.muted(false);
              if (player && typeof player.volume === 'function') player.volume(1);
            } catch (_) {}
          });
        }
      } catch (_) {}
    }

    function pauseMediaForServerChange() {
      for (const media of document.querySelectorAll('video,audio')) {
        try { media.pause(); } catch (_) {}
      }
      try {
        if (typeof window.jwplayer === 'function') {
          const player = window.jwplayer();
          if (player && typeof player.pause === 'function') player.pause();
        }
      } catch (_) {}
      try {
        if (window.videojs && typeof window.videojs.getPlayers === 'function') {
          Object.values(window.videojs.getPlayers() || {}).forEach(player => {
            try { if (player && typeof player.pause === 'function') player.pause(); } catch (_) {}
          });
        }
      } catch (_) {}
    }

    function attemptSourceTwoAutoplay() {
      if (!ARAM_NATIVE_PROVIDER_CONTROLS) return false;
      let attempted = false;
      const tryMedia = media => {
        if (!media) return;
        try { media.muted = false; media.volume = 1; } catch (_) {}
        if (!media.paused && !media.ended) return;
        try {
          const result = media.play();
          if (result && typeof result.catch === 'function') result.catch(() => {});
          attempted = true;
        } catch (_) {}
      };
      for (const media of document.querySelectorAll('video,audio')) tryMedia(media);
      try {
        if (typeof window.jwplayer === 'function') {
          const player = window.jwplayer();
          if (player && typeof player.play === 'function' &&
              (!player.getState || player.getState() !== 'playing')) {
            player.play();
            attempted = true;
          }
        }
      } catch (_) {}
      try {
        if (window.videojs && typeof window.videojs.getPlayers === 'function') {
          Object.values(window.videojs.getPlayers() || {}).forEach(player => {
            try {
              if (!player || typeof player.play !== 'function') return;
              let paused = true;
              if (typeof player.paused === 'function') paused = player.paused();
              else if (typeof player.paused === 'boolean') paused = player.paused;
              if (!paused) return;
              const result = player.play();
              if (result && typeof result.catch === 'function') result.catch(() => {});
              attempted = true;
            } catch (_) {}
          });
        }
      } catch (_) {}
      return attempted;
    }

    function notifyServerSelection() {
      // Stop only the previous source. The selected provider remains responsible
      // for its native start control; no JavaScript play permission is required.
      pauseMediaForServerChange();
      const message = {channel:CHANNEL,type:'command',command:'server-selected',payload:null};
      document.querySelectorAll('iframe').forEach(frame => {
        try { frame.contentWindow.postMessage(message, '*'); } catch (_) {}
      });
    }

    function installManualPlaybackAudioHandler() {
      let lastMediaGestureAt = 0;
      let lastServerGestureAt = 0;

      function handleTrustedPlayerGesture(event) {
        if (event.isTrusted !== true) return;
        let node = event.target && event.target.nodeType === 1
          ? event.target
          : event.target && event.target.parentElement;
        let serverTarget = false;
        let playbackTarget = false;
        const clickable = 'button,a,[role="button"],[onclick],[tabindex],input[type="button"],[class*="server" i],[id*="server" i]';

        for (let depth = 0; node && depth < 8; depth++, node = node.parentElement) {
          if (!serverTarget && node.matches && node.matches(clickable) && serverNumber(node) > 0) {
            serverTarget = true;
          }
          if (!playbackTarget && isExplicitPlaybackClick(node)) playbackTarget = true;
          if (!playbackTarget && isPlayerSurfaceClick(node)) playbackTarget = true;
        }

        const now = Date.now();
        if (serverTarget) {
          if (now - lastServerGestureAt >= 250) {
            lastServerGestureAt = now;
            notifyServerSelection();
          }
          return;
        }
        if (!playbackTarget || now - lastMediaGestureAt < 180) return;
        lastMediaGestureAt = now;
        setMediaAudioEnabled();
        setTimeout(setMediaAudioEnabled, 180);
        setTimeout(setMediaAudioEnabled, 650);
      }

      // Capture the real gesture before provider pointer/touch handlers run.
      // Playback itself is never intercepted; Android WebView enforces the
      // mediaPlaybackRequiresUserGesture setting natively.
      for (const eventName of ['pointerdown', 'touchstart', 'mousedown', 'click']) {
        document.addEventListener(eventName, handleTrustedPlayerGesture, true);
      }
    }

    function isPreferredFitFullscreenControl(element) {
      const label = labelOf(element);
      const marker = ((element.id || '') + ' ' + String(element.className || '')).toLowerCase();
      return /ملء\s*الشاشة\s*بدون\s*تقطيع|fit.{0,30}(?:screen|fullscreen|contain)|(?:screen|fullscreen).{0,30}(?:fit|contain)|aspect.{0,20}fit/i.test(label + ' ' + marker);
    }

    function preserveVideoAspectRatio() {
      for (const video of document.querySelectorAll('video')) {
        try {
          if (video.style.getPropertyValue('object-fit') !== 'contain' ||
              video.style.getPropertyPriority('object-fit') !== 'important') {
            video.style.setProperty('object-fit', 'contain', 'important');
          }
        } catch (_) {}
      }
    }

    function removeShareAndUtilityButtons() {
      const selector = 'button,a,[role="button"],[onclick],[tabindex],input[type="button"],' +
        '[class*="share" i],[id*="share" i],[class*="social" i],[id*="social" i],' +
        '[class*="embed" i],[id*="embed" i],[class*="source" i],[id*="source" i]';
      let keptPreferredFitFullscreen = false;
      for (const element of document.querySelectorAll(selector)) {
        if (!isVisible(element) || isPlayerContainer(element)) continue;
        if (isPreferredFitFullscreenControl(element)) {
          if (!keptPreferredFitFullscreen) {
            keptPreferredFitFullscreen = true;
            continue;
          }
          hideElement(element);
          continue;
        }
        const label = labelOf(element);
        const marker = ((element.id || '') + ' ' + String(element.className || '')).toLowerCase();
        const rect = element.getBoundingClientRect();
        const small = rect.width > 0 && rect.width <= 145 &&
          rect.height > 0 && rect.height <= 105;
        const server = serverNumber(element) > 0 ||
          /(?:server|سيرفر)\s*[12١٢]/i.test(label);
        if (server || isPlaybackStartControl(element)) continue;

        const share = shareText.test(label) || /share|social/i.test(marker) ||
          /(?:t\.me\/share|facebook\.com\/sharer|wa\.me\/|twitter\.com\/intent)/i.test(element.href || '');
        const utility = toolText.test(label + ' ' + marker) ||
          /embed|source|refresh|reload|switch|تحديث|المصدر|تبديل/i.test(label + ' ' + marker);
        const fullscreen = /fullscreen|full-screen|screenfull|expand|ملء\s*الشاشة|تكبير|شاشة\s*كاملة/i.test(label + ' ' + marker) ||
          element.matches('.vjs-fullscreen-control,.jw-icon-fullscreen,.plyr__control[data-plyr="fullscreen"],.mejs-fullscreen-button');
        const topLeft = small && rect.top <= window.innerHeight * 0.42 &&
          rect.left <= window.innerWidth * 0.25;
        const topRight = small && rect.top <= window.innerHeight * 0.42 &&
          rect.right >= window.innerWidth * 0.75;
        const bottomRight = small && rect.bottom >= window.innerHeight * 0.66 &&
          rect.right >= window.innerWidth * 0.75;
        const isolatedCornerChrome = (topLeft || topRight || bottomRight) &&
          !overlapsPlayerSurface(element);

        if (share || utility || fullscreen || isolatedCornerChrome) {
          hideElement(element);
          const parent = element.parentElement;
          if (parent && parent !== document.body && parent !== document.documentElement &&
              !isPlayerContainer(parent) && !overlapsPlayerSurface(parent) &&
              !isPlaybackStartControl(parent)) {
            const parentRect = parent.getBoundingClientRect();
            const parentText = cleanText(parent.innerText || parent.textContent);
            const parentHasServer = /(?:server|سيرفر)\s*[12١٢]/i.test(parentText);
            const actions = parent.querySelectorAll(
              'button,a,[role="button"],[onclick],[tabindex],input[type="button"]'
            ).length;
            const parentMarker = ((parent.id || '') + ' ' + String(parent.className || '')).toLowerCase();
            const knownPlayerToolbar = /jwplayer|video-js|plyr|mejs|flowplayer|player-control|video-control/i.test(parentMarker);
            if (!knownPlayerToolbar && !parentHasServer && parentRect.width > 0 &&
                parentRect.width <= 190 && parentRect.height > 0 &&
                parentRect.height <= 130 && actions > 0 && actions <= 4) {
              hideElement(parent);
            }
          }
        }
      }
    }

    function removeGenericPlayerControlBars() {
      const controlText = /play|pause|quality|resolution|fullscreen|rotate|rotation|\bhd\b|تشغيل|إيقاف|جودة|دقة|ملء\s*الشاشة|تدوير/i;
      for (const element of document.querySelectorAll('div,nav,ul,section,aside')) {
        const rect = element.getBoundingClientRect();
        if (rect.width < window.innerWidth * 0.45 ||
            rect.width > window.innerWidth * 1.02 ||
            rect.height < 24 || rect.height > 150 ||
            isPlayerContainer(element)) continue;
        const marker = ((element.id || '') + ' ' + String(element.className || '')).toLowerCase();
        const label = labelOf(element) + ' ' + marker;
        const clickables = element.querySelectorAll('button,a,[role="button"],[onclick],[tabindex]');
        if (clickables.length >= 3 &&
            (controlText.test(label) || /player.?controls|control.?bar|toolbar/i.test(marker))) {
          hideElement(element);
        }
      }
    }
    function removeProviderControlsAfterPlay() {
      // Do not hide a provider's start/play button before autoplay has had a
      // chance to activate it. Cleanup is intentionally gated by real playback.
      if (!playerIsPlaying()) return;

      hideNativeProviderServerRows(collectServerButtons());
      const selectors = [
        '.vjs-control-bar','.vjs-big-play-button',
        '.plyr__controls','.plyr__control--overlaid',
        '.jw-controlbar','.jw-display','.jw-icon-display',
        '.mejs-controls','.fp-controls',
        '[class*="control-bar" i]','[class*="controlbar" i]',
        '[class*="player-controls" i]','.play-button','.play-btn',
        '.video-play','.btn-play',
        '[aria-label*="play" i]','[title*="play" i]',
        '[aria-label*="تشغيل"]','[title*="تشغيل"]'
      ].join(',');
      for (const element of document.querySelectorAll(selectors)) {
        if (!element.matches('video,iframe,canvas')) hideElement(element);
      }
      for (const video of document.querySelectorAll('video[controls]')) {
        try { video.controls = false; } catch (_) {}
      }

      // The provider's compact icon toolbar (switch/source/refresh/share) is
      // outside the media surface. Remove only small edge-anchored actions;
      // the Flutter-owned controls remain available below the WebView.
      const clickables = 'button,a,[role="button"],[onclick],[tabindex],input[type="button"]';
      for (const element of document.querySelectorAll(clickables)) {
        if (!isVisible(element) || isPlayerContainer(element)) continue;
        const rect = element.getBoundingClientRect();
        const rawLabel = cleanText([
          element.innerText, element.textContent,
          element.getAttribute('aria-label'), element.getAttribute('title'),
          element.getAttribute('alt')
        ].filter(Boolean).join(' '));
        const marker = ((element.id || '') + ' ' + String(element.className || '')).toLowerCase();
        const compact = rect.width > 0 && rect.width <= 115 && rect.height <= 90;
        const iconOnly = !/[a-z0-9\u0600-\u06ff]/i.test(rawLabel);
        const topEdgeAction = compact && rect.top >= 0 &&
          rect.top <= window.innerHeight * 0.38 &&
          (rect.left <= window.innerWidth * 0.25 || rect.right >= window.innerWidth * 0.75);
        const lowerLeftAction = compact && rect.top >= window.innerHeight * 0.64 &&
          rect.left <= window.innerWidth * 0.23;
        const labeledUtility = /share|social|embed|source|refresh|reload|switch/i.test(
          rawLabel + ' ' + marker
        ) || /مشاركة|مشاركه|تحديث|المصدر|تبديل/i.test(rawLabel);
        if (serverNumber(element) > 0 || labeledUtility ||
            (iconOnly && (topEdgeAction || lowerLeftAction))) {
          hideElement(element);
        }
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
      const now = Date.now();
      const progressByVideo = window.__aramMediaProgress ||
        (window.__aramMediaProgress = new WeakMap());

      for (const video of document.querySelectorAll('video')) {
        // "paused === false" only means play was requested. It does not prove
        // that the stream delivered decoded frames or that playback advanced.
        if (video.paused || video.ended || video.readyState < 2 ||
            video.videoWidth <= 0 || video.videoHeight <= 0) continue;

        const currentTime = Number(video.currentTime) || 0;
        let progress = progressByVideo.get(video);
        if (!progress || currentTime < progress.lastTime - 0.25) {
          progress = {
            anchorTime: currentTime,
            startedAt: now,
            lastTime: currentTime,
            lastAdvanceAt: 0,
            confirmed: false
          };
          progressByVideo.set(video, progress);
          continue;
        }

        if (currentTime > progress.lastTime + 0.05) {
          progress.lastTime = currentTime;
          progress.lastAdvanceAt = now;
          if (now - progress.startedAt >= 900 &&
              currentTime - progress.anchorTime >= 0.35) {
            progress.confirmed = true;
          }
        }

        if (!progress.lastAdvanceAt && now - progress.startedAt > 1800) {
          progress.anchorTime = currentTime;
          progress.startedAt = now;
          progress.lastTime = currentTime;
        } else if (progress.lastAdvanceAt &&
                   now - progress.lastAdvanceAt > 1800 &&
                   !progress.confirmed) {
          progress.anchorTime = currentTime;
          progress.startedAt = now;
          progress.lastTime = currentTime;
          progress.lastAdvanceAt = 0;
        }

        if (progress.confirmed && progress.lastAdvanceAt &&
            now - progress.lastAdvanceAt <= 1800) {
          return true;
        }
      }

      // JWPlayer can expose position even when its underlying video element is
      // not directly accessible. Require position movement, not just "playing".
      try {
        if (typeof window.jwplayer === 'function') {
          const player = window.jwplayer();
          if (player && player.getState && player.getState() === 'playing' &&
              typeof player.getPosition === 'function') {
            const position = Number(player.getPosition()) || 0;
            let progress = window.__aramJwProgress;
            if (!progress || position < progress.lastPosition - 0.25) {
              progress = {
                anchorPosition: position,
                startedAt: now,
                lastPosition: position,
                lastAdvanceAt: 0,
                confirmed: false
              };
            } else if (position > progress.lastPosition + 0.05) {
              progress.lastPosition = position;
              progress.lastAdvanceAt = now;
              if (now - progress.startedAt >= 900 &&
                  position - progress.anchorPosition >= 0.35) {
                progress.confirmed = true;
              }
            }
            if (progress.lastAdvanceAt && now - progress.lastAdvanceAt > 1800 &&
                !progress.confirmed) {
              progress.anchorPosition = position;
              progress.startedAt = now;
              progress.lastPosition = position;
              progress.lastAdvanceAt = 0;
            }
            window.__aramJwProgress = progress;
            if (progress.confirmed && progress.lastAdvanceAt &&
                now - progress.lastAdvanceAt <= 1800) {
              return true;
            }
          }
        }
      } catch (_) {}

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

    // A stable fingerprint of the active page and player-bearing frames/media.
    // It intentionally excludes obvious promotional frames so ad rotations
    // do not continually restart playback.
    function sourceSignature() {
      const values = ['page:' + String(location.href || '').split('#')[0]];
      const promo = /telegram|casino|betting|advert|popunder|popup|sponsor|promo|doubleclick|googlesyndication|popads|popcash|مراهنات|توقعات/i;
      function add(kind, raw) {
        if (!raw) return;
        try {
          const url = new URL(raw, document.baseURI);
          if (url.protocol !== 'https:' && url.protocol !== 'http:') return;
          values.push(kind + ':' + url.href);
        } catch (_) {}
      }
      for (const frame of document.querySelectorAll('iframe[src],iframe[data-src]')) {
        const raw = frame.getAttribute('src') || frame.getAttribute('data-src') || '';
        const rect = frame.getBoundingClientRect();
        const marker = [raw, frame.id, String(frame.className || ''),
          frame.getAttribute('title'), frame.getAttribute('name')].filter(Boolean).join(' ');
        const playerLike = /player|video|stream|live|match|embed|broadcast|yallashot|jwplayer|hls|m3u8|mpd|dash/i.test(marker) ||
          (rect.width >= Math.max(140, window.innerWidth * 0.40) &&
           rect.height >= Math.max(90, window.innerHeight * 0.18));
        if (!raw || raw === 'about:blank' || !playerLike || promo.test(marker)) continue;
        add('frame', raw);
      }
      for (const media of document.querySelectorAll('video,audio')) {
        add('media', media.currentSrc || media.src || '');
      }
      for (const source of document.querySelectorAll('video source[src],audio source[src]')) {
        add('source', source.getAttribute('src') || '');
      }
      return Array.from(new Set(values)).sort().join('||').slice(0, 7000);
    }

    function clickServer(number) {
      const buttons=collectServerButtons()[Number(number)] || [];
      if(!buttons.length)return false;
      try{buttons[0].click();return true;}catch(_){return false;}
    }
    function localState() {
      const buttons=collectServerButtons();
      const playing=playerIsPlaying();
      return {frameId:frameId,playing:playing,playerDetected:hasRecognizablePlayer(),sourceSignature:sourceSignature(),servers:[1,2].filter(n=>buttons[n].length>0),qualities:collectQualityOptions()};
    }
    function sendState() {
      const state=localState();
      state.sentAt=Date.now();
      if(window.top===window){window.__aramFrameStates=window.__aramFrameStates||{};window.__aramFrameStates[frameId]=state;}
      else{try{window.top.postMessage({channel:CHANNEL,type:'state',state:state},'*');}catch(_){} }
    }
    const __aramLandscapeServerOriginalStyles = new WeakMap();
    const __aramLandscapeHiddenServers = new Set();
    const __aramLandscapeMediaElements = new Set();
    const __aramLandscapeHostElements = new Set();

    function restoreInlineProperty(element, property, saved) {
      if (saved.value) element.style.setProperty(property, saved.value, saved.priority);
      else element.style.removeProperty(property);
    }

    function setLandscapeServerVisibility(element, shouldHide) {
      if (!element || element === document.body || element === document.documentElement || isPlayerContainer(element)) return;
      let saved = __aramLandscapeServerOriginalStyles.get(element);
      if (shouldHide) {
        if (!saved) {
          saved = {
            display: {value: element.style.getPropertyValue('display'), priority: element.style.getPropertyPriority('display')},
            visibility: {value: element.style.getPropertyValue('visibility'), priority: element.style.getPropertyPriority('visibility')},
            pointerEvents: {value: element.style.getPropertyValue('pointer-events'), priority: element.style.getPropertyPriority('pointer-events')}
          };
          __aramLandscapeServerOriginalStyles.set(element, saved);
        }
        element.style.setProperty('display', 'none', 'important');
        element.style.setProperty('visibility', 'hidden', 'important');
        element.style.setProperty('pointer-events', 'none', 'important');
        __aramLandscapeHiddenServers.add(element);
      } else if (saved) {
        restoreInlineProperty(element, 'display', saved.display);
        restoreInlineProperty(element, 'visibility', saved.visibility);
        restoreInlineProperty(element, 'pointer-events', saved.pointerEvents);
        __aramLandscapeServerOriginalStyles.delete(element);
        __aramLandscapeHiddenServers.delete(element);
      }
    }

    function isLandscapePlayerSurface(element) {
      const tag = String(element.tagName || '').toUpperCase();
      const rect = element.getBoundingClientRect ? element.getBoundingClientRect() : {width:0,height:0};
      const descriptor = [
        element.id, String(element.className || ''),
        element.getAttribute && element.getAttribute('title'),
        element.getAttribute && element.getAttribute('name'),
        element.getAttribute && element.getAttribute('src'),
        element.getAttribute && element.getAttribute('data-src'),
        element.getAttribute && element.getAttribute('aria-label')
      ].filter(Boolean).join(' ').toLowerCase();
      const recognizablePlayer = /player|video|stream|broadcast|yallashot|jwplayer|hls|m3u8|mpd|dash|flowplayer|video-js|plyr/i.test(descriptor);
      const promotional = /telegram|casino|betting|advert|popunder|popup|sponsor|promo|doubleclick|googlesyndication|popads|popcash|مراهنات|توقعات/i.test(descriptor);
      if (tag === 'VIDEO' || tag === 'CANVAS') return !promotional || recognizablePlayer;
      if (promotional && !recognizablePlayer) return false;
      if (tag === 'IFRAME') {
        return recognizablePlayer || (
          rect.width >= Math.max(280, window.innerWidth * 0.42) &&
          rect.height >= Math.max(150, window.innerHeight * 0.22)
        );
      }
      return recognizablePlayer && !!element.querySelector('video,iframe,canvas');
    }

    // Aram broadcast identity is a non-interactive layer in the top-level
    // match WebView, aligned to the actual player rectangle. It does not alter
    // the media element, source, audio, playback gestures or provider controls.
    const __aramBroadcastLayerId = '__aramBroadcastIdentityLayer';
    let __aramBroadcastLayer = null;
    let __aramObservedSurface = null;
    let __aramSurfaceResizeObserver = null;
    let __aramBrandRefreshPending = false;

    function findAramBroadcastSurface() {
      if (window.top !== window) return null;
      const candidates = Array.from(
        document.querySelectorAll('video,iframe,canvas')
      ).filter(element => {
        if (!isVisible(element) || !isLandscapePlayerSurface(element)) return false;
        const rect = element.getBoundingClientRect();
        return rect.width >= 150 && rect.height >= 84;
      });
      // Prefer a directly measurable media surface over its larger iframe host.
      // Cross-origin players fall back to the iframe rectangle in the parent page.
      const directMedia = candidates.filter(element =>
        element.matches('video,canvas')
      );
      const surfaces = directMedia.length
        ? directMedia
        : candidates.filter(element => element.matches('iframe'));
      surfaces.sort((a, b) => {
        const ra = a.getBoundingClientRect();
        const rb = b.getBoundingClientRect();
        return (rb.width * rb.height) - (ra.width * ra.height);
      });
      return surfaces[0] || null;
    }

    function ensureAramBroadcastLayer() {
      if (window.top !== window || !ARAM_BROADCAST_LOGO_SRC ||
          !ARAM_BROADCAST_BANNER_SRC || !document.body) return null;
      if (__aramBroadcastLayer && __aramBroadcastLayer.isConnected) {
        return __aramBroadcastLayer;
      }
      const existing = document.getElementById(__aramBroadcastLayerId);
      if (existing) {
        __aramBroadcastLayer = existing;
        return existing;
      }

      const layer = document.createElement('div');
      layer.id = __aramBroadcastLayerId;
      layer.setAttribute('aria-hidden', 'true');
      layer.setAttribute('data-aram-owned-overlay', 'broadcast-identity');
      layer.style.cssText =
        'position:fixed!important;left:0;top:0;width:0;height:0;' +
        'display:none;overflow:hidden;pointer-events:none!important;' +
        'z-index:2147483647!important;margin:0!important;padding:0!important;' +
        'border:0!important;background:transparent!important;' +
        'box-sizing:border-box!important;isolation:isolate!important;';

      const logo = document.createElement('img');
      logo.alt = '';
      logo.draggable = false;
      logo.decoding = 'async';
      logo.src = ARAM_BROADCAST_LOGO_SRC;
      logo.setAttribute('data-aram-brand', 'logo');
      logo.style.cssText =
        'position:absolute!important;top:2.2%!important;right:2.2%!important;' +
        'width:16%!important;max-width:190px!important;min-width:56px!important;' +
        'height:auto!important;max-height:15%!important;object-fit:contain!important;' +
        'object-position:right top!important;background:transparent!important;' +
        'border:0!important;margin:0!important;padding:0!important;' +
        'pointer-events:none!important;filter:drop-shadow(0 2px 5px rgba(0,0,0,.48))!important;';

      const banner = document.createElement('img');
      banner.alt = '';
      banner.draggable = false;
      banner.decoding = 'async';
      banner.src = ARAM_BROADCAST_BANNER_SRC;
      banner.setAttribute('data-aram-brand', 'banner');
      banner.style.cssText =
        'position:absolute!important;left:3%!important;bottom:1.1%!important;' +
        'width:94%!important;height:auto!important;max-height:16%!important;' +
        'object-fit:contain!important;object-position:center bottom!important;' +
        'background:transparent!important;border:0!important;margin:0!important;' +
        'padding:0!important;pointer-events:none!important;' +
        'filter:drop-shadow(0 2px 4px rgba(0,0,0,.42))!important;';

      layer.appendChild(logo);
      layer.appendChild(banner);
      document.body.appendChild(layer);
      __aramBroadcastLayer = layer;
      return layer;
    }

    function observeAramBroadcastSurface(surface) {
      if (__aramObservedSurface === surface) return;
      if (__aramSurfaceResizeObserver) {
        try { __aramSurfaceResizeObserver.disconnect(); } catch (_) {}
        __aramSurfaceResizeObserver = null;
      }
      __aramObservedSurface = surface;
      if (!surface || typeof ResizeObserver !== 'function') return;
      __aramSurfaceResizeObserver = new ResizeObserver(() => {
        scheduleAramBroadcastUpdate();
      });
      try { __aramSurfaceResizeObserver.observe(surface); } catch (_) {}
    }

    function updateAramBroadcastIdentity() {
      if (window.top !== window) return;
      const layer = ensureAramBroadcastLayer();
      if (!layer) return;
      const surface = findAramBroadcastSurface();
      observeAramBroadcastSurface(surface);
      if (!surface) {
        layer.style.display = 'none';
        return;
      }

      const rect = surface.getBoundingClientRect();
      let left = rect.left;
      let top = rect.top;
      let right = rect.right;
      let bottom = rect.bottom;

      // Intersect clipping ancestors so branding cannot spill outside the video.
      for (let node = surface.parentElement;
           node && node !== document.body && node !== document.documentElement;
           node = node.parentElement) {
        const style = getComputedStyle(node);
        if (!/(hidden|clip|auto|scroll)/.test(
          style.overflowX + ' ' + style.overflowY
        )) continue;
        const clip = node.getBoundingClientRect();
        left = Math.max(left, clip.left);
        top = Math.max(top, clip.top);
        right = Math.min(right, clip.right);
        bottom = Math.min(bottom, clip.bottom);
      }

      left = Math.max(0, left);
      top = Math.max(0, top);
      right = Math.min(window.innerWidth, right);
      bottom = Math.min(window.innerHeight, bottom);
      const width = right - left;
      const height = bottom - top;
      if (width < 140 || height < 80) {
        layer.style.display = 'none';
        return;
      }
      layer.style.left = left + 'px';
      layer.style.top = top + 'px';
      layer.style.width = width + 'px';
      layer.style.height = height + 'px';
      layer.style.display = 'block';
    }

    function scheduleAramBroadcastUpdate() {
      if (window.top !== window || __aramBrandRefreshPending) return;
      __aramBrandRefreshPending = true;
      window.requestAnimationFrame(() => {
        __aramBrandRefreshPending = false;
        updateAramBroadcastIdentity();
      });
    }

    function ensureLandscapePlayerStyles() {
      if (document.getElementById('__aramLandscapePlayerStyles')) return;
      const style = document.createElement('style');
      style.id = '__aramLandscapePlayerStyles';
      style.textContent = `
        html.aram-landscape-player-page, html.aram-landscape-player-page body {
          width:100vw!important;height:100vh!important;min-height:100vh!important;
          margin:0!important;padding:0!important;overflow:hidden!important;
        }
        .aram-landscape-player-host {
          width:100vw!important;min-width:100vw!important;max-width:none!important;
          height:100vh!important;min-height:100vh!important;max-height:100vh!important;
          margin:0!important;padding:0!important;display:flex!important;
          align-items:center!important;justify-content:center!important;
          overflow:hidden!important;box-sizing:border-box!important;
        }
        .aram-landscape-player-media {
          width:min(100vw,177.7778vh)!important;
          height:min(100vh,56.25vw)!important;
          max-width:100vw!important;max-height:100vh!important;min-width:0!important;
          margin:0 auto!important;object-fit:contain!important;aspect-ratio:16/9!important;
          box-sizing:border-box!important;flex:0 0 auto!important;
        }
        iframe.aram-landscape-player-media {display:block!important;border:0!important;}
        video.aram-landscape-player-media,canvas.aram-landscape-player-media {object-fit:contain!important;}
      `;
      (document.head || document.documentElement).appendChild(style);
    }

    function resetLandscapePlayerLayout() {
      document.documentElement.classList.remove('aram-landscape-player-page');
      if (document.body) document.body.classList.remove('aram-landscape-player-page');
      for (const element of __aramLandscapeMediaElements) element.classList.remove('aram-landscape-player-media');
      for (const element of __aramLandscapeHostElements) element.classList.remove('aram-landscape-player-host');
      __aramLandscapeMediaElements.clear();
      __aramLandscapeHostElements.clear();
      for (const element of Array.from(__aramLandscapeHiddenServers)) setLandscapeServerVisibility(element, false);
    }

    function updateLandscapePresentation() {
      const landscape = window.innerWidth > window.innerHeight;
      if (!landscape) {
        resetLandscapePlayerLayout();
        return;
      }
      ensureLandscapePlayerStyles();
      document.documentElement.classList.add('aram-landscape-player-page');
      if (document.body) document.body.classList.add('aram-landscape-player-page');

      // Hide just the main source button; never hide its parent or player iframe.
      const serverButtons = collectServerButtons();
      for (const button of serverButtons[1] || []) {
        if (serverNumber(button) === 1 && !isPlayerContainer(button)) {
          setLandscapeServerVisibility(button, true);
        }
      }

      const selector = 'video,iframe,canvas,.jwplayer,.video-js,.plyr,.mejs-container,.flowplayer';
      for (const element of document.querySelectorAll(selector)) {
        if (!isLandscapePlayerSurface(element)) continue;
        if (!element.classList.contains('aram-landscape-player-media')) {
          element.classList.add('aram-landscape-player-media');
        }
        __aramLandscapeMediaElements.add(element);

        // Remove max-width constraints from the nearest player-only ancestors,
        // but stop before broad page containers to avoid changing site navigation.
        let host = element.parentElement;
        let bestHost = null;
        for (let depth = 0; host && host !== document.body && host !== document.documentElement && depth < 4; depth++, host = host.parentElement) {
          const mediaCount = Array.from(host.querySelectorAll('video,iframe,canvas')).filter(isLandscapePlayerSurface).length;
          const controlsCount = host.querySelectorAll('button,a,[role="button"]').length;
          if (mediaCount > 1 || controlsCount > 8) break;
          bestHost = host;
          const rect = host.getBoundingClientRect();
          if (rect.width >= window.innerWidth * 0.98 && rect.height >= window.innerHeight * 0.9) break;
        }
        if (bestHost && bestHost !== element) {
          if (!bestHost.classList.contains('aram-landscape-player-host')) bestHost.classList.add('aram-landscape-player-host');
          __aramLandscapeHostElements.add(bestHost);
        }
      }
    }

    function scanAndClean() {
      preserveVideoAspectRatio();
      updateLandscapePresentation();
      // In source two, replace the site's own server tabs with native Aram chips.
      // This removes only the small server buttons; the video/iframe remains intact.
      if (ARAM_NATIVE_PROVIDER_CONTROLS) {
        publishNativeProviderServers(collectServerButtons());
      }
      // Preserve provider server-selection and playback controls at all times.
      removeShareAndUtilityButtons();
      removeKnownAdContainers();
      removeFloatingPromoFrames();
      removePromotionalOverlays();
      removeBettingTelegramOverlays();
      updateAramBroadcastIdentity();
      sendState();
    }
    function dispatch(command,payload) {
      if(command==='server') {
        pauseMediaForServerChange();
        clickServer(payload&&payload.number);
      }
      else if(command==='server-selected') pauseMediaForServerChange();
      else if(command==='source-two-autoplay' && ARAM_NATIVE_PROVIDER_CONTROLS) attemptSourceTwoAutoplay();
      else if(command==='quality')setQuality(payload);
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
      window.__aramGetState=()=>{
        const now=Date.now();
        const states=Object.values(window.__aramFrameStates||{}).filter(s=>s&&Number(s.sentAt||0)>0&&now-Number(s.sentAt)<=10000);
        const qualities=[];const servers=new Set();let playing=false;let playerDetected=false;
        for(const s of states){
          playing=playing||s.playing===true;
          playerDetected=playerDetected||s.playerDetected===true;
          (s.servers||[]).forEach(n=>servers.add(n));
          (s.qualities||[]).forEach(q=>qualities.push(Object.assign({},q,{frameId:s.frameId})));
        }
        const signature=states.map(s=>String(s.frameId||'')+':'+String(s.sourceSignature||'')).sort().join('||').slice(0,12000);
        return {playing:playing,playerDetected:playerDetected,sourceSignature:signature,servers:Array.from(servers),qualities:qualities};
      };
    }
    installManualPlaybackAudioHandler();
    scanAndClean();
    if (!window.__aramLandscapePresentationListenersInstalled) {
      window.__aramLandscapePresentationListenersInstalled = true;
      window.addEventListener('resize', () => {
        if (window.__aramLandscapeResizeTimer) clearTimeout(window.__aramLandscapeResizeTimer);
        window.__aramLandscapeResizeTimer = setTimeout(() => {
          updateLandscapePresentation();
          scheduleAramBroadcastUpdate();
        }, 90);
      });
      window.addEventListener('orientationchange', () => setTimeout(() => {
        updateLandscapePresentation();
        scheduleAramBroadcastUpdate();
      }, 120));
      window.addEventListener('scroll', scheduleAramBroadcastUpdate, true);
      document.addEventListener('fullscreenchange', scheduleAramBroadcastUpdate, true);
    }
    // Only re-run the full DOM cleanup for style/href changes that are plausibly
    // part of the targeted betting/Telegram card. Player-control style updates
    // are common during playback and must not trigger repeated whole-page scans.
    function isBettingTelegramMutationTarget(target) {
      if (!target || target.nodeType !== 1) return false;
      const telegramSelector =
        'a[href*="t.me/" i],a[href*="telegram.me/" i],a[href^="tg:" i]';
      const bettingTerms = /مراهنات|المراهنة|1xbet|melbet|linebet|sports?\s*betting|betting|casino/i;
      const promoSignature = /615\s*ألف|نسبة\s*نجاح\s*95\s*%|قناة\s*المراهنات|انضم.{0,35}(?:مشترك|الآن)/i;
      if (target.matches && target.matches(telegramSelector)) return true;

      for (let node = target, depth = 0;
           node && node !== document.body && node !== document.documentElement && depth < 8;
           node = node.parentElement, depth++) {
        const text = cleanText(node.innerText || node.textContent || '');
        if (text && text.length <= 1600 && bettingTerms.test(text)) {
          const hasTelegramLink = (node.matches && node.matches(telegramSelector)) ||
            !!node.querySelector(telegramSelector);
          if (hasTelegramLink || promoSignature.test(text)) return true;
        }
        // Do not search into or above a video/player container. The overlay card
        // itself is checked before this boundary is applied.
        if (isPlayerContainer(node)) break;
      }
      return false;
    }

    try{
      new MutationObserver((records)=>{
        const shouldRescan = records.some(record => {
          if (record.type !== 'attributes') return true;
          const name = String(record.attributeName || '').toLowerCase();
          if (name !== 'style' && name !== 'href') return true;
          return isBettingTelegramMutationTarget(record.target);
        });
        if (!shouldRescan) return;
        const sourceChanged=records.some(record=>{
          const name=String(record.attributeName||'').toLowerCase();
          return record.type==='attributes' &&
            /^(?:src|data-src|data-url|data-embed|data-player|data-server|data-video)$/.test(name) &&
            record.target && record.target.matches &&
            record.target.matches('iframe,video,audio,source');
        });
        if(sourceChanged){
          if(window.__aramSourceChangeTimer)clearTimeout(window.__aramSourceChangeTimer);
          window.__aramSourceChangeTimer=setTimeout(()=>{sendState();},500);
        }
        if(window.__aramScanPending)return;
        window.__aramScanPending=true;
        setTimeout(()=>{window.__aramScanPending=false;scanAndClean();},260);
      }).observe(document.documentElement,{childList:true,subtree:true,characterData:true,attributes:true,attributeFilter:['class','aria-hidden','src','data-src','data-url','data-embed','data-player','data-server','data-video','autoplay','muted','style','href']});
    }catch(_){}
    // One delayed DOM cleanup after initial render; never auto-start the stream.
    setTimeout(()=>{scanAndClean();sendState();},800);
  })();''';
}
