import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../core/theme/app_theme.dart';
import '../../services/cinema/cinema_library_service.dart';
import '../../services/cinema/cinema_models.dart';
import 'cinema_player_screen.dart';

class CinemaSourceBrowserScreen extends StatefulWidget {
  const CinemaSourceBrowserScreen({
    super.key,
    required this.provider,
    required this.category,
    required this.initialUrl,
  });

  final CinemaProvider provider;
  final CinemaCategory category;
  final String initialUrl;

  @override
  State<CinemaSourceBrowserScreen> createState() =>
      _CinemaSourceBrowserScreenState();
}

class _CinemaSourceBrowserScreenState extends State<CinemaSourceBrowserScreen> {
  InAppWebViewController? _controller;
  final List<_MediaCandidate> _media = <_MediaCandidate>[];
  final Set<String> _seenMedia = <String>{};
  Map<String, dynamic> _page = <String, dynamic>{};
  bool _loading = true;
  bool _bookmarked = false;
  bool _downloadBusy = false;
  int _downloadReceived = 0;
  int? _downloadTotal;
  double _progress = 0;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    await CinemaLibraryService.initialize();
    if (!mounted) return;
    setState(() {
      _page = <String, dynamic>{
        'title': widget.provider.name,
        'url': widget.initialUrl,
        'providerId': widget.provider.id,
        'sourceName': widget.provider.name,
        'category': 'unknown',
        'description': widget.provider.notice,
        'posterUrl': '',
      };
      _bookmarked = CinemaLibraryService.isBookmarked(widget.initialUrl);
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
          children: [
            Text(
              widget.provider.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
            ),
            Text(
              widget.category.labelAr,
              style: const TextStyle(fontSize: 10, color: AppColors.textMuted),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'رجوع داخل المصدر',
            onPressed: () async {
              final controller = _controller;
              if (controller != null && await controller.canGoBack()) {
                await controller.goBack();
              } else if (mounted) {
                Navigator.of(context).pop();
              }
            },
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          IconButton(
            tooltip: 'إعادة تحميل',
            onPressed: () => _controller?.reload(),
            icon: const Icon(Icons.refresh_rounded),
          ),
          IconButton(
            tooltip: 'البحث داخل المصدر',
            onPressed: _showSearch,
            icon: const Icon(Icons.search_rounded),
          ),
          IconButton(
            tooltip: _bookmarked ? 'إزالة من المفضلة' : 'حفظ في المفضلة',
            onPressed: _toggleBookmark,
            icon: Icon(
              _bookmarked
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              color: _bookmarked ? AppColors.accentGold : null,
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_loading || _progress > 0 && _progress < 1)
            LinearProgressIndicator(
              value: _loading ? (_progress > 0 ? _progress : null) : _progress,
              minHeight: 2,
              color: AppColors.accentPrimary,
              backgroundColor: Colors.white10,
            ),
          if (widget.provider.notice.isNotEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              color: AppColors.warning.withOpacity(0.09),
              child: Text(
                widget.provider.notice,
                style: const TextStyle(color: AppColors.warning, fontSize: 11),
              ),
            ),
          if (_loadError != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              color: AppColors.danger.withOpacity(0.12),
              child: Text(
                _loadError!,
                style: const TextStyle(color: AppColors.danger, fontSize: 12),
              ),
            ),
          Expanded(
            child: InAppWebView(
              initialUrlRequest: URLRequest(url: WebUri(widget.initialUrl)),
              initialSettings: InAppWebViewSettings(
                javaScriptEnabled: true,
                mediaPlaybackRequiresUserGesture: true,
                allowsInlineMediaPlayback: true,
                useOnDownloadStart: true,
                supportMultipleWindows: false,
                javaScriptCanOpenWindowsAutomatically: false,
                useShouldOverrideUrlLoading: true,
                cacheEnabled: true,
                transparentBackground: false,
              ),
              onWebViewCreated: (controller) {
                _controller = controller;
                controller.addJavaScriptHandler(
                  handlerName: 'aramCinemaPageMetadata',
                  callback: (args) {
                    if (args.isNotEmpty)
                      unawaited(_consumeMetadata(args.first));
                    return true;
                  },
                );
                controller.addJavaScriptHandler(
                  handlerName: 'aramCinemaMediaCandidate',
                  callback: (args) {
                    if (args.isNotEmpty) _captureMedia(args.first?.toString());
                    return true;
                  },
                );
              },
              onLoadStart: (controller, url) async {
                if (!mounted) return;
                setState(() {
                  _loading = true;
                  _progress = 0;
                  _loadError = null;
                });
              },
              onProgressChanged: (controller, progress) {
                if (!mounted) return;
                setState(() => _progress = (progress.clamp(0, 100)) / 100.0);
              },
              onLoadStop: (controller, url) async {
                if (!mounted) return;
                setState(() {
                  _loading = false;
                  _progress = 1;
                });
                await _inspectPage(controller);
              },
              onUpdateVisitedHistory: (controller, url, isReload) async {
                if (!mounted) return;
                await _inspectPage(controller);
              },
              onLoadResource: (controller, resource) {
                _captureMedia(resource.url?.toString());
              },
              onReceivedError: (controller, request, error) {
                if (!mounted || request.isForMainFrame != true) return;
                setState(() {
                  _loading = false;
                  _loadError = 'تعذر تحميل المصدر: ${error.description}';
                });
              },
              onDownloadStartRequest: (controller, request) async {
                await _downloadMedia(
                  request.url.toString(),
                  filenameHint: request.suggestedFilename,
                  title: _pageTitle,
                );
              },
            ),
          ),
          if (_media.isNotEmpty)
            SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                decoration: BoxDecoration(
                  color: AppColors.backgroundPanel,
                  border: Border(
                    top: BorderSide(
                      color: AppColors.goldHairline.withOpacity(0.25),
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.play_circle_outline_rounded,
                      color: AppColors.accentGold,
                      size: 22,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'تم اكتشاف ${_media.length} رابط وسائط',
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    if (_downloadBusy)
                      SizedBox(
                        width: 78,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            const Text(
                              'جاري الحفظ',
                              style: TextStyle(
                                fontSize: 10,
                                color: AppColors.textMuted,
                              ),
                            ),
                            const SizedBox(height: 4),
                            LinearProgressIndicator(
                              value:
                                  _downloadTotal != null && _downloadTotal! > 0
                                  ? (_downloadReceived / _downloadTotal!).clamp(
                                      0,
                                      1,
                                    )
                                  : null,
                              minHeight: 3,
                            ),
                          ],
                        ),
                      )
                    else
                      FilledButton.icon(
                        onPressed: _showMediaChoices,
                        icon: const Icon(Icons.play_arrow_rounded, size: 17),
                        label: const Text('خيارات المشاهدة'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 38),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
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

  String get _pageTitle => (_page['title'] ?? widget.provider.name).toString();

  Future<void> _inspectPage(InAppWebViewController controller) async {
    try {
      final raw = await controller.evaluateJavascript(source: _metadataScript);
      await _consumeMetadata(raw);
      final videoRaw = await controller.evaluateJavascript(
        source: _videoSourcesScript,
      );
      final parsed = _decodeValue(videoRaw);
      if (parsed is List) {
        for (final item in parsed) {
          if (item is Map)
            _captureMedia(item['url']?.toString());
          else
            _captureMedia(item.toString());
        }
      }
    } catch (_) {
      // Sites may disable JavaScript or navigate during evaluation; the page
      // itself remains usable and resource interception still applies.
    }
  }

  Future<void> _consumeMetadata(dynamic raw) async {
    await CinemaLibraryService.initialize();
    final parsed = _decodeValue(raw);
    if (parsed is! Map) return;
    final pageUrl = (parsed['url'] ?? '').toString();
    if (pageUrl.isEmpty || !pageUrl.startsWith('http')) return;
    final detectedCategory = (parsed['category'] ?? 'unknown').toString();
    final metadata = <String, dynamic>{
      'providerId': widget.provider.id,
      'sourceName': widget.provider.name,
      'url': pageUrl,
      'title': (parsed['title'] ?? widget.provider.name).toString().trim(),
      'description': (parsed['description'] ?? '').toString().trim(),
      'posterUrl': (parsed['posterUrl'] ?? '').toString().trim(),
      'category': _isKnownCategory(detectedCategory)
          ? detectedCategory
          : 'unknown',
    };
    if (!mounted) return;
    final wasBookmarked = CinemaLibraryService.isBookmarked(pageUrl);
    setState(() {
      _page = metadata;
      _bookmarked = wasBookmarked;
    });
    await CinemaLibraryService.addHistory(metadata);
  }

  dynamic _decodeValue(dynamic raw) {
    if (raw is Map || raw is List) return raw;
    if (raw is String) {
      final cleaned = raw.trim();
      if (cleaned.isEmpty || cleaned == 'null') return null;
      try {
        return jsonDecode(cleaned);
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  bool _isKnownCategory(String value) => const {
    'movie',
    'series',
    'anime',
    'cartoon',
    'asianDrama',
  }.contains(value);

  void _captureMedia(String? rawUrl) {
    if (rawUrl == null || rawUrl.isEmpty) return;
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) return;
    final path = uri.path.toLowerCase();
    final looksLikeMedia = const [
      '.m3u8',
      '.mpd',
      '.mp4',
      '.m4v',
      '.webm',
      '.mov',
    ].any(path.endsWith);
    if (!looksLikeMedia || _seenMedia.contains(uri.toString())) return;
    _seenMedia.add(uri.toString());
    if (!mounted) return;
    setState(() {
      if (_media.length < 12) {
        _media.add(
          _MediaCandidate(
            url: uri.toString(),
            kind: _kindFor(path),
            title: _pageTitle,
          ),
        );
      }
    });
  }

  String _kindFor(String path) {
    if (path.endsWith('.m3u8')) return 'HLS / بث مباشر';
    if (path.endsWith('.mpd')) return 'DASH';
    if (path.endsWith('.webm')) return 'WebM';
    return 'ملف فيديو مباشر';
  }

  Future<void> _toggleBookmark() async {
    try {
      final url = (_page['url'] ?? '').toString();
      if (url.isEmpty) return;
      if (_bookmarked) {
        await CinemaLibraryService.removeBookmark(url);
      } else {
        await CinemaLibraryService.saveBookmark(_page);
      }
      if (!mounted) return;
      setState(() => _bookmarked = !_bookmarked);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _bookmarked
                ? 'تمت الإضافة إلى المفضلة.'
                : 'تمت الإزالة من المفضلة.',
          ),
        ),
      );
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('تعذر تحديث المفضلة: $error')));
    }
  }

  Future<void> _showSearch() async {
    final controller = TextEditingController();
    final query = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('البحث في ${widget.provider.name}'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textInputAction: TextInputAction.search,
          onSubmitted: (value) => Navigator.pop(context, value.trim()),
          decoration: const InputDecoration(
            hintText: 'اسم الفيلم أو المسلسل أو الأنمي',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('بحث'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (query == null || query.trim().isEmpty) return;
    final url = widget.provider.searchUrl(query, widget.category);
    if (url == null || _controller == null) return;
    await _controller!.loadUrl(urlRequest: URLRequest(url: WebUri(url)));
  }

  Future<Map<String, String>> _headersFor(String mediaUrl) async {
    final headers = <String, String>{
      'Referer': (_page['url'] ?? widget.initialUrl).toString(),
    };
    try {
      final controller = _controller;
      if (controller != null) {
        final rawAgent = await controller.evaluateJavascript(
          source: 'navigator.userAgent',
        );
        final agent = rawAgent?.toString().replaceAll('"', '').trim() ?? '';
        if (agent.isNotEmpty) headers['User-Agent'] = agent;
      }
    } catch (_) {}
    try {
      final cookies = await CookieManager.instance().getCookies(
        url: WebUri(mediaUrl),
      );
      if (cookies.isNotEmpty)
        headers['Cookie'] = cookies
            .map((cookie) => '${cookie.name}=${cookie.value}')
            .join('; ');
    } catch (_) {}
    return headers;
  }

  Future<void> _showMediaChoices() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.backgroundPanel,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(15, 12, 15, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'اختر رابط التشغيل',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w800,
                  fontSize: 17,
                ),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _media.length,
                  separatorBuilder: (_, __) =>
                      const Divider(color: Colors.white10),
                  itemBuilder: (context, index) {
                    final item = _media[index];
                    final isDirect = _isDirectDownload(item.url);
                    return ListTile(
                      leading: Icon(
                        item.url.toLowerCase().contains('.m3u8') ||
                                item.url.toLowerCase().contains('.mpd')
                            ? Icons.live_tv_rounded
                            : Icons.video_file_rounded,
                        color: AppColors.accentGold,
                      ),
                      title: Text(
                        item.title.isEmpty ? widget.provider.name : item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(
                        item.kind,
                        style: const TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 11,
                        ),
                      ),
                      trailing: Wrap(
                        spacing: 3,
                        children: [
                          IconButton(
                            tooltip: 'المشاهدة داخل أرام',
                            onPressed: () async {
                              Navigator.pop(context);
                              final headers = await _headersFor(item.url);
                              if (!mounted) return;
                              await Navigator.of(this.context).push<void>(
                                MaterialPageRoute<void>(
                                  builder: (_) => CinemaPlayerScreen(
                                    title: item.title.isEmpty
                                        ? widget.provider.name
                                        : item.title,
                                    streamUrl: item.url,
                                    headers: headers,
                                  ),
                                ),
                              );
                            },
                            icon: const Icon(
                              Icons.play_circle_outline_rounded,
                              color: AppColors.accentPrimary,
                            ),
                          ),
                          IconButton(
                            tooltip: isDirect
                                ? 'تنزيل ملف مباشر'
                                : 'التنزيل غير متاح لهذا النوع',
                            onPressed: isDirect
                                ? () {
                                    Navigator.pop(context);
                                    unawaited(
                                      _downloadMedia(
                                        item.url,
                                        title: item.title,
                                      ),
                                    );
                                  }
                                : () {
                                    ScaffoldMessenger.of(this.context)
                                        .showSnackBar(
                                          const SnackBar(
                                            content: Text(
                                              'هذا رابط بث HLS/DASH. التنزيل دون اتصال يتطلب ملفًا مباشرًا يتيحه المصدر.',
                                            ),
                                          ),
                                        );
                                  },
                            icon: Icon(
                              Icons.download_rounded,
                              color: isDirect
                                  ? AppColors.accentGold
                                  : AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  bool _isDirectDownload(String url) {
    final path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
    return const ['.mp4', '.m4v', '.webm', '.mov'].any(path.endsWith);
  }

  Future<void> _downloadMedia(
    String url, {
    String? filenameHint,
    String? title,
  }) async {
    if (_downloadBusy) return;
    final direct =
        _isDirectDownload(url) ||
        const [
          '.mp4',
          '.m4v',
          '.webm',
          '.mov',
        ].any((ext) => (filenameHint ?? '').toLowerCase().endsWith(ext));
    if (!direct) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'المصدر لم يوفّر ملف فيديو مباشرًا قابلًا للتنزيل. يمكنك المشاهدة عبر الإنترنت.',
            ),
          ),
        );
      return;
    }
    if (CinemaLibraryService.setting('confirmDownloads', defaultValue: true) ==
        true) {
      final approved = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('تنزيل إلى الجهاز؟'),
          content: const Text(
            'سيُحفظ ملف الفيديو داخل مكتبة السينما. تأكد أن المصدر يتيح تنزيل هذا الملف.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('تنزيل'),
            ),
          ],
        ),
      );
      if (approved != true) return;
    }
    if (!mounted) return;
    setState(() {
      _downloadBusy = true;
      _downloadReceived = 0;
      _downloadTotal = null;
    });
    try {
      final headers = await _headersFor(url);
      final record = await CinemaLibraryService.downloadDirectMedia(
        url: url,
        title: title?.trim().isNotEmpty == true ? title!.trim() : _pageTitle,
        referer: (_page['url'] ?? widget.initialUrl).toString(),
        headers: headers,
        filenameHint: filenameHint,
        onProgress: (received, total) {
          if (mounted)
            setState(() {
              _downloadReceived = received;
              _downloadTotal = total;
            });
        },
      );
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('تم الحفظ في مكتبة التحميلات: ${record['filename']}'),
          ),
        );
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('تعذر التنزيل: $error')));
    } finally {
      if (mounted) setState(() => _downloadBusy = false);
    }
  }

  static const String _metadataScript = r'''(function(){
    const meta=(s)=>document.querySelector(s)?.getAttribute('content')||'';
    const title=meta('meta[property="og:title"]')||meta('meta[name="twitter:title"]')||document.querySelector('h1')?.innerText?.trim()||document.title||'';
    const description=meta('meta[property="og:description"]')||meta('meta[name="description"]')||meta('meta[name="twitter:description"]')||'';
    const poster=meta('meta[property="og:image"]')||meta('meta[name="twitter:image"]')||document.querySelector('article img, .poster img, .post-thumbnail img, .thumb img')?.src||'';
    let type='unknown';
    const path=(location.pathname+' '+document.title+' '+description).toLowerCase();
    const scripts=[...document.querySelectorAll('script[type="application/ld+json"]')];
    const nodes=[];
    for(const script of scripts){try{const v=JSON.parse(script.textContent||'null');if(Array.isArray(v))nodes.push(...v);else if(v)nodes.push(v);}catch(e){}}
    const stack=[...nodes];
    while(stack.length){const node=stack.pop();if(!node||typeof node!=='object')continue;const values=[].concat(node['@type']||[]).map(x=>String(x).toLowerCase());
      if(values.some(x=>x.includes('anime')))type='anime';
      else if(values.some(x=>x==='cartoon' || x.includes('cartoon')))type='cartoon';
      else if(values.some(x=>x==='movie' || x==='film'))type='movie';
      else if(values.some(x=>x.includes('tvseries')||x.includes('series')||x.includes('episode')||x.includes('season')))type='series';
      if(type!=='unknown')break;
      if(node['@graph'])stack.push(...[].concat(node['@graph']));
    }
    if(type==='unknown'){
      if(/anime|أنمي/.test(path))type='anime';
      else if(/cartoon|كرتون|رسوم متحركة/.test(path))type='cartoon';
      else if(/\/movies?\/|movie-details|film-details|افلام|فيلم/.test(location.pathname.toLowerCase()))type='movie';
      else if(/\/series?\/|episode|season|show-details|مسلسل|حلقات|موسم/.test(location.pathname.toLowerCase()))type='series';
      else if(/asian.?drama|دراما.?آسيوية/.test(path))type='asianDrama';
    }
    return JSON.stringify({url:location.href,title,description,posterUrl:poster,category:type});
  })()''';

  static const String _videoSourcesScript = r'''(function(){
    const out=[];const seen=new Set();
    const add=(u)=>{try{u=new URL(u,location.href).href;if(!seen.has(u)&&/\.(m3u8|mpd|mp4|m4v|webm|mov)(?:[?#]|$)/i.test(u)){seen.add(u);out.push({url:u});}}catch(e){}};
    document.querySelectorAll('video,source').forEach(el=>{add(el.currentSrc||el.src||el.getAttribute('src')||'');});
    document.querySelectorAll('a[href]').forEach(el=>{const h=el.href||'';if(/\.(mp4|m4v|webm|mov)(?:[?#]|$)/i.test(h))add(h);});
    return JSON.stringify(out.slice(0,12));
  })()''';
}

class _MediaCandidate {
  const _MediaCandidate({
    required this.url,
    required this.kind,
    required this.title,
  });
  final String url;
  final String kind;
  final String title;
}
