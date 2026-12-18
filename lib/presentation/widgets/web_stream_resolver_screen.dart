import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../core/theme/app_theme.dart';

/// A media URL intercepted from a real, user-visible source page.
/// Cookies and the browser User-Agent are attached when the user selects it.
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

/// Browser fallback for providers whose player is rendered with JavaScript,
/// POST requests, session cookies, nested iframes, or external host players.
/// It does not automate or bypass anti-bot challenges; the page stays visible
/// and the user can interact with it normally.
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
  int _progress = 0;

  @override
  void initState() {
    super.initState();
    _currentUrl = widget.initialUrl;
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
              'استخراج رابط التشغيل من صفحة المصدر',
              style: TextStyle(fontSize: 10, color: AppColors.textMuted),
            ),
          ],
        ),
        actions: <Widget>[
          IconButton(
            tooltip: 'إعادة تحميل الصفحة',
            onPressed: () => _controller?.reload(),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          if (_loading || (_progress > 0 && _progress < 100))
            LinearProgressIndicator(
              value: _progress == 0 ? null : _progress / 100,
              minHeight: 2,
              color: AppColors.accentGold,
              backgroundColor: Colors.white10,
            ),
          if (_pageError != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(9),
              color: AppColors.warning.withOpacity(0.10),
              child: Text(
                _pageError!,
                style: const TextStyle(color: AppColors.warning, fontSize: 11),
              ),
            ),
          Expanded(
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
              onWebViewCreated: (controller) {
                _controller = controller;
              },
              onLoadStart: (controller, url) {
                if (!mounted) return;
                setState(() {
                  _loading = true;
                  _progress = 0;
                  _pageError = null;
                  if (url != null) _currentUrl = url.toString();
                });
              },
              onProgressChanged: (controller, progress) {
                if (!mounted) return;
                setState(() => _progress = progress.clamp(0, 100).toInt());
              },
              onLoadStop: (controller, url) async {
                if (!mounted) return;
                setState(() {
                  _loading = false;
                  _progress = 100;
                  if (url != null) _currentUrl = url.toString();
                });
                await _inspectPage(controller);
              },
              onUpdateVisitedHistory: (controller, url, isReload) async {
                if (url != null) _currentUrl = url.toString();
                await _inspectPage(controller);
              },
              onLoadResource: (controller, resource) {
                _captureMedia(resource.url?.toString());
              },
              onReceivedError: (controller, request, error) {
                if (!mounted || request.isForMainFrame != true) return;
                setState(() {
                  _loading = false;
                  _pageError = 'تعذر تحميل الصفحة: ${error.description}';
                });
              },
            ),
          ),
          if (_media.isEmpty)
            SafeArea(
              top: false,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                color: AppColors.backgroundPanel,
                child: const Text(
                  'استخدم الصفحة بصورة طبيعية، واختر الحلقة أو سيرفر المشاهدة. '
                  'ستظهر روابط الفيديو التي يطلبها المشغّل هنا تلقائيًا.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textMuted, fontSize: 11),
                ),
              ),
            )
          else
            SafeArea(
              top: false,
              child: Container(
                constraints: const BoxConstraints(maxHeight: 230),
                padding: const EdgeInsets.fromLTRB(10, 7, 10, 8),
                decoration: BoxDecoration(
                  color: AppColors.backgroundPanel,
                  border: Border(
                    top: BorderSide(
                      color: AppColors.goldHairline.withOpacity(0.3),
                    ),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        const Icon(
                          Icons.play_circle_outline_rounded,
                          color: AppColors.accentGold,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            'تم التقاط ${_media.length} رابط وسائط',
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: _media.length,
                        separatorBuilder: (_, __) =>
                            const Divider(height: 1, color: Colors.white10),
                        itemBuilder: (context, index) {
                          final item = _media[index];
                          return ListTile(
                            dense: true,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                            leading: const Icon(
                              Icons.video_library_rounded,
                              color: AppColors.accentGold,
                            ),
                            title: Text(
                              item.kind,
                              style: const TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            subtitle: Text(
                              Uri.tryParse(item.url)?.host ?? item.url,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: AppColors.textMuted,
                                fontSize: 10,
                              ),
                            ),
                            trailing: FilledButton.icon(
                              onPressed: () => _selectMedia(item),
                              icon: const Icon(Icons.play_arrow_rounded, size: 16),
                              label: const Text('تشغيل'),
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(0, 34),
                                padding: const EdgeInsets.symmetric(horizontal: 10),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _inspectPage(InAppWebViewController controller) async {
    try {
      final raw = await controller.evaluateJavascript(
        source: r'''(() => {
          const found = [];
          document.querySelectorAll('video, video source, source').forEach((e) => {
            const value = e.currentSrc || e.src || e.getAttribute('data-src') ||
              e.getAttribute('data-file') || e.getAttribute('data-hls') || '';
            if (value) found.push(value);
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
          _captureMedia(item?.toString());
        }
      }
    } catch (_) {
      // Some providers block script inspection; request interception remains active.
    }
  }

  void _captureMedia(String? rawUrl) {
    final value = (rawUrl ?? '').trim();
    if (value.isEmpty) return;
    final uri = Uri.tryParse(value);
    if (uri == null ||
        !uri.hasAuthority ||
        !(uri.isScheme('http') || uri.isScheme('https'))) {
      return;
    }
    final path = uri.path.toLowerCase();
    const extensions = <String>[
      '.m3u8', '.m3u', '.mpd', '.mp4', '.m4v', '.webm', '.mov', '.mkv',
    ];
    if (!extensions.any(path.endsWith)) return;
    final key = '${uri.toString()}\n$_currentUrl';
    if (!_seen.add(key) || _media.length >= 20 || !mounted) return;
    setState(() {
      _media.add(
        _WebMediaCandidate(
          url: uri.toString(),
          pageUrl: _currentUrl.isEmpty ? widget.initialUrl : _currentUrl,
          kind: _kindFor(path),
        ),
      );
    });
  }

  String _kindFor(String path) {
    if (path.endsWith('.m3u8') || path.endsWith('.m3u')) return 'قائمة بث HLS';
    if (path.endsWith('.mpd')) return 'بث MPEG-DASH';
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
    } catch (_) {
      // A public media URL may not require cookies.
    }
    if (!mounted) return;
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
