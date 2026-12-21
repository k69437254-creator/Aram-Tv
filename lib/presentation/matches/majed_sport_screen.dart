import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/image_cache_sizing.dart';
import '../../services/sports/majed_sport_service.dart';
import 'aram_stadium_background.dart';
import 'majed_sport_player_screen.dart';

class MajedSportScreen extends StatefulWidget {
  const MajedSportScreen({
    super.key,
    this.isTv = false,
    this.service,
  });

  final bool isTv;
  final MajedSportService? service;

  @override
  State<MajedSportScreen> createState() => _MajedSportScreenState();
}

class _MajedSportScreenState extends State<MajedSportScreen>
    with WidgetsBindingObserver {
  late final MajedSportService _service;
  Timer? _refreshTimer;
  MajedSportDay _selectedDay = MajedSportDay.today;
  MajedSportFeed? _feed;
  bool _loading = true;
  String? _error;
  String? _openingMatchId;

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? MajedSportService();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_loadMatches());
    _refreshTimer = Timer.periodic(MajedSportService.refreshInterval, (_) {
      // No network/rebuild work while the app is in the background;
      // didChangeAppLifecycleState refreshes on resume.
      if (_openingMatchId == null &&
          WidgetsBinding.instance.lifecycleState ==
              AppLifecycleState.resumed) {
        unawaited(_loadMatches(refresh: true, silent: true));
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_loadMatches(refresh: true, silent: true));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _refreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadMatches({bool refresh = false, bool silent = false}) async {
    if (!mounted) return;
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      final feed = await _service.loadMatches(
        _selectedDay,
        forceRefresh: refresh,
      );
      if (!mounted) return;
      setState(() {
        _feed = feed;
        _loading = false;
        _error = feed.warning;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'تعذّر تحميل المباريات. تحقق من الإنترنت وحاول التحديث.';
      });
    }
  }

  void _selectDay(MajedSportDay day) {
    if (_selectedDay == day) return;
    setState(() {
      _selectedDay = day;
      _feed = null;
      _error = null;
    });
    unawaited(_loadMatches());
  }

  Future<void> _openMatch(MajedSportMatch match) async {
    if (_openingMatchId != null) return;
    setState(() => _openingMatchId = match.id);
    try {
      await Navigator.of(context).push<void>(
        PageRouteBuilder<void>(
          opaque: true,
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
          pageBuilder: (_, __, ___) => _MajedSportMatchSession(
            match: match,
            service: _service,
            isTv: widget.isTv,
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _openingMatchId = null);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  void _openHome() {
    if (_selectedDay != MajedSportDay.today) {
      setState(() {
        _selectedDay = MajedSportDay.today;
        _feed = null;
        _error = null;
      });
    }
    unawaited(_loadMatches(refresh: true));
  }

  @override
  Widget build(BuildContext context) {
    final feed = _feed;
    return Scaffold(
      backgroundColor: AppColors.backgroundDeep,
      appBar: widget.isTv
          ? null
          : AppBar(
              backgroundColor: const Color(0xEE0B111C),
              elevation: 0,
              automaticallyImplyLeading: false,
              centerTitle: true,
              title: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.shield_moon_rounded,
                    color: AppColors.accentGold,
                    size: 23,
                  ),
                  const SizedBox(width: 7),
                  const Text(
                    'قنوات آرام',
                    style: TextStyle(
                      color: AppColors.accentGold,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
              actions: [
                IconButton(
                  tooltip: 'قائمة المباريات',
                  onPressed: _openHome,
                  icon: const Icon(Icons.home_rounded),
                ),
              ],
            ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          const Positioned.fill(child: AramStadiumBackground()),
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xB9070B14),
                    Color(0x8A070B14),
                    Color(0xC9070B14),
                  ],
                ),
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                if (widget.isTv) _tvHeader(),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    widget.isTv ? 28 : 14,
                    12,
                    widget.isTv ? 28 : 14,
                    10,
                  ),
                  child: Row(
                    children: [
                      for (final day in MajedSportDay.values)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: ChoiceChip(
                              label: SizedBox(
                                width: double.infinity,
                                child: Text(
                                  day.label,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: _selectedDay == day
                                        ? AppColors.accentGold
                                        : AppColors.textSecondary,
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
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(17),
                              ),
                              showCheckmark: _selectedDay == day,
                              checkmarkColor: AppColors.accentGold,
                              onSelected: (_) => _selectDay(day),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    widget.isTv ? 30 : 19,
                    1,
                    widget.isTv ? 30 : 19,
                    10,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'مباريات ${_selectedDay.label}',
                          textAlign: TextAlign.end,
                          style: const TextStyle(
                            color: AppColors.accentGold,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Text(
                        '${feed?.matches.length ?? 0} مباراة',
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(width: 6),
                      const Icon(
                        Icons.sports_soccer_rounded,
                        color: AppColors.accentGold,
                        size: 16,
                      ),
                    ],
                  ),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                    child: _warningBanner(_error!),
                  ),
                Expanded(child: _buildMatches(feed)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _tvHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(30, 22, 30, 8),
      child: Row(
        children: [
          const Spacer(),
          const Icon(
            Icons.shield_moon_rounded,
            color: AppColors.accentGold,
            size: 27,
          ),
          const SizedBox(width: 8),
          const Text(
            'قنوات آرام',
            style: TextStyle(
              color: AppColors.accentGold,
              fontSize: 25,
              fontWeight: FontWeight.w900,
            ),
          ),
          const Spacer(),
          IconButton(
            tooltip: 'قائمة المباريات',
            onPressed: _openHome,
            icon: const Icon(Icons.home_rounded, size: 28),
          ),
        ],
      ),
    );
  }

  Widget _buildMatches(MajedSportFeed? feed) {
    if (feed == null && _loading) return _buildLoadingState();
    if (feed == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.cloud_off_rounded,
                size: 42,
                color: AppColors.textMuted,
              ),
              const SizedBox(height: 12),
              const Text(
                'لم نتمكن من تحميل قنوات آرام.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textPrimary),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => unawaited(_loadMatches(refresh: true)),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('إعادة المحاولة'),
              ),
            ],
          ),
        ),
      );
    }
    if (feed.matches.isEmpty) {
      return RefreshIndicator(
        onRefresh: () => _loadMatches(refresh: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: const [
            SizedBox(height: 100),
            Center(
              child: Text(
                'لا توجد مباريات في هذا القسم حالياً.',
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => _loadMatches(refresh: true),
      child: ListView.separated(
        padding: EdgeInsets.fromLTRB(
          widget.isTv ? 28 : 13,
          5,
          widget.isTv ? 28 : 13,
          28,
        ),
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: feed.matches.length,
        separatorBuilder: (_, __) => SizedBox(height: widget.isTv ? 14 : 10),
        itemBuilder: (context, index) => _matchCard(feed.matches[index]),
      ),
    );
  }

  Widget _buildLoadingState() {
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
          border: Border.all(
            color: AppColors.accentGold.withOpacity(.45),
            width: 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: AppColors.accentGold.withOpacity(.13),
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
                border: Border.all(
                  color: AppColors.accentGold.withOpacity(.72),
                  width: 1.5,
                ),
              ),
              child: Icon(
                Icons.downloading_rounded,
                color: AppColors.accentGold,
                size: widget.isTv ? 52 : 44,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'جارٍ التحميل',
              style: TextStyle(
                color: AppColors.accentGold,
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
                gradient: const LinearGradient(
                  colors: [Colors.transparent, AppColors.accentGold, Colors.transparent],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _matchCard(MajedSportMatch match) {
    final isOpening = _openingMatchId == match.id;
    final statusColor = switch (match.status) {
      MajedSportMatchStatus.live => AppColors.accentMint,
      MajedSportMatchStatus.finished => AppColors.textMuted,
      MajedSportMatchStatus.upcoming => AppColors.accentGold,
    };
    final firstLogo = match.teamLogoUrls.isNotEmpty
        ? match.teamLogoUrls[0]
        : null;
    final secondLogo = match.teamLogoUrls.length > 1
        ? match.teamLogoUrls[1]
        : null;

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(23),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF303443), Color(0xFF172131), Color(0xFF101724)],
        ),
        border: Border.all(
          color: const Color(0xFFB59A63).withOpacity(.82),
          width: 1.25,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(.42),
            blurRadius: 17,
            offset: const Offset(0, 8),
          ),
          BoxShadow(
            color: AppColors.accentGold.withOpacity(.11),
            blurRadius: 17,
            spreadRadius: -4,
          ),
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
              onTap: isOpening ? null : () => _openMatch(match),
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
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: statusColor.withOpacity(.13),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: statusColor.withOpacity(.72)),
                          ),
                          child: Text(
                            match.statusLabel,
                            style: TextStyle(
                              color: statusColor,
                              fontSize: widget.isTv ? 12 : 10,
                              fontWeight: FontWeight.w900,
                            ),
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
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF594A2B).withOpacity(.54),
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: AppColors.accentGold.withOpacity(.43),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.emoji_events_rounded,
                                    color: AppColors.accentGold,
                                    size: 14,
                                  ),
                                  const SizedBox(width: 5),
                                  Flexible(
                                    child: Text(
                                      match.league!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: AppColors.accentGold,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                      ),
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
                          const Icon(
                            Icons.schedule_rounded,
                            size: 15,
                            color: AppColors.textMuted,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            match.kickoffText!,
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: 11),
                        ],
                        Container(
                          width: widget.isTv ? 47 : 40,
                          height: widget.isTv ? 47 : 40,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: const RadialGradient(
                              colors: [
                                Color(0xFFFFE5A0),
                                Color(0xFFC39749),
                                Color(0xFF5D4826),
                              ],
                            ),
                            border: Border.all(
                              color: const Color(0xFFFFE7B1),
                              width: 1.3,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: AppColors.accentGold.withOpacity(.42),
                                blurRadius: 15,
                              ),
                            ],
                          ),
                          child: isOpening
                              ? const Padding(
                                  padding: EdgeInsets.all(11),
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    valueColor: AlwaysStoppedAnimation<Color>(
                                      Color(0xFF171B24),
                                    ),
                                  ),
                                )
                              : Icon(
                                  Icons.play_arrow_rounded,
                                  color: const Color(0xFF171B24),
                                  size: widget.isTv ? 30 : 26,
                                ),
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
        gradient: const RadialGradient(
          colors: [Color(0xFF4E422B), Color(0xFF151D29)],
        ),
        border: Border.all(
          color: AppColors.accentGold.withOpacity(.68),
          width: 1.1,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.accentGold.withOpacity(.12),
            blurRadius: 9,
          ),
        ],
      ),
      child: ClipOval(
        child: imageUrl == null
            ? const Icon(
                Icons.shield_rounded,
                color: AppColors.accentGold,
                size: 23,
              )
            : Image.network(
                imageUrl,
                cacheWidth: imageCacheWidthFor(
                  context,
                  widget.isTv ? 46 : 38,
                ),
                fit: BoxFit.contain,
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, __, ___) => const Icon(
                  Icons.shield_rounded,
                  color: AppColors.accentGold,
                  size: 23,
                ),
              ),
      ),
    );
  }

  Widget _warningBanner(String message) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xD9162030),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: AppColors.accentGold.withOpacity(.35),
        ),
      ),
      child: Text(
        message,
        style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
      ),
    );
  }
}


