import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../core/theme/app_theme.dart';
import '../../services/sports/majed_sport_ad_filter.dart';

class MajedSportPlayerScreen extends StatefulWidget {
  const MajedSportPlayerScreen({
    super.key,
    required this.playerUri,
    required this.matchTitle,
  });

  final Uri playerUri;
  final String matchTitle;

  @override
  State<MajedSportPlayerScreen> createState() =>
      _MajedSportPlayerScreenState();
}

class _MajedSportPlayerScreenState extends State<MajedSportPlayerScreen> {
  final MajedSportAdFilter _adFilter = MajedSportAdFilter.instance;
  InAppWebViewController? _controller;
  bool _filterReady = false;
  bool _loading = true;
  bool _failed = false;
  int _blockedRequests = 0;
  int _blockedPopups = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_prepareAdFilter());
  }

  Future<void> _prepareAdFilter() async {
    try {
      // Do not hold the user on a loading screen if filter-list hosts are
      // unreachable. Built-in rules remain available as a fallback.
      await _adFilter.initialize().timeout(const Duration(seconds: 4));
    } catch (_) {
      // Fail open: playback must remain available when filters cannot update.
    }
    if (mounted) setState(() => _filterReady = true);
  }

  void _recordBlockedRequest() {
    _blockedRequests++;
    if (_blockedRequests == 1 || _blockedRequests % 8 == 0) {
      if (mounted) setState(() {});
    }
  }

  void _recordBlockedPopup() {
    _blockedPopups++;
    if (mounted) setState(() {});
  }

  WebResourceResponse _emptyBlockedResponse() => WebResourceResponse(
        contentType: 'text/plain',
        contentEncoding: 'utf-8',
        data: Uint8List(0),
        statusCode: 204,
        reasonPhrase: 'No Content',
        headers: const {'Cache-Control': 'no-store'},
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundDeep,
      appBar: AppBar(
        title: Text(
          widget.matchTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: 'إعادة تحميل المشغّل',
            onPressed: _controller == null
                ? null
                : () => _controller!.reload(),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_loading) const LinearProgressIndicator(minHeight: 2),
          if (_blockedRequests > 0 || _blockedPopups > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 7, 12, 7),
              child: Row(
                children: [
                  const Icon(
                    Icons.shield_rounded,
                    color: AppColors.accentGold,
                    size: 16,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      'حماية الإعلانات: تم منع ${_blockedRequests + _blockedPopups} طلب/نافذة مزعجة',
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (_failed)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'تعذّر تحميل المشغّل. تحقق من الاتصال ثم أعد المحاولة.',
                      style: TextStyle(color: AppColors.textSecondary),
                    ),
                  ),
                  IconButton(
                    tooltip: 'إعادة المحاولة',
                    onPressed: () => _controller?.reload(),
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
            ),
          Expanded(
            child: !_filterReady
                ? const Center(child: CircularProgressIndicator())
                : InAppWebView(
                    initialUrlRequest: URLRequest(
                      url: WebUri(widget.playerUri.toString()),
                    ),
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
                      if (mounted) setState(() => _loading = false);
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
                      // Pop-under and new-tab ad windows are never opened.
                      _recordBlockedPopup();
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
                        _recordBlockedRequest();
                        return NavigationActionPolicy.CANCEL;
                      }
                      return NavigationActionPolicy.ALLOW;
                    },
                    shouldInterceptRequest: (controller, request) async {
                      // Never replace the main document with an empty response.
                      // Main-frame ad redirects are handled by the navigation
                      // callback; this hook is for subresources only.
                      if (request.isForMainFrame == true) return null;
                      final uri = Uri.tryParse(request.url.toString());
                      if (uri == null || !_adFilter.shouldBlock(uri)) {
                        return null;
                      }
                      _recordBlockedRequest();
                      return _emptyBlockedResponse();
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
