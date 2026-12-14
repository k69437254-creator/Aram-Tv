import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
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

  @override
  Widget build(BuildContext context) {
    final feed = _feed;
    final matches = _filteredMatches(feed);
    final isSearching = _searchController.text.trim().isNotEmpty;

    return Scaffold(
      backgroundColor: AppColors.backgroundDeep,
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: [
              Color(0xFF101B2B),
              AppColors.backgroundDeep,
              Color(0xFF080D15),
            ],
            stops: [0, 0.42, 1],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              _header(),
              _searchBar(),
              _dateSelector(),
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

  Widget _header() {
    final horizontal = widget.isTv ? 30.0 : 18.0;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        horizontal,
        widget.isTv ? 24 : 14,
        horizontal,
        12,
      ),
      child: Row(
        children: [
          Container(
            width: widget.isTv ? 58 : 48,
            height: widget.isTv ? 58 : 48,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(17),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFF0D397), Color(0xFF9A7136)],
              ),
              boxShadow: [
                BoxShadow(
                  color: AppColors.accentPrimary.withOpacity(0.18),
                  blurRadius: 18,
                  offset: const Offset(0, 7),
                ),
              ],
            ),
            child: Icon(
              Icons.sports_soccer_rounded,
              color: AppColors.backgroundDeep,
              size: widget.isTv ? 31 : 26,
            ),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'جدول المباريات',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: widget.isTv ? 27 : 21,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.4,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'أبرز 7 دوريات • مواعيد ونتائج',
                  style: TextStyle(
                    color: AppColors.textMuted,
                    fontSize: widget.isTv ? 13 : 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          _iconButton(
            Icons.refresh_rounded,
            tooltip: 'تحديث المباريات',
            onPressed: _loading
                ? null
                : () => unawaited(_loadMatches(refresh: true)),
          ),
        ],
      ),
    );
  }

  Widget _searchBar() {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        widget.isTv ? 30 : 16,
        2,
        widget.isTv ? 30 : 16,
        10,
      ),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.backgroundElevated.withOpacity(0.88),
          borderRadius: BorderRadius.circular(19),
          border: Border.all(color: AppColors.skyHairline.withOpacity(0.48)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x26000000),
              blurRadius: 15,
              offset: Offset(0, 6),
            ),
          ],
        ),
        child: TextField(
          controller: _searchController,
          onChanged: (_) => setState(() {}),
          textDirection: TextDirection.rtl,
          textAlign: TextAlign.start,
          textInputAction: TextInputAction.search,
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w600,
          ),
          decoration: InputDecoration(
            hintText: 'ابحث عن فريق أو نادٍ...',
            prefixIcon: const Icon(
              Icons.search_rounded,
              color: AppColors.accentPrimary,
              size: 25,
            ),
            suffixIcon: _searchController.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'مسح البحث',
                    onPressed: () {
                      _searchController.clear();
                      setState(() {});
                    },
                    icon: const Icon(
                      Icons.close_rounded,
                      color: AppColors.textMuted,
                    ),
                  ),
            filled: false,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(19),
              borderSide: BorderSide.none,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(19),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(19),
              borderSide: const BorderSide(
                color: AppColors.accentPrimary,
                width: 1.2,
              ),
            ),
            contentPadding: EdgeInsets.symmetric(
              vertical: widget.isTv ? 20 : 16,
              horizontal: 16,
            ),
          ),
        ),
      ),
    );
  }

  Widget _dateSelector() {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        widget.isTv ? 30 : 16,
        0,
        widget.isTv ? 30 : 16,
        10,
      ),
      child: Row(
        children: [
          Expanded(
            child: Material(
              color: AppColors.backgroundPanel,
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: _chooseDate,
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: widget.isTv ? 15 : 12,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: AppColors.goldHairline.withOpacity(0.42),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.calendar_month_rounded,
                        color: AppColors.accentPrimary,
                        size: 19,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        _dateLabel(_selectedDay),
                        style: const TextStyle(
                          color: AppColors.accentGold,
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(width: 6),
                      const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: AppColors.textMuted,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 9),
          _iconButton(
            Icons.today_rounded,
            tooltip: 'اليوم',
            onPressed: () {
              final today = DateTime.now();
              setState(() {
                _selectedDay = DateTime(today.year, today.month, today.day);
                _feed = null;
                _loading = true;
                _error = null;
              });
              unawaited(_loadMatches(refresh: true));
            },
          ),
        ],
      ),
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
      padding: EdgeInsets.fromLTRB(
        widget.isTv ? 30 : 16,
        0,
        widget.isTv ? 30 : 16,
        8,
      ),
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
    return Material(
      color: selected
          ? AppColors.accentPrimary.withOpacity(0.15)
          : AppColors.backgroundPanel,
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: () => setState(() => _statusFilter = value),
        child: Container(
          padding: EdgeInsets.symmetric(vertical: widget.isTv ? 12 : 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: selected
                  ? AppColors.accentPrimary.withOpacity(0.72)
                  : AppColors.skyHairline.withOpacity(0.35),
            ),
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: selected
                    ? AppColors.accentGold
                    : AppColors.textSecondary,
                fontSize: widget.isTv ? 14 : 11,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _feedSummary(int visibleCount) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        widget.isTv ? 30 : 18,
        1,
        widget.isTv ? 30 : 18,
        7,
      ),
      child: Row(
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: const BoxDecoration(
              color: AppColors.success,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 7),
          const Expanded(
            child: Text(
              'تحديث تلقائي للمباريات',
              style: TextStyle(
                color: AppColors.textMuted,
                fontSize: 10,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Text(
            '${_selectedLeagueKey == null ? total : visibleCount} مباراة',
            style: const TextStyle(
              color: AppColors.accentGold,
              fontSize: 11,
              fontWeight: FontWeight.w800,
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
        child: CircularProgressIndicator(color: AppColors.accentPrimary),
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
    return _matchList(matches, showLeagueName: _selectedLeagueKey == null);
  }

  Widget _leaguePicker(TvEventsFeed feed) {
    final order = TvEventsCompetitionFilter.majorLeagueOrder;
    return ListView(
      padding: EdgeInsets.fromLTRB(
        widget.isTv ? 30 : 16,
        7,
        widget.isTv ? 30 : 16,
        24,
      ),
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'اختر الدوري',
                  textDirection: TextDirection.rtl,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w900,
                    fontSize: 16,
                  ),
                ),
              ),
              Text(
                '${order.length} دوريات',
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: order.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: widget.isTv ? 3 : 2,
            childAspectRatio: widget.isTv ? 2.7 : 1.55,
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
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
        const SizedBox(height: 14),
        const Text(
          'اختر بطولة لعرض مبارياتها ونتائجها فقط.',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.textMuted, fontSize: 11),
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
    return Material(
      color: AppColors.backgroundPanel,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => setState(() => _selectedLeagueKey = key),
        child: Ink(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [
                index.isEven
                    ? const Color(0xFF1B2A3D)
                    : const Color(0xFF182638),
                AppColors.backgroundPanel,
              ],
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.goldHairline.withOpacity(0.38)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x22000000),
                blurRadius: 13,
                offset: Offset(0, 5),
              ),
            ],
          ),
          child: Padding(
            padding: EdgeInsets.all(widget.isTv ? 15 : 11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.accentPrimary.withOpacity(0.13),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: AppColors.accentPrimary.withOpacity(0.2),
                        ),
                      ),
                      child: Text(
                        symbols[key] ?? 'LEAGUE',
                        style: const TextStyle(
                          color: AppColors.accentGold,
                          fontSize: 9,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ),
                    const Spacer(),
                    const Icon(
                      Icons.arrow_outward_rounded,
                      color: AppColors.textMuted,
                      size: 16,
                    ),
                  ],
                ),
                Text(
                  title,
                  textDirection: TextDirection.rtl,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w900,
                    fontSize: widget.isTv ? 17 : 13,
                  ),
                ),
                Row(
                  children: [
                    const Icon(
                      Icons.sports_soccer_rounded,
                      color: AppColors.accentPrimary,
                      size: 13,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      '$count مباراة',
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _matchList(
    List<TvEventsMatch> matches, {
    required bool showLeagueName,
  }) {
    return RefreshIndicator(
      color: AppColors.accentPrimary,
      backgroundColor: AppColors.backgroundPanel,
      onRefresh: () => _loadMatches(refresh: true),
      child: ListView.separated(
        padding: EdgeInsets.fromLTRB(
          widget.isTv ? 30 : 14,
          4,
          widget.isTv ? 30 : 14,
          24,
        ),
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: matches.length + 1,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          if (index == 0) return _selectedLeagueHeader(matches.length);
          final match = matches[index - 1];
          return _matchCard(match, showLeagueName: showLeagueName);
        },
      ),
    );
  }

  Widget _selectedLeagueHeader(int count) {
    final label = _selectedLeagueKey == null
        ? 'نتائج البحث'
        : TvEventsCompetitionFilter.majorLeagueLabels[_selectedLeagueKey!]!;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(
        children: [
          _iconButton(
            Icons.arrow_back_rounded,
            tooltip: 'العودة إلى الدوريات',
            onPressed: () => setState(() => _selectedLeagueKey = null),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              textDirection: TextDirection.rtl,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.accentGold,
                fontSize: 16,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          Text(
            '$count مباراة',
            style: const TextStyle(color: AppColors.textMuted, fontSize: 11),
          ),
        ],
      ),
    );
  }

  Widget _matchCard(TvEventsMatch match, {required bool showLeagueName}) {
    final kickoff = match.kickoffUtc.toLocal();
    final statusColor = switch (match.status) {
      'live' => AppColors.success,
      'finished' => AppColors.textMuted,
      'postponed' => AppColors.warning,
      'cancelled' => AppColors.danger,
      _ => AppColors.accentPrimary,
    };

    return Container(
      padding: EdgeInsets.fromLTRB(
        widget.isTv ? 20 : 14,
        widget.isTv ? 17 : 14,
        widget.isTv ? 20 : 14,
        12,
      ),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [Color(0xFF1A293B), Color(0xFF101A28), Color(0xFF0C1420)],
        ),
        borderRadius: BorderRadius.circular(21),
        border: Border.all(color: AppColors.skyHairline.withOpacity(0.43)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x32000000),
            blurRadius: 17,
            offset: Offset(0, 7),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              if (showLeagueName)
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      TvEventsCompetitionFilter.arabicLabel(match.league),
                      textDirection: TextDirection.rtl,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.accentGold,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                )
              else
                const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: statusColor.withOpacity(0.11),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: statusColor.withOpacity(0.32)),
                ),
                child: Text(
                  _statusLabel(match.status),
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 15),
          FutureBuilder<TvEventsTeamLogos>(
            future: _service.teamLogosFor(match),
            builder: (context, snapshot) {
              final logos = snapshot.data ?? const TvEventsTeamLogos();
              return Row(
                textDirection: TextDirection.rtl,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: _teamColumn(match.homeTeam, logos.homeUrl)),
                  SizedBox(width: widget.isTv ? 22 : 10),
                  _scoreDisplay(match),
                  SizedBox(width: widget.isTv ? 22 : 10),
                  Expanded(child: _teamColumn(match.awayTeam, logos.awayUrl)),
                ],
              );
            },
          ),
          const SizedBox(height: 14),
          Container(height: 1, color: Colors.white.withOpacity(0.055)),
          const SizedBox(height: 10),
          Row(
            textDirection: TextDirection.rtl,
            children: [
              const Icon(
                Icons.schedule_rounded,
                color: AppColors.textMuted,
                size: 15,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${_twoDigits(kickoff.hour)}:${_twoDigits(kickoff.minute)}  •  ${_twoDigits(kickoff.day)}/${_twoDigits(kickoff.month)}/${kickoff.year}',
                  textDirection: TextDirection.rtl,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              if (match.scoreText != null && match.status == 'finished')
                const Text(
                  'النتيجة النهائية',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 10),
                ),
              if (match.status == 'live')
                const Text(
                  'مباشر الآن',
                  style: TextStyle(
                    color: AppColors.success,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _teamColumn(String team, String? logoUrl) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: widget.isTv ? 68 : 54,
          height: widget.isTv ? 68 : 54,
          padding: const EdgeInsets.all(7),
          decoration: BoxDecoration(
            color: const Color(0xFF08111D),
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.goldHairline.withOpacity(0.27)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x30000000),
                blurRadius: 10,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: logoUrl == null
              ? const Icon(
                  Icons.shield_rounded,
                  color: AppColors.textMuted,
                  size: 29,
                )
              : Image.network(
                  logoUrl,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Icon(
                    Icons.shield_rounded,
                    color: AppColors.textMuted,
                    size: 29,
                  ),
                ),
        ),
        const SizedBox(height: 8),
        Text(
          TvEventsTeamNames.arabicName(team),
          textDirection: TextDirection.rtl,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: widget.isTv ? 17 : 13,
            fontWeight: FontWeight.w900,
            height: 1.2,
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
          color: AppColors.textMuted,
          fontSize: widget.isTv ? 17 : 13,
          fontWeight: FontWeight.w900,
          letterSpacing: 1.1,
        ),
      );
    }
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: widget.isTv ? 15 : 11,
        vertical: 8,
      ),
      decoration: BoxDecoration(
        color: AppColors.accentPrimary.withOpacity(0.10),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: AppColors.accentPrimary.withOpacity(0.34)),
      ),
      child: Text(
        score,
        textDirection: TextDirection.ltr,
        style: TextStyle(
          color: AppColors.accentGold,
          fontSize: widget.isTv ? 22 : 18,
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
              width: 66,
              height: 66,
              decoration: BoxDecoration(
                color: AppColors.backgroundElevated,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: AppColors.goldHairline.withOpacity(0.25),
                ),
              ),
              child: Icon(icon, color: AppColors.accentPrimary, size: 30),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 14),
            OutlinedButton(onPressed: onAction, child: Text(actionLabel)),
          ],
        ),
      ),
    );
  }

  Widget _errorBanner(String message) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: AppColors.danger.withOpacity(0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.danger.withOpacity(0.22)),
        ),
        child: Text(
          message,
          textDirection: TextDirection.rtl,
          style: const TextStyle(color: AppColors.danger, fontSize: 11),
        ),
      ),
    );
  }

  Widget _iconButton(
    IconData icon, {
    required String tooltip,
    required VoidCallback? onPressed,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.backgroundElevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.goldHairline.withOpacity(0.23)),
      ),
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(icon, color: AppColors.accentPrimary, size: 21),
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