/// Keeps the source page covered while resolving its real player URL.
/// The match page is never used as the playback URL or shown to the viewer.
class _MajedSportMatchSession extends StatefulWidget {
  const _MajedSportMatchSession({
    required this.match,
    required this.service,
    required this.isTv,
  });

  final MajedSportMatch match;
  final MajedSportService service;
  final bool isTv;

  @override
  State<_MajedSportMatchSession> createState() =>
      _MajedSportMatchSessionState();
}

class _MajedSportMatchSessionState extends State<_MajedSportMatchSession> {
  MajedSportPlayerSource? _playerSource;
  bool _useBrowserResolver = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_resolveStaticPlayer());
  }

  Future<void> _resolveStaticPlayer() async {
    try {
      final source = await widget.service.loadPlayerSource(widget.match);
      if (!mounted) return;
      setState(() => _playerSource = source);
    } catch (_) {
      if (!mounted) return;
      setState(() => _useBrowserResolver = true);
    }
  }

  void _onPlayerResolved(MajedSportPlayerSource source) {
    if (!mounted) return;
    setState(() {
      _playerSource = source;
      _failed = false;
    });
  }

  void _onPlayerResolutionFailed() {
    if (!mounted) return;
    setState(() {
      _useBrowserResolver = false;
      _failed = true;
    });
  }

  Widget _statusScreen(String message) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Center(
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final source = _playerSource;
    if (source != null) {
      return MajedSportPlayerScreen(
        playerUri: source.playerUri,
        matchTitle: widget.match.title,
        referrerUri: source.referrerUri,
        isTv: widget.isTv,
        autoStartPlayback: true,
      );
    }
    if (_failed) return _statusScreen('المباراة غير متاحة حاليًا');
    if (_useBrowserResolver) {
      return _MajedSportPlayerResolver(
        matchUri: widget.match.pageUri,
        service: widget.service,
        onResolved: _onPlayerResolved,
        onFailed: _onPlayerResolutionFailed,
      );
    }
    return _statusScreen('جارٍ تجهيز مشغل المباراة');
  }
}

