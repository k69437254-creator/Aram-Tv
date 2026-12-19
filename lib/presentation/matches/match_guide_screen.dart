import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/golden_design.dart';
import '../../services/sports/tvevents_match_service.dart';

class MatchGuideScreen extends StatefulWidget {
  const MatchGuideScreen({super.key, this.isTv = false, this.isActive = true});

  final bool isTv;
  final bool isActive;

  @override
  State<MatchGuideScreen> createState() => _MatchGuideScreenState();
}

class _MatchGuideScreenState extends State<MatchGuideScreen>
    with WidgetsBindingObserver {
  final TvEventsMatchService _service = TvEventsMatchService();
  final TextEditingController _searchController = TextEditingController();

  TvEventsFeed? _feed;
  DateTime _selectedDay = DateTime.now();
  bool _loading = true;
  bool _requestInFlight = false;
  bool _pendingReload = false;
  String? _error;
  String _statusFilter = 'all';
  String? _selectedLeagueKey;
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.isActive) _activate();
  }

  @override
  void didUpdateWidget(covariant MatchGuideScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isActive && widget.isActive) {
      _activate();
    } else if (oldWidget.isActive && !widget.isActive) {
      _deactivate();
    }
  }

  void _activate() {
    _startAutoRefresh();
    if (_feed == null) {
      unawaited(_loadMatches());
    } else {
      unawaited(_loadMatches(refresh: true, silent: true));
    }
  }

  void _startAutoRefresh() {
    _refreshTimer?.cancel();
    if (!widget.isActive) return;
    _refreshTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted && widget.isActive) {
        unawaited(_loadMatches(refresh: true, silent: true));
      }
    });
  }

  void _deactivate() {
    _pendingReload = false;
    _refreshTimer?.cancel();
    _refreshTimer = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!widget.isActive) return;
    if (state == AppLifecycleState.resumed) {
      _startAutoRefresh();
      unawaited(_loadMatches(refresh: true, silent: true));
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _deactivate();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _deactivate();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadMatches({bool refresh = false, bool silent = false}) async {
    if (!mounted) return;
    if (_requestInFlight) {
      _pendingReload = true;
      return;
    }
    _requestInFlight = true;
    final requestedDay = _selectedDay;
    if (!silent) {
      setState(() {
        _loading = true;
        if (_feed == null) _error = null;
      });
    }
    try {
      final loaded = await _service.load(refresh: refresh, day: requestedDay);
      if (!mounted || !_sameCalendarDay(requestedDay, _selectedDay)) return;
      setState(() {
        _feed = loaded;
        _loading = false;
        // Provider cache/rate-limit notes are intentionally not shown in the UI.
        _error = null;
      });
    } catch (_) {
      if (!mounted || !_sameCalendarDay(requestedDay, _selectedDay)) return;
      setState(() {
        _loading = false;
        _error = 'تعذّر تحميل المباريات. تحقق من اتصال الإنترنت وحاول مجدداً.';
      });
    } finally {
      _requestInFlight = false;
      if (_pendingReload && mounted && widget.isActive) {
        _pendingReload = false;
        unawaited(_loadMatches(refresh: true, silent: true));
      }
    }
  }

  Future<void> _chooseDate() async {
    final now = DateTime.now();
    final first = DateTime(
      now.year,
      now.month,
      now.day,
    ).subtract(const Duration(days: 30));
    final last = DateTime(
      now.year,
      now.month,
      now.day,
    ).add(const Duration(days: 14));
    final selected = await showDatePicker(
      context: context,
      initialDate: _selectedDay,
      firstDate: first,
      lastDate: last,
      helpText: 'اختر تاريخ المباريات',
      cancelText: 'إلغاء',
      confirmText: 'عرض المباريات',
    );
    if (selected == null || !mounted) return;
    setState(() {
      _selectedDay = DateTime(selected.year, selected.month, selected.day);
      _feed = null;
      _error = null;
      _loading = true;
    });
    await _loadMatches(refresh: true);
  }

  List<TvEventsMatch> _filteredMatches(TvEventsFeed? feed) {
    if (feed == null) return const <TvEventsMatch>[];
    final query = TvEventsTeamNames.normalizeSearch(_searchController.text);
    return feed.matches.where((match) {
      final leagueKey = TvEventsCompetitionFilter.majorLeagueKey(match.league);
      if (leagueKey == null) return false;
      if (_selectedLeagueKey != null && leagueKey != _selectedLeagueKey) {
        return false;
      }
      if (_statusFilter != 'all' && match.status != _statusFilter) return false;
      if (query.isEmpty) return true;
      final searchable = <String>[
        match.homeTeam,
        ...TvEventsTeamNames.searchTerms(match.homeTeam),
        match.awayTeam,
        ...TvEventsTeamNames.searchTerms(match.awayTeam),
        match.league,
        TvEventsCompetitionFilter.arabicLabel(match.league),
      ].map(TvEventsTeamNames.normalizeSearch).join(' ');
      return searchable.contains(query);
    }).toList();
  }

  int _leagueCount(TvEventsFeed feed, String leagueKey) {
    return feed.matches.where((match) {
      return TvEventsCompetitionFilter.majorLeagueKey(match.league) ==
              leagueKey &&
          (_statusFilter == 'all' || match.status == _statusFilter);
    }).length;
  }

  Future<void> _openSearch() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: Golden.panel,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: BorderSide(color: Golden.goldDeep.withOpacity(0.6)),
          ),
          title: GoldenText('بحث المباريات', style: Golden.title(17)),
          content: TextField(
            controller: _searchController,
            autofocus: true,
            onChanged: (_) => setState(() {}),
            textDirection: TextDirection.rtl,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => Navigator.of(dialogContext).pop(),
            style: const TextStyle(
              color: Golden.text,
              fontWeight: FontWeight.w600,
            ),
            decoration: InputDecoration(
              hintText: 'ابحث عن فريق أو نادٍ...',
              hintStyle: const TextStyle(color: Golden.faint),
              prefixIcon: const Icon(
                Icons.search_rounded,
                color: Golden.gold,
              ),
              filled: true,
              fillColor: Golden.bg,
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide(
                  color: Golden.goldDeep.withOpacity(0.55),
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(color: Golden.gold, width: 1.4),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                _searchController.clear();
                setState(() {});
                Navigator.of(dialogContext).pop();
              },
              child: const Text(
                'مسح',
                style: TextStyle(color: Golden.muted),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text(
                'عرض النتائج',
                style: TextStyle(
                  color: Golden.goldLight,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ],
        );
      },
    );
    if (mounted) setState(() {});
  }

  void _goToday() {
    final today = DateTime.now();
    setState(() {
      _selectedDay = DateTime(today.year, today.month, today.day);
      _feed = null;
      _loading = true;
      _error = null;
    });
    unawaited(_loadMatches(refresh: true));
  }

  @override
  Widget build(BuildContext context) {
    final feed = _feed;
    final matches = _filteredMatches(feed);
    final isSearching = _searchController.text.trim().isNotEmpty;

    return Scaffold(
      backgroundColor: Golden.bg,
      body: GoldenBackground(
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _header(),
              _toolbar(),
              _statusSelector(),
              if (_error != null) _errorBanner(_error!),
              if (feed != null) _feedSummary(matches.length),
              Expanded(
                child: _buildResults(feed, matches, isSearching: isSearching),
              ),
            ],
          ),
        ),
      ),
    );
  }

  double get _horizontal => widget.isTv ? 30.0 : 16.0;

  Widget _header() {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        _horizontal,
        widget.isTv ? 22 : 14,
        _horizontal,
        10,
      ),
      child: GoldenHeader(
        icon: Icons.sports_soccer_rounded,
        title: 'جدول المباريات',
        subtitle: 'أبرز 7 دوريات • مواعيد ونتائج',
        actions: [
          GoldenIconButton(
            icon: Icons.refresh_rounded,
            tooltip: 'تحديث المباريات',
            onTap:
                _loading ? null : () => unawaited(_loadMatches(refresh: true)),
          ),
        ],
      ),
    );
  }

  /// Search and date as professional golden icon buttons, not large bars.
  Widget _toolbar() {
    final query = _searchController.text.trim();
    return Padding(
      padding: EdgeInsets.fromLTRB(_horizontal, 2, _horizontal, 10),
      child: Row(
        children: [
          _searchBar(),
          const SizedBox(width: 9),
          _dateSelector(),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _dateLabel(_selectedDay),
                  style: const TextStyle(
                    color: Golden.goldLight,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w900,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  query.isEmpty ? 'اختر دورياً أو ابحث عن فريق' : 'بحث: $query',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Golden.subtitle(10.5),
                ),
              ],
            ),
          ),
          if (query.isNotEmpty)
            GoldenIconButton(
              icon: Icons.close_rounded,
              tooltip: 'مسح البحث',
              size: 38,
              onTap: () {
                _searchController.clear();
                setState(() {});
              },
            ),
          const SizedBox(width: 9),
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: _goToday,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
              decoration: BoxDecoration(
                gradient: Golden.panelGradient,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Golden.goldDeep.withOpacity(0.55)),
              ),
              child: const Text(
                'اليوم',
                style: TextStyle(
                  color: Golden.goldLight,
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _searchBar() {
    return GoldenIconButton(
      icon: Icons.search_rounded,
      tooltip: 'بحث عن فريق أو نادٍ',
      showDot: _searchController.text.trim().isNotEmpty,
      onTap: () => unawaited(_openSearch()),
    );
  }

  Widget _dateSelector() {
    return GoldenIconButton(
      icon: Icons.calendar_month_rounded,
      tooltip: 'التاريخ: ${_dateLabel(_selectedDay)}',
      onTap: () => unawaited(_chooseDate()),
    );
  }

  Widget _statusSelector() {
    const options = <(String, String)>[
      ('all', 'الكل'),
      ('live', 'مباشرة'),
      ('prematch', 'قادمة'),
      ('finished', 'انتهت'),
    ];
    return Padding(
      padding: EdgeInsets.fromLTRB(_horizontal, 0, _horizontal, 9),
      child: Row(
        children: [
          for (var index = 0; index < options.length; index++) ...[
            if (index > 0) const SizedBox(width: 7),
            Expanded(child: _statusChip(options[index].$1, options[index].$2)),
          ],
        ],
      ),
    );
  }

  Widget _statusChip(String value, String label) {
    final selected = _statusFilter == value;
    return InkWell(
      borderRadius: BorderRadius.circular(15),
      onTap: () => setState(() => _statusFilter = value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        padding: EdgeInsets.symmetric(vertical: widget.isTv ? 12 : 10),
        decoration: BoxDecoration(
          gradient: selected ? Golden.goldGradient : Golden.panelGradient,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(
            color: selected
                ? const Color(0xFFFFE3A1)
                : Golden.goldDeep.withOpacity(0.5),
          ),
          boxShadow: selected
              ? <BoxShadow>[
                  BoxShadow(
                    color: Golden.gold.withOpacity(0.34),
                    blurRadius: 16,
                    offset: const Offset(0, 5),
                  ),
                ]
              : const <BoxShadow>[],
        ),
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (value == 'live') ...[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected
                        ? const Color(0xFF1E7A4C)
                        : const Color(0xFF45D6A5),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  color: selected
                      ? const Color(0xFF2A1C05)
                      : const Color(0xFFFFF1D6),
                  fontSize: widget.isTv ? 14 : 12,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _feedSummary(int visibleCount) {
    return Padding(
      padding: EdgeInsets.fromLTRB(_horizontal + 2, 1, _horizontal + 2, 8),
      child: Row(
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: const BoxDecoration(
              color: Color(0xFF45D6A5),
              shape: BoxShape.circle,
              boxShadow: <BoxShadow>[
                BoxShadow(color: Color(0xFF45D6A5), blurRadius: 7),
              ],
            ),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              'تحديث تلقائي للمباريات',
              style: Golden.subtitle(10.5),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: Golden.gold.withOpacity(0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Golden.goldDeep.withOpacity(0.5)),
            ),
            child: Text(
              '${visibleCount} مباراة',
              style: const TextStyle(
                color: Golden.goldLight,
                fontSize: 11,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResults(
    TvEventsFeed? feed,
    List<TvEventsMatch> matches, {
    required bool isSearching,
  }) {
    if (feed == null && _loading) {
      return const Center(
        child: CircularProgressIndicator(color: Golden.gold),
      );
    }
    if (feed == null) {
      return _emptyState(
        icon: Icons.cloud_off_rounded,
        title: _error ?? 'تعذّر تحميل المباريات حالياً',
        actionLabel: 'إعادة المحاولة',
        onAction: () => unawaited(_loadMatches(refresh: true)),
      );
    }

    if (_selectedLeagueKey == null && !isSearching) {
      return _leaguePicker(feed);
    }

    if (matches.isEmpty) {
      return _emptyState(
        icon: Icons.sports_soccer_rounded,
        title: 'لا توجد مباريات تطابق اختياراتك في هذا التاريخ.',
        actionLabel: _selectedLeagueKey == null
            ? 'تحديث القائمة'
            : 'العودة إلى الدوريات',
        onAction: _selectedLeagueKey == null
            ? () => unawaited(_loadMatches(refresh: true))
            : () => setState(() => _selectedLeagueKey = null),
      );
    }
    return _matchTable(matches, showLeagueName: _selectedLeagueKey == null);
  }

  Widget _leaguePicker(TvEventsFeed feed) {
    final order = TvEventsCompetitionFilter.majorLeagueOrder;
    return ListView(
      padding: EdgeInsets.fromLTRB(
        _horizontal,
        6,
        _horizontal,
        widget.isTv ? 28 : 118,
      ),
      children: [
        GoldenSectionTitle(
          'اختر الدوري',
          trailing: Text(
            '${order.length} دوريات',
            style: Golden.subtitle(11),
          ),
        ),
        const SizedBox(height: 13),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: order.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: widget.isTv ? 3 : 2,
            childAspectRatio: widget.isTv ? 2.5 : 1.42,
            crossAxisSpacing: 11,
            mainAxisSpacing: 11,
          ),
          itemBuilder: (context, index) {
            final key = order[index];
            return _leagueTile(
              key,
              TvEventsCompetitionFilter.majorLeagueLabels[key]!,
              _leagueCount(feed, key),
              index,
            );
          },
        ),
        const SizedBox(height: 15),
        Text(
          'اختر بطولة لعرض فرقها ومبارياتها ونتائجها فقط.',
          textAlign: TextAlign.center,
          style: Golden.subtitle(11),
        ),
      ],
    );
  }

  Widget _leagueTile(String key, String title, int count, int index) {
    const symbols = <String, String>{
      'premierleague': 'ENG',
      'laliga': 'ESP',
      'seriea': 'ITA',
      'bundesliga': 'GER',
      'ligue1': 'FRA',
      'primeiraliga': 'POR',
      'eredivisie': 'NED',
    };
    return InkWell(
      borderRadius: BorderRadius.circular(19),
      onTap: () => setState(() => _selectedLeagueKey = key),
      child: Ink(
        decoration: Golden.card(radius: 19),
        child: Padding(
          padding: EdgeInsets.all(widget.isTv ? 15 : 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      gradient: Golden.goldGradient,
                      borderRadius: BorderRadius.circular(9),
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: Golden.gold.withOpacity(0.3),
                          blurRadius: 12,
                        ),
                      ],
                    ),
                    child: Text(
                      symbols[key] ?? 'LEAGUE',
                      style: const TextStyle(
                        color: Color(0xFF2A1C05),
                        fontSize: 9.5,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                  const Spacer(),
                  const Icon(
                    Icons.emoji_events_rounded,
                    color: Golden.gold,
                    size: 19,
                  ),
                ],
              ),
              GoldenText(
                title,
                style: Golden.title(widget.isTv ? 17 : 13.5),
                maxLines: 2,
              ),
              Row(
                children: [
                  const Icon(
                    Icons.sports_soccer_rounded,
                    color: Golden.gold,
                    size: 14,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    '$count مباراة',
                    style: const TextStyle(
                      color: Golden.muted,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const Spacer(),
                  const Icon(
                    Icons.chevron_left_rounded,
                    color: Golden.gold,
                    size: 18,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// League matches as a clear table: time | teams | score/status.
  Widget _matchTable(
    List<TvEventsMatch> matches, {
    required bool showLeagueName,
  }) {
    return RefreshIndicator(
      color: Golden.gold,
      backgroundColor: Golden.panel,
      onRefresh: () => _loadMatches(refresh: true),
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          _horizontal,
          4,
          _horizontal,
          widget.isTv ? 28 : 118,
        ),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          _selectedLeagueHeader(matches.length),
          const SizedBox(height: 11),
          Container(
            decoration: Golden.card(radius: 20),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: <Color>[
                        Golden.gold.withOpacity(0.22),
                        Golden.gold.withOpacity(0.06),
                      ],
                    ),
                    border: Border(
                      bottom: BorderSide(
                        color: Golden.goldDeep.withOpacity(0.55),
                      ),
                    ),
                  ),
                  child: const Row(
                    children: [
                      SizedBox(
                        width: 58,
                        child: Text(
                          'الوقت',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Golden.goldLight,
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          'المباراة',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Golden.goldLight,
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 74,
                        child: Text(
                          'النتيجة / الحالة',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Golden.goldLight,
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                for (var i = 0; i < matches.length; i++) ...[
                  _matchRow(matches[i], showLeagueName: showLeagueName),
                  if (i != matches.length - 1)
                    Divider(
                      height: 1,
                      indent: 14,
                      endIndent: 14,
                      color: Golden.goldDeep.withOpacity(0.22),
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _selectedLeagueHeader(int count) {
    final label = _selectedLeagueKey == null
        ? 'نتائج البحث'
        : TvEventsCompetitionFilter.majorLeagueLabels[_selectedLeagueKey!]!;
    return Row(
      children: [
        GoldenIconButton(
          icon: Icons.arrow_back_rounded,
          tooltip: 'العودة إلى الدوريات',
          size: 40,
          onTap: () => setState(() => _selectedLeagueKey = null),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: GoldenText(label, style: Golden.title(17), maxLines: 1),
        ),
        Text('$count مباراة', style: Golden.subtitle(11)),
      ],
    );
  }

  Widget _matchRow(TvEventsMatch match, {required bool showLeagueName}) {
    final kickoff = match.kickoffUtc.toLocal();
    final statusColor = switch (match.status) {
      'live' => const Color(0xFF45D6A5),
      'finished' => Golden.faint,
      'postponed' => const Color(0xFFF2BD62),
      'cancelled' => const Color(0xFFF16D78),
      _ => Golden.gold,
    };
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: widget.isTv ? 18 : 14,
        vertical: widget.isTv ? 15 : 12,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 58,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${_twoDigits(kickoff.hour)}:${_twoDigits(kickoff.minute)}',
                  style: const TextStyle(
                    color: Golden.goldLight,
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${_twoDigits(kickoff.day)}/${_twoDigits(kickoff.month)}',
                  style: const TextStyle(
                    color: Golden.faint,
                    fontSize: 10,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FutureBuilder<TvEventsTeamLogos>(
              future: _service.teamLogosFor(match),
              builder: (context, snapshot) {
                final logos = snapshot.data ?? const TvEventsTeamLogos();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _teamLine(match.homeTeam, logos.homeUrl),
                    const SizedBox(height: 7),
                    _teamLine(match.awayTeam, logos.awayUrl),
                    if (showLeagueName) ...[
                      const SizedBox(height: 7),
                      Text(
                        TvEventsCompetitionFilter.arabicLabel(match.league),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Golden.gold,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 74,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _scoreDisplay(match),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: statusColor.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: statusColor.withOpacity(0.4)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (match.status == 'live') ...[
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: statusColor,
                            boxShadow: <BoxShadow>[
                              BoxShadow(color: statusColor, blurRadius: 6),
                            ],
                          ),
                        ),
                        const SizedBox(width: 5),
                      ],
                      Text(
                        _statusLabel(match.status),
                        style: TextStyle(
                          color: statusColor,
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _teamLine(String team, String? logoUrl) {
    final size = widget.isTv ? 38.0 : 30.0;
    return Row(
      children: [
        Container(
          width: size,
          height: size,
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: Golden.bg,
            shape: BoxShape.circle,
            border: Border.all(color: Golden.goldDeep.withOpacity(0.55)),
            boxShadow: <BoxShadow>[
              BoxShadow(color: Golden.gold.withOpacity(0.12), blurRadius: 10),
            ],
          ),
          child: logoUrl == null
              ? const Icon(
                  Icons.shield_rounded,
                  color: Golden.faint,
                  size: 17,
                )
              : Image.network(
                  logoUrl,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Icon(
                    Icons.shield_rounded,
                    color: Golden.faint,
                    size: 17,
                  ),
                ),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            TvEventsTeamNames.arabicName(team),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Golden.text,
              fontSize: widget.isTv ? 15 : 13,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    );
  }

  Widget _scoreDisplay(TvEventsMatch match) {
    final score = match.scoreText;
    if (score == null || score.isEmpty) {
      return Text(
        'VS',
        style: TextStyle(
          color: Golden.faint,
          fontSize: widget.isTv ? 15 : 12.5,
          fontWeight: FontWeight.w900,
          letterSpacing: 1.1,
        ),
      );
    }
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: widget.isTv ? 13 : 10,
        vertical: 6,
      ),
      decoration: BoxDecoration(
        gradient: Golden.goldGradient,
        borderRadius: BorderRadius.circular(11),
        boxShadow: <BoxShadow>[
          BoxShadow(color: Golden.gold.withOpacity(0.3), blurRadius: 13),
        ],
      ),
      child: Text(
        score,
        textDirection: TextDirection.ltr,
        style: TextStyle(
          color: const Color(0xFF2A1C05),
          fontSize: widget.isTv ? 19 : 16,
          fontWeight: FontWeight.w900,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }

  Widget _emptyState({
    required IconData icon,
    required String title,
    required String actionLabel,
    required VoidCallback onAction,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 70,
              height: 70,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const RadialGradient(
                  colors: <Color>[Color(0xFF4A3512), Color(0xFF171006)],
                ),
                border: Border.all(color: Golden.gold.withOpacity(0.75)),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                      color: Golden.gold.withOpacity(0.24), blurRadius: 20),
                ],
              ),
              child: Icon(icon, color: const Color(0xFFFFD98A), size: 32),
            ),
            const SizedBox(height: 15),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Golden.subtitle(13),
            ),
            const SizedBox(height: 15),
            InkWell(
              borderRadius: BorderRadius.circular(15),
              onTap: onAction,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 19,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  gradient: Golden.goldGradient,
                  borderRadius: BorderRadius.circular(15),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: Golden.gold.withOpacity(0.32),
                      blurRadius: 16,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: Text(
                  actionLabel,
                  style: const TextStyle(
                    color: Color(0xFF2A1C05),
                    fontWeight: FontWeight.w900,
                    fontSize: 13,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _errorBanner(String message) {
    return Padding(
      padding: EdgeInsets.fromLTRB(_horizontal, 0, _horizontal, 9),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: const Color(0xFFF16D78).withOpacity(0.09),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: const Color(0xFFF16D78).withOpacity(0.35),
          ),
        ),
        child: Text(
          message,
          style: const TextStyle(color: Color(0xFFF16D78), fontSize: 11.5),
        ),
      ),
    );
  }

  String _statusLabel(String status) => switch (status) {
        'live' => 'مباشرة',
        'finished' => 'انتهت',
        'postponed' => 'تأجلت',
        'cancelled' => 'أُلغيت',
        _ => 'قادمة',
      };

  bool _sameCalendarDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  String _dateLabel(DateTime value) =>
      '${_twoDigits(value.day)}/${_twoDigits(value.month)}/${value.year}';

  static String _twoDigits(int value) => value.toString().padLeft(2, '0');
}
