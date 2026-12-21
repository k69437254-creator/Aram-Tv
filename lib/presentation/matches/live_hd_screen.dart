import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/image_cache_sizing.dart';
import 'aram_stadium_background.dart';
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

extension _LiveHdStatusLabel on _LiveHdStatus {
  String get label => switch (this) {
    _LiveHdStatus.live => 'جارية الآن',
    _LiveHdStatus.finished => 'انتهت',
    _LiveHdStatus.upcoming => 'قادمة',
    _LiveHdStatus.unknown => 'متاحة',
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
    this.teamLogoUrls = const [],
  });

  final String id;
  final String title;
  final Uri pageUri;
  final _LiveHdStatus status;
  final String? kickoffText;
  final String? league;
  final List<String> teamLogoUrls;

  static String normaliseTitle(String raw) {
    var title = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    title = title.replaceFirst(
      RegExp(r'^(?:مشاهدة|مشاهده|شاهد|watch)\s+(?:مباراة\s+)?', caseSensitive: false),
      '',
    );
    title = title.replaceFirst(
      RegExp(
        r'\s*(?:بث\s+مباشر|مباشر|livehd7|الأسطورة|الاسطورة|'
        r'لبث\s+المباريات|مشاهدة\s+مباريات|مباريات\s+اليوم|'
        r'القنوات\s+الناقلة|البث\s+المباشر).*$',
        caseSensitive: false,
      ),
      '',
    );
    title = title.replaceFirst(RegExp(r'^مباراة\s+'), '');
    title = title.replaceAll(RegExp(r'\s+(?:و|vs?\.?)\s+', caseSensitive: false), ' × ');
    title = title.replaceAll(RegExp(r'[-_]+'), ' ');
    return title.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static bool isSiteNoiseTitle(String raw) {
    final normalized = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    return RegExp(
      r'(?:go\s*4?\s*kora|جو\s*فور\s*كورة|'
      r'مواقع\s+(?:بث|لبث)\s+المباريات|'
      r'القنوات\s+الناقلة|مشاهدة\s+مباريات|جدول\s+المباريات|'
      r'livehd7|الأسطورة|الاسطورة|بث\s+مباشر)',
      caseSensitive: false,
    ).hasMatch(normalized);
  }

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
    final givenTitle = normaliseTitle('${map['title'] ?? ''}');
    final rawLogoUrls = map['teamLogoUrls'];
    final teamLogoUrls = rawLogoUrls is List
        ? rawLogoUrls
            .map((value) => '$value'.trim())
            .where((value) {
              final logoUri = Uri.tryParse(value);
              return logoUri != null &&
                  (logoUri.scheme == 'https' || logoUri.scheme == 'http') &&
                  logoUri.host.isNotEmpty;
            })
            .take(2)
            .toList(growable: false)
        : const <String>[];
    final fallback = url.pathSegments.isEmpty
        ? 'مباراة مباشرة'
        : Uri.decodeComponent(url.pathSegments.last)
              .replaceAll(RegExp(r'[-_]+'), ' ')
              .trim();
    return _LiveHdMatch(
      id: url.toString(),
      title: givenTitle.isEmpty ? normaliseTitle(fallback) : givenTitle,
      pageUri: url,
      status: status,
      kickoffText: _optionalText(map['kickoff']),
      league: _optionalText(map['league']),
      teamLogoUrls: teamLogoUrls,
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

  // The LiveHD document is only a hidden DOM source. Match extraction and
  // navigation scripts continue to run, while no provider UI is ever painted.
  static const String _hideOriginalSiteUiScript = r'''(() => {
    const styleId = '__aram_source_two_document_cover';
    const styleText = `
      html, body, body * {
        opacity: 0 !important;
        pointer-events: none !important;
      }
    `;
    const install = () => {
      const root = document.documentElement;
      if (!root) return;
      let style = root.querySelector('#' + styleId);
      if (!style) {
        style = document.createElement('style');
        style.id = styleId;
        style.textContent = styleText;
        (root.head || root).appendChild(style);
      }
    };
    install();
    const observer = new MutationObserver(install);
    observer.observe(document, { childList: true, subtree: true });
    document.addEventListener('DOMContentLoaded', install, { once: true });
  })();''';

  InAppWebViewController? _controller;
  Timer? _refreshTimer;
  String _currentUrl = _homeUrl;
  List<_LiveHdMatch> _matches = const [];
  _LiveHdDay _selectedDay = _LiveHdDay.today;
  bool _failed = false;
  bool _sourcePageLoaded = false;
  bool _nativeListAvailable = false;
  bool _matchExtractionCompleted = false;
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
      // Use only the two team-labelled images already present in the site's match card.
      // These are presentation assets; the match page URL and player iframe are unchanged.
      const teamLogoUrls = chosenImages.map(img => {
        const label = clean(img.getAttribute('alt') || img.getAttribute('title') || img.getAttribute('data-team'));
        if (!label || !imageNames.includes(label)) return null;
        const source = img.getAttribute('data-src') || img.getAttribute('data-lazy-src') ||
          img.currentSrc || img.getAttribute('src') || '';
        try {
          const imageUrl = new URL(source, location.href);
          if (imageUrl.protocol !== 'https:' && imageUrl.protocol !== 'http:') return null;
          return { label: label, url: imageUrl.href };
        } catch (_) { return null; }
      }).filter(Boolean)
        .filter((row, index, rows) => rows.findIndex(item => item.url === row.url) === index)
        .slice(0, 2)
        .reverse()
        .map(row => row.url);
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
        league: leagueNodes.length ? leagueNodes[0] : (leagueMatch ? clean(leagueMatch[0]) : ''),
        teamLogoUrls: teamLogoUrls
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
        if (!_isMatchPage(match.pageUri) ||
            _LiveHdMatch.isSiteNoiseTitle(match.title) ||
            !seen.add(match.id)) {
          continue;
        }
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
      _matchExtractionCompleted = true;
      _sourcePageLoaded = true;
      _failed = false;
    });
  }

  Future<void> _refreshList() async {
    final controller = _controller;
    if (controller == null || _openingMatch || !_isListPage) return;
    try {
      if (!_nativeListAvailable) {
        await controller.evaluateJavascript(source: _saveFallbackState);
      }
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
      _currentUrl = _homeUrl;
      _selectedDay = _LiveHdDay.today;
      _matches = const [];
      _nativeListAvailable = false;
      _matchExtractionCompleted = false;
      _sourcePageLoaded = false;
    });
    try {
      await _controller?.loadUrl(urlRequest: URLRequest(url: WebUri(_homeUrl)));
    } catch (_) {}
  }

  Future<void> _selectDay(_LiveHdDay day) async {
    if (_selectedDay == day) return;
    setState(() {
      _selectedDay = day;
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
    try {
      final normalizedTitle = _LiveHdMatch.normaliseTitle(title);
      final matchTitle = normalizedTitle.isEmpty
          ? _LiveHdMatch.normaliseTitle(_titleFromUri(uri))
          : normalizedTitle;
      // A single opaque, zero-transition route owns resolving and playback.
      // This prevents the source WebView from peeking through a pop/push gap.
      await Navigator.of(context).push<void>(
        PageRouteBuilder<void>(
          opaque: true,
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
          pageBuilder: (_, __, ___) => _LiveHdMatchSession(
            matchUri: uri,
            matchTitle: matchTitle,
            referrerUri: uri,
            isTv: widget.isTv,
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

  List<_LiveHdMatch> get _filteredMatches => _matches;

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
          backgroundColor: const Color(0xEE0B111C),
          elevation: 0,
          centerTitle: true,
          title: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.shield_moon_rounded, color: AppColors.accentGold, size: 23),
              const SizedBox(width: 7),
              const Text('المصدر الثاني', style: TextStyle(color: AppColors.accentGold, fontWeight: FontWeight.w900)),
            ],
          ),
          leading: IconButton(
            tooltip: 'اختيار المصدر',
            onPressed: () => unawaited(_goBack()),
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          actions: [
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
              initialUserScripts: UnmodifiableListView<UserScript>([
                UserScript(
                  source: _hideOriginalSiteUiScript,
                  injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
                  forMainFrameOnly: false,
                ),
              ]),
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
                  _failed = false;
                });
              },
              onLoadStop: (controller, url) async {
                if (!mounted) return;
                setState(() {
                  _currentUrl = url?.toString() ?? _currentUrl;
                  _sourcePageLoaded = true;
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
                  return;
                }
                setState(() {
                  _failed = true;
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
            Positioned.fill(child: _buildNativeMatchList()),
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

  Widget _buildLoadingState() {
    final gold = AppColors.accentGold;
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 24),
        padding: EdgeInsets.symmetric(
          horizontal: widget.isTv ? 34 : 28,
          vertical: widget.isTv ? 30 : 24,
        ),
        decoration: BoxDecoration(
          color: const Color(0xD9162030),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: gold.withOpacity(.45), width: 1.2),
          boxShadow: [
            BoxShadow(
              color: gold.withOpacity(.13),
              blurRadius: 28,
              spreadRadius: -5,
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: widget.isTv ? 92 : 78,
              height: widget.isTv ? 92 : 78,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const RadialGradient(
                  colors: [Color(0xFF463820), Color(0xFF151D2A)],
                ),
                border: Border.all(color: gold.withOpacity(.72), width: 1.5),
              ),
              child: Icon(
                Icons.downloading_rounded,
                color: gold,
                size: widget.isTv ? 52 : 44,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'جارٍ التحميل',
              style: TextStyle(
                color: gold,
                fontSize: widget.isTv ? 20 : 17,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 14),
            Container(
              width: 58,
              height: 3,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                gradient: LinearGradient(
                  colors: [Colors.transparent, gold, Colors.transparent],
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
    return Stack(
      fit: StackFit.expand,
      children: [
        const AramStadiumBackground(),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xB9070B14), Color(0x8A070B14), Color(0xC9070B14)],
            ),
          ),
        ),
        SafeArea(
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(widget.isTv ? 28 : 14, 12, widget.isTv ? 28 : 14, 10),
                child: Row(
                  children: [
                    for (final day in _LiveHdDay.values)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: ChoiceChip(
                            label: SizedBox(
                              width: double.infinity,
                              child: Text(
                                day.appLabel,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: _selectedDay == day ? AppColors.accentGold : AppColors.textSecondary,
                                  fontSize: widget.isTv ? 16 : 13,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            selected: _selectedDay == day,
                            selectedColor: const Color(0xFF45371F),
                            backgroundColor: const Color(0xD9162030),
                            side: BorderSide(
                              color: _selectedDay == day
                                  ? AppColors.accentGold.withOpacity(.88)
                                  : AppColors.goldHairline.withOpacity(.52),
                              width: _selectedDay == day ? 1.35 : 1,
                            ),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17)),
                            showCheckmark: _selectedDay == day,
                            checkmarkColor: AppColors.accentGold,
                            onSelected: (_) => unawaited(_selectDay(day)),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(widget.isTv ? 30 : 19, 1, widget.isTv ? 30 : 19, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'مباريات ${_selectedDay.appLabel}',
                        style: const TextStyle(color: AppColors.accentGold, fontSize: 12, fontWeight: FontWeight.w800),
                      ),
                    ),
                    Text(
                      '${matches.length} مباراة',
                      style: const TextStyle(color: AppColors.textPrimary, fontSize: 12, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(width: 6),
                    const Icon(Icons.sports_soccer_rounded, color: AppColors.accentGold, size: 16),
                  ],
                ),
              ),
              Expanded(
                child: matches.isEmpty
                    ? (_matchExtractionCompleted
                        ? RefreshIndicator(
                            onRefresh: _refreshList,
                            child: ListView(
                              physics: const AlwaysScrollableScrollPhysics(),
                              children: const [
                                SizedBox(height: 100),
                                Center(
                                  child: Text(
                                    'لا توجد مباريات متاحة حاليًا.',
                                    style: TextStyle(color: AppColors.textSecondary),
                                  ),
                                ),
                              ],
                            ),
                          )
                        : _buildLoadingState())
                    : RefreshIndicator(
                        onRefresh: _refreshList,
                        child: ListView.separated(
                          padding: EdgeInsets.fromLTRB(widget.isTv ? 28 : 13, 5, widget.isTv ? 28 : 13, 28),
                          physics: const AlwaysScrollableScrollPhysics(),
                          itemCount: matches.length,
                          separatorBuilder: (_, __) => SizedBox(height: widget.isTv ? 14 : 10),
                          itemBuilder: (context, index) => _matchCard(matches[index]),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _matchCard(_LiveHdMatch match) {
    final statusColor = switch (match.status) {
      _LiveHdStatus.live => AppColors.accentMint,
      _LiveHdStatus.finished => AppColors.textMuted,
      _LiveHdStatus.upcoming => AppColors.accentGold,
      _LiveHdStatus.unknown => AppColors.textSecondary,
    };
    final firstLogo = match.teamLogoUrls.isNotEmpty ? match.teamLogoUrls[0] : null;
    final secondLogo = match.teamLogoUrls.length > 1 ? match.teamLogoUrls[1] : null;

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(23),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF303443), Color(0xFF172131), Color(0xFF101724)],
        ),
        border: Border.all(color: const Color(0xFFB59A63).withOpacity(.82), width: 1.25),
        boxShadow: [
          BoxShadow(color: Colors.black.withOpacity(.42), blurRadius: 17, offset: const Offset(0, 8)),
          BoxShadow(color: AppColors.accentGold.withOpacity(.11), blurRadius: 17, spreadRadius: -4),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(19),
            border: Border.all(color: Colors.white.withOpacity(.10)),
            gradient: const LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [Color(0xFF1B2637), Color(0xFF101725)],
            ),
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: _openingMatch ? null : () => unawaited(_openMatch(match.pageUri, match.title)),
              child: Padding(
                padding: EdgeInsets.all(widget.isTv ? 17 : 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        _teamLogo(firstLogo),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            match.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textDirection: TextDirection.rtl,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: widget.isTv ? 20 : 16,
                              height: 1.25,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _teamLogo(secondLogo),
                        const SizedBox(width: 9),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                          decoration: BoxDecoration(
                            color: statusColor.withOpacity(.13),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: statusColor.withOpacity(.72)),
                          ),
                          child: Text(
                            match.status.label,
                            style: TextStyle(color: statusColor, fontSize: widget.isTv ? 12 : 10, fontWeight: FontWeight.w900),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: widget.isTv ? 17 : 12),
                    Row(
                      children: [
                        if (match.league != null && match.league!.isNotEmpty)
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                color: const Color(0xFF594A2B).withOpacity(.54),
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: AppColors.accentGold.withOpacity(.43)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.emoji_events_rounded, color: AppColors.accentGold, size: 14),
                                  const SizedBox(width: 5),
                                  Flexible(
                                    child: Text(
                                      match.league!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(color: AppColors.accentGold, fontSize: 11, fontWeight: FontWeight.w700),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        else
                          const Spacer(),
                        const Spacer(),
                        if (match.kickoffText != null) ...[
                          const Icon(Icons.schedule_rounded, size: 15, color: AppColors.textMuted),
                          const SizedBox(width: 5),
                          Text(
                            match.kickoffText!,
                            style: const TextStyle(color: AppColors.textPrimary, fontSize: 13, fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(width: 11),
                        ],
                        Container(
                          width: widget.isTv ? 47 : 40,
                          height: widget.isTv ? 47 : 40,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: const RadialGradient(colors: [Color(0xFFFFE5A0), Color(0xFFC39749), Color(0xFF5D4826)]),
                            border: Border.all(color: const Color(0xFFFFE7B1), width: 1.3),
                            boxShadow: [BoxShadow(color: AppColors.accentGold.withOpacity(.42), blurRadius: 15)],
                          ),
                          child: Icon(Icons.play_arrow_rounded, color: const Color(0xFF171B24), size: widget.isTv ? 30 : 26),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _teamLogo(String? imageUrl) {
    return Container(
      width: widget.isTv ? 46 : 38,
      height: widget.isTv ? 46 : 38,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const RadialGradient(colors: [Color(0xFF4E422B), Color(0xFF151D29)]),
        border: Border.all(color: AppColors.accentGold.withOpacity(.68), width: 1.1),
        boxShadow: [BoxShadow(color: AppColors.accentGold.withOpacity(.12), blurRadius: 9)],
      ),
      child: ClipOval(
        child: imageUrl == null
            ? const Icon(Icons.shield_rounded, color: AppColors.accentGold, size: 23)
            : Image.network(
                imageUrl,
                cacheWidth: imageCacheWidthFor(
                  context,
                  widget.isTv ? 46 : 38,
                ),
                fit: BoxFit.contain,
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, __, ___) => const Icon(Icons.shield_rounded, color: AppColors.accentGold, size: 23),
              ),
      ),
    );
  }

}

/// One opaque route owns both phases. The resolver is replaced in-place by the
/// native player, so navigation never reveals the hidden source WebView.
class _LiveHdMatchSession extends StatefulWidget {
  const _LiveHdMatchSession({
    required this.matchUri,
    required this.matchTitle,
    required this.referrerUri,
    required this.isTv,
  });

  final Uri matchUri;
  final String matchTitle;
  final Uri referrerUri;
  final bool isTv;

  @override
  State<_LiveHdMatchSession> createState() => _LiveHdMatchSessionState();
}

class _LiveHdMatchSessionState extends State<_LiveHdMatchSession> {
  List<MatchPlayerServerOption>? _serverOptions;

  @override
  Widget build(BuildContext context) {
    final options = _serverOptions;
    if (options == null) {
      return _LiveHdPlayerResolver(
        matchUri: widget.matchUri,
        onResolved: (found) {
          if (!mounted || found.isEmpty) return;
          setState(() {
            _serverOptions = List<MatchPlayerServerOption>.unmodifiable(found);
          });
        },
      );
    }
    return MajedSportPlayerScreen(
      playerUri: options.first.uri,
      matchTitle: widget.matchTitle,
      referrerUri: widget.referrerUri,
      isTv: widget.isTv,
      serverOptions: options,
      nativeProviderControls: true,
    );
  }
}

/// Reads LiveHD's player iframe and server tabs while keeping the site page
/// fully covered. A result is handed to the session without popping the route.
class _LiveHdPlayerResolver extends StatefulWidget {
  const _LiveHdPlayerResolver({
    required this.matchUri,
    required this.onResolved,
  });

  final Uri matchUri;
  final ValueChanged<List<MatchPlayerServerOption>> onResolved;

  @override
  State<_LiveHdPlayerResolver> createState() => _LiveHdPlayerResolverState();
}

class _LiveHdPlayerResolverState extends State<_LiveHdPlayerResolver> {
  InAppWebViewController? _controller;
  bool _loading = true;
  bool _searching = false;
  bool _completed = false;
  int _generation = 0;

  static const String _collectPlayerFramesScript = r'''(() => {
    const clean = value => String(value || '').replace(/\s+/g, ' ').trim();
    return JSON.stringify(Array.from(document.querySelectorAll('iframe,object,embed')).map(el => {
      const rect = el.getBoundingClientRect();
      const get = name => el.getAttribute(name) || '';
      const style = getComputedStyle(el);
      return {
        tag: String(el.tagName || '').toLowerCase(),
        src: get('src'),
        dataSrc: get('data-src'),
        lazySrc: get('data-lazy-src'),
        dataUrl: get('data-url'),
        dataEmbed: get('data-embed'),
        dataIframe: get('data-iframe'),
        dataPlayer: get('data-player-url'),
        dataVideo: get('data-video'),
        dataStream: get('data-stream'),
        dataEmbedUrl: get('data-embed-url'),
        resolvedSrc: el.src || '',
        title: get('title'),
        name: get('name'),
        id: String(el.id || ''),
        className: String(el.className || ''),
        width: rect.width || 0,
        height: rect.height || 0,
        visible: rect.width >= 90 && rect.height >= 55 &&
          style.display !== 'none' && style.visibility !== 'hidden',
        parentText: clean(el.parentElement ? el.parentElement.innerText : '').slice(0, 220)
      };
    }));
  })();''';

  static const String _collectServerControlsScript = r'''(() => {
    const clean = value => String(value || '').replace(/\s+/g, ' ').trim();
    const selector = 'button,a,[role="button"],[onclick],[data-server],[data-player],' +
      '[class*="server" i],[id*="server" i],[class*="player-tab" i],[class*="stream-tab" i]';
    const labelOf = el => clean(
      el.innerText || el.textContent ||
      el.getAttribute('aria-label') || el.getAttribute('title')
    ).slice(0, 55);
    const serverLabel = /(?:\bserver\s*\d+|\bstream\s*\d+|سيرفر\s*\d+|بث\s*\d+|مشغل|live\s*fhd)/i;
    const collect = () => {
      const all = Array.from(document.querySelectorAll(selector))
        .filter(el => {
          const label = labelOf(el);
          if (!label || !serverLabel.test(label)) return false;
          const rect = el.getBoundingClientRect();
          const style = getComputedStyle(el);
          return rect.width > 0 && rect.height > 0 &&
            style.display !== 'none' && style.visibility !== 'hidden';
        });
      // Prefer the clickable leaf over a wrapper whose text contains several tabs.
      const leaves = all.filter(el =>
        !all.some(other => other !== el && el.contains(other) &&
          serverLabel.test(labelOf(other)))
      );
      const unique = [];
      const seen = new Set();
      for (const el of leaves) {
        const label = labelOf(el);
        const key = label.toLowerCase();
        if (seen.has(key)) continue;
        seen.add(key);
        unique.push(el);
      }
      return unique;
    };
    window.__aramLiveHdCollectServerControls = collect;
    window.__aramLiveHdClickServer = wanted => {
      const target = collect().find(el => labelOf(el) === clean(wanted));
      if (!target) return false;
      target.click();
      return true;
    };
    return JSON.stringify(collect().map((el, index) => ({
      index: index,
      label: labelOf(el),
      active: /\b(active|selected|current|checked|chosen)\b/i.test(
        String(el.className || '') + ' ' +
        String(el.getAttribute('aria-pressed') || '') + ' ' +
        String(el.getAttribute('aria-selected') || '')
      ) || el.getAttribute('aria-pressed') === 'true' ||
           el.getAttribute('aria-selected') === 'true',
      onclick: el.getAttribute('onclick') || '',
      dataSrc: el.getAttribute('data-src') || '',
      dataPlayer: el.getAttribute('data-player') || '',
      href: el.getAttribute('href') || ''
    })));
  })();''';

  static final RegExp _playerMarker = RegExp(
    r'(?:^|[\W_-])(player|embed|stream|video|watch|broadcast|hls|live)(?:$|[\W_-])',
    caseSensitive: false,
  );
  static final RegExp _adMarker = RegExp(
    r'(?:doubleclick|googlesyndication|googleadservices|adserver|popunder|'
    r'popcash|propeller|onclick|telegram|casino|betting|sponsor|tracker|'
    r'analytics|banner-ad|advertisement)',
    caseSensitive: false,
  );
  static final RegExp _mediaFile = RegExp(
    r'\.(?:m3u8?|mpd|mp4|m4v|m4s|ts|aac|mp3|webm|flv|jpg|jpeg|png|gif)$',
    caseSensitive: false,
  );

  List<dynamic> _decodeRows(dynamic raw) {
    if (raw is List) return raw;
    if (raw is! String || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      return decoded is List ? decoded : const [];
    } catch (_) {
      return const [];
    }
  }

  Uri? _selectPlayerUri(dynamic raw) {
    final rows = _decodeRows(raw);
    final candidates = <({Uri uri, int score})>[];

    for (final item in rows) {
      if (item is! Map) continue;
      final row = Map<String, dynamic>.from(
        item.map((key, value) => MapEntry('$key', value)),
      );
      final tag = '${row['tag'] ?? ''}'.toLowerCase();
      if (tag != 'iframe' && tag != 'object' && tag != 'embed') continue;

      final descriptor = [
        row['title'], row['name'], row['id'], row['className'], row['parentText'],
      ].map((value) => '$value').join(' ').toLowerCase();

      final sourceValues = <String>[
        '${row['dataSrc'] ?? ''}',
        '${row['lazySrc'] ?? ''}',
        '${row['dataEmbed'] ?? ''}',
        '${row['dataIframe'] ?? ''}',
        '${row['dataPlayer'] ?? ''}',
        '${row['dataVideo'] ?? ''}',
        '${row['dataStream'] ?? ''}',
        '${row['dataEmbedUrl'] ?? ''}',
        '${row['dataUrl'] ?? ''}',
        '${row['resolvedSrc'] ?? ''}',
        '${row['src'] ?? ''}',
      ];
      final seenForElement = <String>{};

      for (var sourceIndex = 0; sourceIndex < sourceValues.length; sourceIndex++) {
        final source = sourceValues[sourceIndex].trim();
        if (source.isEmpty || source == 'about:blank' ||
            source.startsWith('javascript:') || !seenForElement.add(source)) {
          continue;
        }

        Uri uri;
        try {
          uri = widget.matchUri.resolve(source);
        } catch (_) {
          continue;
        }
        if ((uri.scheme != 'https' && uri.scheme != 'http') ||
            uri.host.isEmpty || _mediaFile.hasMatch(uri.path)) {
          continue;
        }
        if (uri.toString() == widget.matchUri.toString()) continue;

        final locationText = '${uri.host} ${uri.path} $descriptor'.toLowerCase();
        final hasPlayerMarker = _playerMarker.hasMatch(locationText);
        if (_adMarker.hasMatch(locationText) && !hasPlayerMarker) continue;

        final sameHost = uri.host.toLowerCase() == widget.matchUri.host.toLowerCase();
        final frameWidth = row['width'] is num ? row['width'] as num : 0;
        final frameHeight = row['height'] is num ? row['height'] as num : 0;
        final largeVisibleFrame = row['visible'] == true &&
            frameWidth >= 240 && frameHeight >= 120;
        // Do not reject a real, large same-site player iframe merely because
        // its URL is generic (for example /watch/123 or /view?id=...).
        if (sameHost && !hasPlayerMarker && !largeVisibleFrame) continue;

        var score = tag == 'iframe' ? 100 : 25;
        if (sourceIndex < 2) score += 6;
        if (hasPlayerMarker) score += 45;
        if (_playerMarker.hasMatch(descriptor)) score += 18;
        if (row['visible'] == true) score += 42;
        if (sameHost) score -= 12;
        if (!sameHost) score += 8;
        if (row['visible'] == false) score -= 55;
        if (row['width'] is num && (row['width'] as num) >= 280) score += 8;
        if (row['height'] is num && (row['height'] as num) >= 150) score += 8;
        if (sourceIndex == sourceValues.length - 1) score += 30;

        candidates.add((uri: uri, score: score));
      }
    }

    if (candidates.isEmpty) return null;
    candidates.sort((a, b) => b.score.compareTo(a.score));
    final best = candidates.first;
    return best.score >= 105 ? best.uri : null;
  }

  Future<List<MatchPlayerServerOption>> _discoverServerOptions(
    InAppWebViewController controller,
    Uri initialPlayerUri,
  ) async {
    List<dynamic> controls = const [];
    try {
      controls = _decodeRows(await controller.evaluateJavascript(
        source: _collectServerControlsScript,
      ));
    } catch (_) {}

    final validControls = <Map<String, dynamic>>[];
    for (final item in controls) {
      if (item is Map) {
        validControls.add(Map<String, dynamic>.from(
          item.map((key, value) => MapEntry('$key', value)),
        ));
      }
    }

    final activeIndex = validControls.indexWhere((control) => control['active'] == true);
    final initialControlIndex = activeIndex >= 0 ? activeIndex : 0;
    final initialLabel = validControls.isEmpty
        ? 'المصدر الأول'
        : '${validControls[initialControlIndex]['label'] ?? ''}'.trim();
    final options = <MatchPlayerServerOption>[
      MatchPlayerServerOption(
        label: initialLabel.isEmpty ? 'المصدر الأول' : initialLabel,
        uri: initialPlayerUri,
      ),
    ];
    final seenUris = <String>{initialPlayerUri.toString()};
    final maxControls = validControls.length > 5 ? 5 : validControls.length;

    // Probe at most five server tabs while the page is covered and autoplay is
    // blocked. This only discovers each tab's iframe address; playback stays manual.
    for (var index = 0; index < maxControls; index++) {
      if (!mounted || _completed) break;
      if (index == initialControlIndex) continue;
      final control = validControls[index];
      final label = '${control['label'] ?? ''}'.trim();
      if (label.isEmpty) continue;

      try {
        final clickResult = await controller.evaluateJavascript(
          source: 'window.__aramLiveHdClickServer(${jsonEncode(label)});',
        );
        if (clickResult == false) continue;
        await Future<void>.delayed(const Duration(milliseconds: 420));
        final frames = await controller.evaluateJavascript(
          source: _collectPlayerFramesScript,
        );
        final uri = _selectPlayerUri(frames);
        if (uri == null || !seenUris.add(uri.toString())) continue;
        options.add(MatchPlayerServerOption(label: label, uri: uri));
      } catch (_) {
        // A server that does not expose a separate iframe is omitted.
      }
    }

    // Restore the tab that was active when the user selected the match.
    if (validControls.isNotEmpty && mounted && !_completed) {
      final label = '${validControls[initialControlIndex]['label'] ?? ''}'.trim();
      if (label.isNotEmpty) {
        try {
          await controller.evaluateJavascript(
            source: 'window.__aramLiveHdClickServer(${jsonEncode(label)});',
          );
          await Future<void>.delayed(const Duration(milliseconds: 220));
        } catch (_) {}
      }
    }
    return options;
  }

  Future<void> _scanForPlayer() async {
    if (!mounted || _completed || _searching) return;
    _searching = true;
    final generation = ++_generation;
    await Future<void>.delayed(const Duration(milliseconds: 350));

    for (var attempt = 0; attempt < 28; attempt++) {
      if (!mounted || _completed || generation != _generation) return;
      final controller = _controller;
      if (controller == null) break;

      try {
        final dynamic raw = await controller.evaluateJavascript(
          source: _collectPlayerFramesScript,
        );
        final initialPlayerUri = _selectPlayerUri(raw);
        if (initialPlayerUri != null) {
          final options = await _discoverServerOptions(controller, initialPlayerUri);
          if (!mounted || _completed || generation != _generation) return;
          if (options.isNotEmpty) {
            _completed = true;
            widget.onResolved(List<MatchPlayerServerOption>.unmodifiable(options));
            return;
          }
        }
      } catch (_) {
        // The website may create or replace its player iframe after page load.
      }

      if (attempt < 27) {
        await Future<void>.delayed(const Duration(milliseconds: 450));
      }
    }

    if (!mounted || _completed || generation != _generation) return;
    setState(() {
      _loading = false;
    });
    _searching = false;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundDeep,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // This WebView exists only as a source resolver, never as the player UI.
          InAppWebView(
            initialUrlRequest: URLRequest(
              url: WebUri(widget.matchUri.toString()),
              headers: const {'Referer': 'https://livehd.media/'},
            ),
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
            ),
            onWebViewCreated: (controller) => _controller = controller,
            onLoadStart: (controller, url) {
              if (!mounted) return;
              setState(() {
                _loading = true;
              });
            },
            onLoadStop: (controller, url) {
              if (mounted) unawaited(_scanForPlayer());
            },
            onReceivedError: (controller, request, error) {
              if (request.isForMainFrame != true || !mounted || _completed) return;
              setState(() {
                _loading = false;
              });
            },
            shouldOverrideUrlLoading: (controller, action) async {
              final uri = action.request.url;
              if (uri == null ||
                  (uri.scheme != 'https' && uri.scheme != 'http')) {
                return NavigationActionPolicy.CANCEL;
              }
              // Iframes must be allowed to load so their current URLs can be read.
              if (!action.isForMainFrame) return NavigationActionPolicy.ALLOW;
              final host = uri.host.toLowerCase();
              final sameSite = host == 'livehd.media' || host.endsWith('.livehd.media');
              return sameSite
                  ? NavigationActionPolicy.ALLOW
                  : NavigationActionPolicy.CANCEL;
            },
            onCreateWindow: (controller, action) async => false,
          ),
          ColoredBox(
            color: AppColors.backgroundDeep,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _loading
                          ? 'جارٍ تجهيز مشغل المباراة'
                          : 'المباراة غير متاحة حاليًا',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),

                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