/// The WebView below is a resolver only. An opaque black layer covers it
/// until a validated provider/player URL has been extracted.
class _MajedSportPlayerResolver extends StatefulWidget {
  const _MajedSportPlayerResolver({
    required this.matchUri,
    required this.service,
    required this.onResolved,
    required this.onFailed,
  });

  final Uri matchUri;
  final MajedSportService service;
  final ValueChanged<MajedSportPlayerSource> onResolved;
  final VoidCallback onFailed;

  @override
  State<_MajedSportPlayerResolver> createState() =>
      _MajedSportPlayerResolverState();
}

class _MajedSportPlayerResolverState
    extends State<_MajedSportPlayerResolver> {
  InAppWebViewController? _controller;
  bool _completed = false;
  bool _searching = false;
  int _generation = 0;

  static const String _collectFramesScript =
      r'(() => Array.from(document.querySelectorAll("iframe,object,embed")).map(element => element.outerHTML || "").filter(Boolean).join("\n"))();';

  void _resolve(Uri playerUri, Uri referrerUri) {
    if (!mounted || _completed) return;
    _completed = true;
    widget.onResolved(
      MajedSportPlayerSource(
        playerUri: playerUri,
        referrerUri: referrerUri,
      ),
    );
  }

  void _fail() {
    if (!mounted || _completed) return;
    _completed = true;
    widget.onFailed();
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
        final currentUrl = await controller.getUrl();
        final currentUri = Uri.tryParse(
              currentUrl?.toString() ?? '',
            ) ??
            widget.matchUri;

        // Some providers replace the match page with a player page.
        if (!widget.service.isKnownSourceUri(currentUri) &&
            MajedSportService.isPlayerPageUri(currentUri)) {
          _resolve(currentUri, widget.matchUri);
          return;
        }

        final dynamic rawFrames = await controller.evaluateJavascript(
          source: _collectFramesScript,
        );
        final framesHtml = rawFrames is String ? rawFrames : '';
        if (framesHtml.trim().isNotEmpty) {
          try {
            final playerUri = MajedSportService.parsePlayerUri(
              framesHtml,
              baseUri: currentUri,
            );
            _resolve(playerUri, currentUri);
            return;
          } on FormatException {
            // The provider may append its iframe after its scripts run.
          }
        }
      } catch (_) {
        // Keep checking while the page creates or replaces its player element.
      }

      if (attempt < 27) {
        await Future<void>.delayed(const Duration(milliseconds: 450));
      }
    }

    if (!mounted || _completed || generation != _generation) return;
    _fail();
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
              url: WebUri(widget.matchUri.toString()),
              headers: <String, String>{
                'Referer': 'https://majedsport.lol/',
              },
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
              transparentBackground: false,
            ),
            onWebViewCreated: (controller) => _controller = controller,
            onLoadStart: (controller, url) {
              _generation++;
              _searching = false;
            },
            onLoadStop: (controller, url) {
              if (mounted) unawaited(_scanForPlayer());
            },
            onReceivedError: (controller, request, error) {
              if (request.isForMainFrame != true || !mounted || _completed) {
                return;
              }
              _fail();
            },
            shouldOverrideUrlLoading: (controller, action) async {
              final uri = action.request.url;
              if (uri == null || uri.scheme.toLowerCase() != 'https') {
                return NavigationActionPolicy.CANCEL;
              }
              if (!action.isForMainFrame) {
                return MajedSportService.isSafePlayerUri(uri)
                    ? NavigationActionPolicy.ALLOW
                    : NavigationActionPolicy.CANCEL;
              }
              final isSourcePage = widget.service.isKnownSourceUri(uri);
              return isSourcePage || MajedSportService.isPlayerPageUri(uri)
                  ? NavigationActionPolicy.ALLOW
                  : NavigationActionPolicy.CANCEL;
            },
            onCreateWindow: (controller, action) async => false,
          ),
          const ColoredBox(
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
        ],
      ),
    );
  }
}
