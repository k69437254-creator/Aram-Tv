import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../core/theme/app_theme.dart';
import 'majed_sport_player_screen.dart';

enum _LiveHdDay { yesterday, today, tomorrow }

extension _LiveHdDayLabel on _LiveHdDay {
  String get appLabel => switch (this) {
    _LiveHdDay.yesterday => 'الأمس',
    _LiveHdDay.today => 'اليوم',
    _LiveHdDay.tomorrow => 'الغد',
  };

  String get siteLabel => switch (this) {
    _LiveHdDay.yesterday => 'مباريات الأمس',
    _LiveHdDay.today => 'مباريات اليوم',
    _LiveHdDay.tomorrow => 'مباريات الغد',
  };
}

enum _LiveHdStatus { live, finished, upcoming, unknown }

enum _LiveHdStatusFilter { all, live, finished, upcoming }

extension _LiveHdStatusLabel on _LiveHdStatus {
  String get label => switch (this) {
    _LiveHdStatus.live => 'جارية الآن',
    _LiveHdStatus.finished => 'انتهت',
    _LiveHdStatus.upcoming => 'قادمة',
    _LiveHdStatus.unknown => 'متاحة',
  };
}

extension _LiveHdStatusFilterLabel on _LiveHdStatusFilter {
  String get label => switch (this) {
    _LiveHdStatusFilter.all => 'الكل',
    _LiveHdStatusFilter.live => 'مباشر',
    _LiveHdStatusFilter.finished => 'المنتهية',
    _LiveHdStatusFilter.upcoming => 'القادمة',
  };
}

class _LiveHdMatch {
  const _LiveHdMatch({
    required this.id,
    required this.title,
    required this.pageUri,
    required this.status,
    this.kickoffText,
    this.league,
  });

  final String id;
  final String title;
  final Uri pageUri;
  final _LiveHdStatus status;
  final String? kickoffText;
  final String? league;

  factory _LiveHdMatch.fromMap(Map<dynamic, dynamic> map) {
    final url = Uri.parse('${map['pageUrl'] ?? map['url'] ?? ''}');
    final statusText = '${map['status'] ?? ''}'.toLowerCase();
    final status = statusText == 'live'
        ? _LiveHdStatus.live
        : statusText == 'finished'
        ? _LiveHdStatus.finished
        : statusText == 'upcoming'
        ? _LiveHdStatus.upcoming
        : _LiveHdStatus.unknown;
    final givenTitle = '${map['title'] ?? ''}'.trim();
    final fallback = url.pathSegments.isEmpty
        ? 'مباراة مباشرة'
        : Uri.decodeComponent(url.pathSegments.last)
              .replaceAll(RegExp(r'[-_]+'), ' ')
              .trim();
    return _LiveHdMatch(
      id: url.toString(),
      title: givenTitle.isEmpty ? fallback : givenTitle,
      pageUri: url,
      status: status,
      kickoffText: _optionalText(map['kickoff']),
      league: _optionalText(map['league']),
    );
  }

  static String? _optionalText(dynamic value) {
    final text = '$value'.trim();
    return text.isEmpty || text == 'null' ? null : text;
  }
}

/// Source two uses the same Aram match-card pattern and the existing in-app
/// player screen. The website's own match pages remain the authority for player
/// URLs and server switching; no media URL is extracted or re-hosted.
class LiveHdScreen extends StatefulWidget {
  const LiveHdScreen({super.key, this.isTv = false});

  final bool isTv;

  @override
  State<LiveHdScreen> createState() => _LiveHdScreenState();
}

class _LiveHdScreenState extends State<LiveHdScreen>
    with WidgetsBindingObserver {
  static const String _homeUrl = 'https://livehd.media/';
  static const Duration _refreshInterval = Duration(minutes: 1);

  InAppWebViewController? _controller;
  Timer? _refreshTimer;
  String _currentUrl = _homeUrl;
  List<_LiveHdMatch> _matches = const [];
  _LiveHdDay _selectedDay = _LiveHdDay.today;
  _LiveHdStatusFilter _selectedStatus = _LiveHdStatusFilter.all;
  String _selectedLeague = 'الكل';
  int _progress = 0;
  bool _failed = false;
  bool _sourcePageLoaded = false;
  bool _nativeListAvailable = false;
  bool _canGoBack = false;
  bool _openingMatch = false;
  bool _appResumed = true;

  static const String _captureMatchClicks = r'''(() => {
    if (window.__aramLiveHdClickCaptureInstalled) return;
    window.__aramLiveHdClickCaptureInstalled = true;
    const clean = value => String(value || '').replace(/\s+/g, ' ').trim();
    const isDayRoute = path => /^\/matches?-(today|yesterday|tomorrow)\/?$/i.test(path || '');
    document.addEventListener('click', event => {
      const target = event.target;
      const anchor = target && target.closest ? target.closest('a[href]') : null;
      if (!anchor) return;
      let url;
      try { url = new URL(anchor.href, location.href); } catch (_) { return; }
      const host = String(url.hostname || '').toLowerCase();
      if (!(host === 'livehd.media' || host.endsWith('.livehd.media'))) return;
      if (!/match/i.test(url.pathname) || isDayRoute(url.pathname) || /^\/matches?\/?$/i.test(url.pathname)) return;
      event.preventDefault();
      event.stopPropagation();
      if (event.stopImmediatePropagation) event.stopImmediatePropagation();
      const names = Array.from(anchor.querySelectorAll('img[alt],img[title]'))
        .map(img => clean(img.getAttribute('alt') || img.getAttribute('title')))
        .filter(Boolean);
      const title = clean(anchor.getAttribute('aria-label') || anchor.title ||
        (names.length >= 2 ? names.slice(0, 2).reverse().join(' × ') : '') ||
        anchor.innerText || anchor.textContent || url.pathname).slice(0, 140);
      window.flutter_inappwebview.callHandler('aramOpenLiveHdMatch', {
        url: url.href,
        title: title
      });
    }, true);
  })();''';

  static const String _extractMatches = r'''(() => {
    const clean = value => String(value || '').replace(/\s+/g, ' ').trim();
    const isDayRoute = path => /^\/matches?-(today|yesterday|tomorrow)\/?$/i.test(path || '');
    const isMatchPath = path => /match/i.test(path || '') && !isDayRoute(path) && !/^\/matches?\/?$/i.test(path || '');
    const statusOf = text => {
      if (/جارية\s*الآن|مباشر|\blive\b|in progress/i.test(text)) return 'live';
      if (/انتهت|منتهية|\bfinished\b|full time|\bft\b/i.test(text)) return 'finished';
      if (/قادمة|بعد\s*قليل|لم\s*تبدأ|\bupcoming\b|not started|soon/i.test(text)) return 'upcoming';
      return 'unknown';
    };
    const host = String(location.hostname || '').toLowerCase();
    if (!(host === 'livehd.media' || host.endsWith('.livehd.media'))) return;
    const links = Array.from(document.querySelectorAll('a[href]'));
    const unique = new Map();
    for (const anchor of links) {
      let url;
      try { url = new URL(anchor.href, location.href); } catch (_) { continue; }
      const linkHost = String(url.hostname || '').toLowerCase();
      if (!(linkHost === 'livehd.media' || linkHost.endsWith('.livehd.media')) || !isMatchPath(url.pathname)) continue;
      if (unique.has(url.href)) continue;

      let card = anchor;
      let chosenText = clean(anchor.innerText || anchor.textContent);
      let chosenImages = Array.from(anchor.querySelectorAll('img'));
      let chosenStatus = statusOf(chosenText);
      for (let node = anchor.parentElement, depth = 0; node && depth < 6; node = node.parentElement, depth++) {
        const text = clean(node.innerText || node.textContent);
        const images = Array.from(node.querySelectorAll('img'));
        const status = statusOf(text);
        const hasClock = /(?:[01]?\d|2[0-3]):[0-5]\d/.test(text);
        const suitable = text.length >= 8 && text.length <= 700 &&
          (images.length >= 2 || status !== 'unknown' || hasClock);
        if (suitable) {
          card = node;
          chosenText = text;
          chosenImages = images;
          chosenStatus = status;
          if (images.length >= 2 && status !== 'unknown') break;
        }
      }

      const imageNames = chosenImages
        .map(img => clean(img.getAttribute('alt') || img.getAttribute('title') || img.getAttribute('data-team')))
        .filter(name => name && !/logo|image|team|club/i.test(name))
        .filter((name, index, items) => items.indexOf(name) === index)
        .slice(0, 4);
      let title = clean(anchor.getAttribute('aria-label') || anchor.title);
      if (!title && imageNames.length >= 2) title = imageNames.slice(0, 2).reverse().join(' × ');
      if (!title) {
        const lines = String(card.innerText || card.textContent || '').split(/[\n\r]+/).map(clean).filter(Boolean);
        const ignored = /جارية\s*الآن|مباشر|انتهت|منتهية|قادمة|بعد\s*قليل|لم\s*تبدأ|\b(live|finished|upcoming|soon|ft)\b|(?:[01]?\d|2[0-3]):[0-5]\d|^\d+\s*[-:]\s*\d+$/i;
        const candidates = lines.filter(line => !ignored.test(line) && line.length >= 2 && line.length <= 70);
        title = candidates.length >= 2 ? candidates.slice(0, 2).reverse().join(' × ') : clean(anchor.innerText || anchor.textContent);
      }
      title = clean(title).slice(0, 140);
      if (!title) title = decodeURIComponent(url.pathname.split('/').filter(Boolean).pop() || 'مباراة مباشرة').replace(/[-_]+/g, ' ');

      const clock = chosenText.match(/(?:[01]?\d|2[0-3]):[0-5]\d(?:\s*(?:AM|PM))?/i);
      const leagueNodes = Array.from(card.querySelectorAll('span,p,small,div,section,li'))
        .map(node => clean(node.innerText || node.textContent))
        .filter(text => text.length > 2 && text.length <= 48 &&
          /الدوري|كأس|دوري أبطال|Premier League|La Liga|Serie A|Bundesliga|Ligue 1|Champions League/i.test(text))
        .sort((a, b) => a.length - b.length);
      const leagueMatch = chosenText.match(/(?:الدوري|كأس|دوري أبطال|Premier League|La Liga|Serie A|Bundesliga|Ligue 1|Champions League)[^\n]{0,52}/i);
      unique.set(url.href, {
        id: url.href,
        pageUrl: url.href,
        title: title,
        status: chosenStatus,
        kickoff: clock ? clean(clock[0]) : '',
        league: leagueNodes.length ? leagueNodes[0] : (leagueMatch ? clean(leagueMatch[0]) : '')
      });
    }
    const result = Array.from(unique.values()).slice(0, 100);
    window.flutter_inappwebview.callHandler('aramLiveHdMatchesFound', result);
    return result.length;
  })();''';

  static const String _saveFallbackState = r'''(() => {
    const clean = value => String(value || '').replace(/\s+/g, ' ').trim();
    const active = Array.from(document.querySelectorAll('button,a,label,[role="button"],[aria-pressed="true"],[aria-selected="true"]'))
      .filter(el => /\b(active|selected|current|checked|true)\b/i.test(String(el.className || '') + ' ' + String(el.getAttribute('aria-pressed') || '') + ' ' + String(el.getAttribute('aria-selected') || '')))
      .map(el => clean(el.innerText || el.textContent || el.getAttribute('aria-label')))
      .filter(text => text.length > 0 && text.length < 55).slice(0, 8);
    try { sessionStorage.setItem('__aramLiveHdState', JSON.stringify({x: scrollX || 0, y: scrollY || 0, active: Array.from(new Set(active))})); } catch (_) {}
  })();''';

  static const String _restoreFallbackState = r'''(() => {
    let saved;
    try {
      const raw = sessionStorage.getItem('__aramLiveHdState');
      if (!raw) return;
      sessionStorage.removeItem('__aramLiveHdState');
      saved = JSON.parse(raw);
    } catch (_) { return; }
    const clean = value => String(value || '').replace(/\s+/g, ' ').trim();
    const isActive = el => /\b(active|selected|current|checked|true)\b/i.test(String(el.className || '') + ' ' + String(el.getAttribute('aria-pressed') || '') + ' ' + String(el.getAttribute('aria-selected') || ''));
    const labels = Array.isArray(saved.active) ? saved.active : [];
    let index = 0;
    const next = () => {
      if (index >= labels.length) { window.scrollTo(Number(saved.x) || 0, Number(saved.y) || 0); return; }
      const wanted = labels[index++];
      const target = Array.from(document.querySelectorAll('button,a,label,[role="button"]')).find(el => clean(el.innerText || el.textContent || el.getAttribute('aria-label')) === wanted);
      if (target && !isActive(target)) target.click();
      window.setTimeout(next, target && !isActive(target) ? 180 : 30);
    };
    window.setTimeout(next, 250);
  })();''';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshTimer = Timer.periodic(_refreshInterval, (_) {
      if (!mounted || !_appResumed || _openingMatch || !_isListPage) return;
      unawaited(_refreshList());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appResumed = state == AppLifecycleState.resumed;
  }

  static bool _isSameSite(Uri uri) {
    final host = uri.host.toLowerCase();
    return host == 'livehd.media' || host.endsWith('.livehd.media');
  }

  static bool _isMatchPage(Uri uri) {
    if (!_isSameSite(uri)) return false;
    final path = uri.path;
    if (RegExp(r'^/matches?-(today|yesterday|tomorrow)/?$', caseSensitive: false).hasMatch(path)) return false;
    if (RegExp(r'^/matches?/?$', caseSensitive: false).hasMatch(path)) return false;
    return RegExp(r'match', caseSensitive: false).hasMatch(path);
  }

  bool get _isListPage {
    final uri = Uri.tryParse(_currentUrl);
    if (uri == null || !_isSameSite(uri)) return false;
    final path = uri.path.trim();
    if (path.isEmpty || path == '/') return true;
    if (RegExp(r'^/matches?-(today|yesterday|tomorrow)/?$', caseSensitive: false).hasMatch(path)) return true;
    return !_isMatchPage(uri);
  }

  Future<void> _syncCurrentPageState() async {
    final controller = _controller;
    if (controller == null) return;
    final hadNativeList = _nativeListAvailable;
    try {
      await controller.evaluateJavascript(source: _captureMatchClicks);
      if (_selectedDay != _LiveHdDay.today) {
        await controller.evaluateJavascript(source: _siteDayClickScript(_selectedDay.siteLabel));
        await Future<void>.delayed(const Duration(milliseconds: 650));
      }
      if (!hadNativeList) {
        await controller.evaluateJavascript(source: _restoreFallbackState);
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
      await controller.evaluateJavascript(source: _extractMatches);
      await _syncNavigationState();
    } catch (_) {
      // Native list remains usable if one of the source page scripts is delayed.
    }
  }

  String _siteDayClickScript(String label) {
    return '''(() => {
      const clean = value => String(value || '').replace(/\\s+/g, ' ').trim();
      const wanted = ${jsonEncode(label)};
      const nodes = Array.from(document.querySelectorAll('button,a,label,[role="button"],[onclick],div,span'));
      const exact = nodes.filter(el => clean(el.innerText || el.textContent || el.getAttribute('aria-label')) === wanted);
      const partial = nodes.filter(el => clean(el.innerText || el.textContent || el.getAttribute('aria-label')).includes(wanted));
      const choices = exact.length ? exact : partial;
      choices.sort((a,b) => (a.innerText || a.textContent || '').length - (b.innerText || b.textContent || '').length);
      const target = choices[0];
      if (target) { target.click(); return true; }
      return false;
    })();''';
  }

  Future<void> _handleMatchesFound(List<dynamic> args) async {
    if (!mounted || args.isEmpty) return;
    final payload = args.first;
    if (payload is! List) return;
    final parsed = <_LiveHdMatch>[];
    final seen = <String>{};
    for (final item in payload) {
      if (item is! Map) continue;
      try {
        final match = _LiveHdMatch.fromMap(item);
        if (!_isMatchPage(match.pageUri) || !seen.add(match.id)) continue;
        if (match.title.trim().isEmpty) continue;
        parsed.add(match);
      } catch (_) {
        // Skip a malformed card instead of making the entire source unavailable.
      }
    }
    if (!mounted) return;
    setState(() {
      _matches = parsed;
      _nativeListAvailable = parsed.isNotEmpty;
      _sourcePageLoaded = true;
      _failed = false;
      _progress = 100;
      if (_selectedLeague != 'الكل' && !parsed.any((match) => match.league == _selectedLeague)) {
        _selectedLeague = 'الكل';
      }
    });
  }

  Future<void> _refreshList() async {
    final controller = _controller;
    if (controller == null || _openingMatch || !_isListPage) return;
    try {
      if (!_nativeListAvailable) {
        await controller.evaluateJavascript(source: _saveFallbackState);
      }
      setState(() => _progress = 0);
      await controller.reload();
    } catch (_) {
      // The previous match list is retained if an automatic refresh fails.
    }
  }

  Future<void> _reload() async {
    if (_isListPage) {
      await _refreshList();
    } else {
      try {
        await _controller?.reload();
      } catch (_) {}
    }
  }

  Future<void> _openHome() async {
    setState(() {
      _failed = false;
      _progress = 0;
      _currentUrl = _homeUrl;
      _selectedDay = _LiveHdDay.today;
    });
    try {
      await _controller?.loadUrl(urlRequest: URLRequest(url: WebUri(_homeUrl)));
    } catch (_) {}
  }

  Future<void> _selectDay(_LiveHdDay day) async {
    if (_selectedDay == day) return;
    setState(() {
      _selectedDay = day;
      _selectedLeague = 'الكل';
    });
    final controller = _controller;
    if (controller == null || !_sourcePageLoaded) return;
    try {
      await controller.evaluateJavascript(source: _siteDayClickScript(day.siteLabel));
      await Future<void>.delayed(const Duration(milliseconds: 700));
      await controller.evaluateJavascript(source: _extractMatches);
    } catch (_) {}
  }

  Future<void> _openMatch(Uri uri, String title) async {
    if (!mounted || _openingMatch || !_isMatchPage(uri)) return;
    setState(() => _openingMatch = true);
    final referrer = Uri.tryParse(_currentUrl) ?? Uri.parse(_homeUrl);
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => MajedSportPlayerScreen(
            playerUri: uri,
            matchTitle: title.trim().isEmpty ? _titleFromUri(uri) : title.trim(),
            referrerUri: referrer,
            isTv: widget.isTv,
            sourcePagePlayerOnly: true,
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _openingMatch = false);
    }
  }

  String _titleFromUri(Uri uri) {
    final parts = uri.pathSegments.where((segment) => segment.isNotEmpty).toList();
    if (parts.isEmpty) return 'مباراة مباشرة';
    final slug = Uri.decodeComponent(parts.last)
        .replaceAll(RegExp(r'[-_]+'), ' ')
        .trim();
    if (slug.isEmpty || slug.toLowerCase().contains('match')) return 'مباراة مباشرة';
    return slug.length > 100 ? slug.substring(0, 100) : slug;
  }

  List<_LiveHdMatch> get _filteredMatches {
    return _matches.where((match) {
      final statusMatches = switch (_selectedStatus) {
        _LiveHdStatusFilter.all => true,
        _LiveHdStatusFilter.live => match.status == _LiveHdStatus.live,
        _LiveHdStatusFilter.finished => match.status == _LiveHdStatus.finished,
        _LiveHdStatusFilter.upcoming => match.status == _LiveHdStatus.upcoming || match.status == _LiveHdStatus.unknown,
      };
      final leagueMatches = _selectedLeague == 'الكل' || match.league == _selectedLeague;
      return statusMatches && leagueMatches;
    }).toList();
  }

  List<String> get _leagues {
    final values = _matches
        .map((match) => match.league?.trim() ?? '')
        .where((league) => league.isNotEmpty && league != 'الكل')
        .toSet()
        .toList()
      ..sort();
    return ['الكل', ...values];
  }

  Future<void> _syncNavigationState() async {
    final controller = _controller;
    if (controller == null) return;
    try {
      final canGoBack = await controller.canGoBack();
      if (!mounted || canGoBack == _canGoBack) return;
      setState(() => _canGoBack = canGoBack);
    } catch (_) {
      // The WebView can be navigating while its history is inspected.
    }
  }

  Future<void> _goBack() async {
    final controller = _controller;
    if (controller != null) {
      try {
        if (await controller.canGoBack()) {
          await controller.goBack();
          return;
        }
      } catch (_) {}
    }
    if (mounted) await Navigator.of(context).maybePop();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _refreshTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_canGoBack,
      onPopInvoked: (didPop) {
        if (!didPop && _canGoBack) unawaited(_goBack());
      },
      child: Scaffold(
        backgroundColor: AppColors.backgroundDeep,
        appBar: AppBar(
          title: const Text('المصدر الثاني'),
          leading: IconButton(
            tooltip: 'اختيار المصدر',
            onPressed: () => unawaited(_goBack()),
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          actions: [
            IconButton(
              tooltip: 'تحديث المباريات',
              onPressed: () => unawaited(_reload()),
              icon: const Icon(Icons.refresh_rounded),
            ),
            IconButton(
              tooltip: 'قائمة المباريات',
              onPressed: () => unawaited(_openHome()),
              icon: const Icon(Icons.home_rounded),
            ),
          ],
        ),
        body: Stack(
          children: [
            InAppWebView(
              initialUrlRequest: URLRequest(url: WebUri(_homeUrl)),
              initialSettings: InAppWebViewSettings(
                javaScriptEnabled: true,
                domStorageEnabled: true,
                mediaPlaybackRequiresUserGesture: true,
                allowsInlineMediaPlayback: true,
                supportMultipleWindows: false,
                javaScriptCanOpenWindowsAutomatically: false,
                thirdPartyCookiesEnabled: true,
                safeBrowsingEnabled: true,
                supportZoom: false,
                useShouldOverrideUrlLoading: true,
                transparentBackground: false,
              ),
              onWebViewCreated: (controller) {
                _controller = controller;
                controller.addJavaScriptHandler(
                  handlerName: 'aramLiveHdMatchesFound',
                  callback: (args) async {
                    await _handleMatchesFound(args);
                    return true;
                  },
                );
                controller.addJavaScriptHandler(
                  handlerName: 'aramOpenLiveHdMatch',
                  callback: (args) async {
                    if (!mounted || args.isEmpty) return null;
                    final value = args.first;
                    if (value is! Map) return null;
                    final uri = Uri.tryParse('${value['url'] ?? ''}');
                    if (uri == null || !_isMatchPage(uri)) return null;
                    final rawTitle = '${value['title'] ?? ''}'.trim();
                    unawaited(_openMatch(uri, rawTitle));
                    return true;
                  },
                );
              },
              onLoadStart: (controller, url) {
                if (!mounted) return;
                setState(() {
                  _currentUrl = url?.toString() ?? _homeUrl;
                  _progress = 0;
                  _failed = false;
                });
              },
              onProgressChanged: (controller, progress) {
                if (!mounted) return;
                setState(() => _progress = progress);
              },
              onLoadStop: (controller, url) async {
                if (!mounted) return;
                setState(() {
                  _currentUrl = url?.toString() ?? _currentUrl;
                  _sourcePageLoaded = true;
                  _progress = 100;
                  _failed = false;
                });
                await _syncCurrentPageState();
              },
              onUpdateVisitedHistory: (controller, url, isReload) {
                if (mounted && url != null) _currentUrl = url.toString();
                unawaited(_syncNavigationState());
              },
              onReceivedError: (controller, request, error) {
                if (request.isForMainFrame != true || !mounted) return;
                if (_nativeListAvailable) {
                  // Keep the last good native match list visible if a background
                  // refresh fails; the next scheduled refresh may recover.
                  setState(() => _progress = 100);
                  return;
                }
                setState(() {
                  _failed = true;
                  _progress = 0;
                });
              },
              shouldOverrideUrlLoading: (controller, action) async {
                final uri = Uri.tryParse(action.request.url?.toString() ?? '');
                if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) {
                  return NavigationActionPolicy.CANCEL;
                }
                if (!action.isForMainFrame) return NavigationActionPolicy.ALLOW;
                if (!_isSameSite(uri)) return NavigationActionPolicy.CANCEL;
                if (_isMatchPage(uri) && action.hasGesture == true) {
                  unawaited(_openMatch(uri, _titleFromUri(uri)));
                  return NavigationActionPolicy.CANCEL;
                }
                return NavigationActionPolicy.ALLOW;
              },
              onCreateWindow: (controller, createWindowAction) async => false,
            ),
            if (_nativeListAvailable)
              Positioned.fill(child: _buildNativeMatchList()),
            if (_openingMatch)
              const Align(
                alignment: Alignment.topCenter,
                child: LinearProgressIndicator(
                  minHeight: 2,
                  color: AppColors.accentMint,
                ),
              ),
            if (_progress < 100 && !_failed && !_nativeListAvailable)
              Align(
                alignment: Alignment.topCenter,
                child: LinearProgressIndicator(
                  value: _progress == 0 ? null : _progress / 100,
                  minHeight: 2,
                  backgroundColor: Colors.transparent,
                  color: AppColors.accentPrimary,
                ),
              ),
            if (_failed)
              Positioned.fill(
                child: ColoredBox(
                  color: AppColors.backgroundDeep.withOpacity(0.96),
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.cloud_off_rounded, size: 44, color: AppColors.textMuted),
                          const SizedBox(height: 12),
                          const Text(
                            'تعذّر تحميل المصدر الثاني. تحقق من اتصال الإنترنت ثم أعد المحاولة.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: AppColors.textPrimary, fontSize: 15),
                          ),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            onPressed: () => unawaited(_reload()),
                            icon: const Icon(Icons.refresh_rounded),
                            label: const Text('إعادة المحاولة'),
                          ),
                        ],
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

  Widget _buildNativeMatchList() {
    final matches = _filteredMatches;
    return ColoredBox(
      color: AppColors.backgroundDeep,
      child: SafeArea(
        child: Column(
          children: [
            if (_progress < 100)
              const LinearProgressIndicator(minHeight: 2),
            Padding(
              padding: EdgeInsets.fromLTRB(widget.isTv ? 28 : 14, 10, widget.isTv ? 28 : 14, 8),
              child: Row(
                children: [
                  for (final day in _LiveHdDay.values)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: ChoiceChip(
                          label: SizedBox(
                            width: double.infinity,
                            child: Text(day.appLabel, textAlign: TextAlign.center,
                              style: TextStyle(fontSize: widget.isTv ? 16 : 13, fontWeight: FontWeight.w700)),
                          ),
                          selected: _selectedDay == day,
                          onSelected: (_) => unawaited(_selectDay(day)),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            SizedBox(
              height: 46,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(horizontal: widget.isTv ? 28 : 14, vertical: 3),
                children: [
                  for (final filter in _LiveHdStatusFilter.values)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 7),
                      child: ChoiceChip(
                        label: Text(filter.label),
                        selected: _selectedStatus == filter,
                        onSelected: (_) => setState(() => _selectedStatus = filter),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(widget.isTv ? 30 : 16, 0, widget.isTv ? 30 : 16, 8),
              child: Row(
                children: [
                  const Icon(Icons.sync_rounded, size: 15, color: AppColors.textMuted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'تحديث تلقائي كل دقيقة',
                      style: const TextStyle(color: AppColors.textMuted, fontSize: 11),
                    ),
                  ),
                  if (_leagues.length > 1)
                    DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: _leagues.contains(_selectedLeague) ? _selectedLeague : 'الكل',
                        dropdownColor: AppColors.backgroundElevated,
                        style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
                        items: [
                          for (final league in _leagues)
                            DropdownMenuItem<String>(value: league, child: Text(league, maxLines: 1, overflow: TextOverflow.ellipsis)),
                        ],
                        onChanged: (value) {
                          if (value != null) setState(() => _selectedLeague = value);
                        },
                      ),
                    ),
                  const SizedBox(width: 8),
                  Text('${matches.length} مباراة', style: const TextStyle(color: AppColors.textSecondary, fontSize: 11)),
                ],
              ),
            ),
            Expanded(
              child: matches.isEmpty
                  ? RefreshIndicator(
                      onRefresh: _refreshList,
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: const [
                          SizedBox(height: 100),
                          Center(child: Text('لا توجد مباريات ضمن التصفية الحالية.', style: TextStyle(color: AppColors.textSecondary))),
                        ],
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _refreshList,
                      child: ListView.separated(
                        padding: EdgeInsets.fromLTRB(widget.isTv ? 28 : 12, 4, widget.isTv ? 28 : 12, 26),
                        physics: const AlwaysScrollableScrollPhysics(),
                        itemCount: matches.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, index) => _matchCard(matches[index]),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _matchCard(_LiveHdMatch match) {
    final statusColor = switch (match.status) {
      _LiveHdStatus.live => AppColors.accentPrimary,
      _LiveHdStatus.finished => AppColors.textMuted,
      _LiveHdStatus.upcoming => AppColors.accentGold,
      _LiveHdStatus.unknown => AppColors.textSecondary,
    };
    return Card(
      color: AppColors.backgroundElevated,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: _openingMatch ? null : () => unawaited(_openMatch(match.pageUri, match.title)),
        child: Padding(
          padding: EdgeInsets.all(widget.isTv ? 18 : 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      match.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textDirection: TextDirection.rtl,
                      style: TextStyle(color: AppColors.textPrimary, fontSize: widget.isTv ? 19 : 15, fontWeight: FontWeight.w800),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(color: statusColor.withOpacity(0.12), borderRadius: BorderRadius.circular(20)),
                    child: Text(match.status.label, style: TextStyle(color: statusColor, fontSize: widget.isTv ? 12 : 10, fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  if (match.kickoffText != null) ...[
                    const Icon(Icons.schedule_rounded, size: 15, color: AppColors.textMuted),
                    const SizedBox(width: 5),
                    Text(match.kickoffText!, style: const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
                  ],
                  if (match.league != null) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(match.league!, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
                    ),
                  ] else
                    const Spacer(),
                  const SizedBox(width: 9),
                  Container(
                    width: 34,
                    height: 34,
                    decoration: const BoxDecoration(color: AppColors.accentPrimary, shape: BoxShape.circle),
                    child: const Icon(Icons.play_arrow_rounded, color: AppColors.backgroundDeep, size: 24),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
