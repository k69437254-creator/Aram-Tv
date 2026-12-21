import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/sports/league_standings_service.dart';
import '../../services/sports/tvevents_match_service.dart';

/// Match schedule: white lists on translucent black, calm for the eyes.
/// A default league table (standings + today's matches) shows automatically,
/// with a «اختيار الدوري» selector above it.
class MatchGuideScreen extends StatefulWidget {
  const MatchGuideScreen({super.key, this.isTv = false, this.isActive = true});

  final bool isTv;
  final bool isActive;

  @override
  State<MatchGuideScreen> createState() => _MatchGuideScreenState();
}

class _MatchGuideScreenState extends State<MatchGuideScreen>
    with WidgetsBindingObserver {
  // White on translucent black palette.
  static const Color _bg = Color(0xFF060606);
  static const Color _text = Colors.white;
  static const Color _muted = Color(0xB3FFFFFF);
  static const Color _faint = Color(0x80FFFFFF);
  static Color get _card => Colors.black.withOpacity(0.55);
  static Color get _cardSoft => Colors.black.withOpacity(0.38);
  static Color get _border => Colors.white.withOpacity(0.16);

  final TvEventsMatchService _service = TvEventsMatchService();
  final LeagueStandingsService _standingsService = LeagueStandingsService();
  final TextEditingController _searchController = TextEditingController();

  TvEventsFeed? _feed;
  DateTime _selectedDay = DateTime.now();
  bool _loading = true;
  bool _requestInFlight = false;
  bool _pendingReload = false;
  String? _error;
  String _statusFilter = 'all';
  String _selectedLeagueKey = 'premierleague';
  bool _userPickedLeague = false;
  Timer? _refreshTimer;

  List<LeagueStandingEntry>? _standings;
  bool _standingsLoading = false;
  String? _standingsError;
  String? _standingsLeagueKey;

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
    unawaited(_loadStandings());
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
        _error = null;
        // Show a league table automatically: first league with matches
        // today, otherwise the Premier League, until the user picks one.
        if (!_userPickedLeague) {
          _selectedLeagueKey = _defaultLeagueKey(loaded);
        }
      });
      unawaited(_loadStandings());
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

  String _defaultLeagueKey(TvEventsFeed feed) {
    for (final key in TvEventsCompetitionFilter.majorLeagueOrder) {
      final hasMatches = feed.matches.any(
        (match) =>
            TvEventsCompetitionFilter.majorLeagueKey(match.league) == key,
      );
      if (hasMatches) return key;
    }
    return 'premierleague';
  }

  Future<void> _loadStandings({bool refresh = false}) async {
    final leagueKey = _selectedLeagueKey;
    if (_standingsLeagueKey == leagueKey && _standings != null && !refresh) {
      return;
    }
    setState(() {
      _standingsLoading = true;
      _standingsError = null;
      if (_standingsLeagueKey != leagueKey) _standings = null;
      _standingsLeagueKey = leagueKey;
    });
    try {
      final entries = await _standingsService.standingsFor(
        leagueKey,
        refresh: refresh,
      );
      if (!mounted || _selectedLeagueKey != leagueKey) return;
      setState(() {
        _standings = entries;
        _standingsLoading = false;
      });
    } catch (_) {
      if (!mounted || _selectedLeagueKey != leagueKey) return;
      setState(() {
        _standingsLoading = false;
        _standingsError = 'تعذّر تحميل ترتيب الدوري حالياً.';
      });
    }
  }

  void _pickLeague(String key) {
    setState(() {
      _selectedLeagueKey = key;
      _userPickedLeague = true;
    });
    unawaited(_loadStandings());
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
      // Searching spans all leagues; browsing shows the selected league.
      if (query.isEmpty && leagueKey != _selectedLeagueKey) return false;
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

  int _leagueCount(TvEventsFeed? feed, String leagueKey) {
    if (feed == null) return 0;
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
          backgroundColor: const Color(0xFF111111),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: _border),
          ),
          title: const Text(
            'بحث المباريات',
            style: TextStyle(color: _text, fontWeight: FontWeight.w800),
          ),
          content: TextField(
            controller: _searchController,
            autofocus: true,
            onChanged: (_) => setState(() {}),
            textDirection: TextDirection.rtl,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => Navigator.of(dialogContext).pop(),
            style: const TextStyle(color: _text, fontWeight: FontWeight.w600),
            decoration: InputDecoration(
              hintText: 'ابحث عن فريق أو نادٍ...',
              hintStyle: const TextStyle(color: _faint),
              prefixIcon: const Icon(Icons.search_rounded, color: _text),
              filled: true,
              fillColor: _cardSoft,
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: _border),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: Colors.white, width: 1.3),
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
              child: const Text('مسح', style: TextStyle(color: _muted)),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text(
                'عرض النتائج',
                style: TextStyle(color: _text, fontWeight: FontWeight.w900),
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
      backgroundColor: _bg,
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[Color(0xFF141414), _bg, Color(0xFF000000)],
          ),
        ),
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
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: _card,
              shape: BoxShape.circle,
              border: Border.all(color: _border),
            ),
            child: const Icon(
              Icons.sports_soccer_rounded,
              color: _text,
              size: 27,
            ),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'جدول المباريات',
                  style: TextStyle(
                    color: _text,
                    fontSize: 23,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                SizedBox(height: 3),
                Text(
                  '9 دوريات • ترتيب ومواعيد ونتائج',
                  style: TextStyle(color: _muted, fontSize: 11.5),
                ),
              ],
            ),
          ),
          _iconButton(
            icon: Icons.refresh_rounded,
            tooltip: 'تحديث المباريات',
            onTap:
                _loading ? null : () => unawaited(_loadMatches(refresh: true)),
          ),
        ],
      ),
    );
  }

  Widget _iconButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback? onTap,
    bool showDot = false,
    double size = 44,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(size / 2),
        onTap: onTap,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: _card,
            shape: BoxShape.circle,
            border: Border.all(color: _border),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Icon(icon, color: _text, size: size * 0.48),
              if (showDot)
                Positioned(
                  top: size * 0.2,
                  right: size * 0.22,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Search and date as professional icon buttons, not large bars.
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
                    color: _text,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w900,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  query.isEmpty
                      ? TvEventsCompetitionFilter
                          .majorLeagueLabels[_selectedLeagueKey]!
                      : 'بحث: $query',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: _muted, fontSize: 10.5),
                ),
              ],
            ),
          ),
          if (query.isNotEmpty) ...[
            _iconButton(
              icon: Icons.close_rounded,
              tooltip: 'مسح البحث',
              size: 38,
              onTap: () {
                _searchController.clear();
                setState(() {});
              },
            ),
            const SizedBox(width: 9),
          ],
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: _goToday,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
              decoration: BoxDecoration(
                color: _card,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: _border),
              ),
              child: const Text(
                'اليوم',
                style: TextStyle(
                  color: _text,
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
    return _iconButton(
      icon: Icons.search_rounded,
      tooltip: 'بحث عن فريق أو نادٍ',
      showDot: _searchController.text.trim().isNotEmpty,
      onTap: () => unawaited(_openSearch()),
    );
  }

  Widget _dateSelector() {
    return _iconButton(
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
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        padding: EdgeInsets.symmetric(vertical: widget.isTv ? 12 : 10),
        decoration: BoxDecoration(
          color: selected ? Colors.white : _card,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: selected ? Colors.white : _border),
        ),
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (value == 'live') ...[
                Container(
                  width: 7,
                  height: 7,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color(0xFF45D6A5),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  color: selected ? Colors.black : _text,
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
            ),
          ),
          const SizedBox(width: 7),
          const Expanded(
            child: Text(
              'تحديث تلقائي للمباريات',
              style: TextStyle(color: _muted, fontSize: 10.5),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: _card,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _border),
            ),
            child: Text(
              '${visibleCount} مباراة',
              style: const TextStyle(
                color: _text,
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
        child: CircularProgressIndicator(color: Colors.white),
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
    return RefreshIndicator(
      color: Colors.white,
      backgroundColor: const Color(0xFF161616),
      onRefresh: () async {
        await _loadMatches(refresh: true);
        await _loadStandings(refresh: true);
      },
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          _horizontal,
          4,
          _horizontal,
          widget.isTv ? 28 : 118,
        ),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          _leagueSelectorButton(),
          const SizedBox(height: 14),
          if (isSearching) ...[
            _sectionTitle('نتائج البحث', '${matches.length} مباراة'),
            const SizedBox(height: 10),
            if (matches.isEmpty)
              _inlineEmpty('لا توجد مباريات تطابق بحثك في هذا التاريخ.')
            else
              _matchTable(matches, showLeagueName: true),
          ] else ...[
            _sectionTitle(
              'ترتيب ${TvEventsCompetitionFilter.majorLeagueLabels[_selectedLeagueKey]}',
              _standings == null ? '' : '${_standings!.length} فريقاً',
            ),
            const SizedBox(height: 10),
            _standingsTable(),
            const SizedBox(height: 18),
            _sectionTitle('مباريات ونتائج اليوم', '${matches.length} مباراة'),
            const SizedBox(height: 10),
            if (matches.isEmpty)
              _inlineEmpty('لا توجد مباريات لهذا الدوري في هذا التاريخ.')
            else
              _matchTable(matches, showLeagueName: false),
          ],
        ],
      ),
    );
  }

  Widget _sectionTitle(String title, String trailing) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: _text,
              fontSize: widget.isTv ? 19 : 16.5,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        if (trailing.isNotEmpty)
          Text(trailing, style: const TextStyle(color: _muted, fontSize: 11)),
      ],
    );
  }

  /// «اختيار الدوري» selector above the table; tapping opens the leagues.
  Widget _leagueSelectorButton() {
    final label =
        TvEventsCompetitionFilter.majorLeagueLabels[_selectedLeagueKey]!;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => unawaited(_openLeaguePicker()),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: _card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white.withOpacity(0.28)),
        ),
        child: Row(
          children: [
            const Icon(Icons.emoji_events_rounded, color: _text, size: 21),
            const SizedBox(width: 10),
            const Text(
              'اختيار الدوري',
              style: TextStyle(
                color: _muted,
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: _text,
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            const Icon(
              Icons.keyboard_arrow_down_rounded,
              color: _text,
              size: 24,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openLeaguePicker() async {
    const order = TvEventsCompetitionFilter.majorLeagueOrder;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF0D0D0D),
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        side: BorderSide(color: _border),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'اختيار الدوري',
                  style: TextStyle(
                    color: _text,
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: order.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final key = order[index];
                      return _leagueTile(
                        key,
                        TvEventsCompetitionFilter.majorLeagueLabels[key]!,
                        _leagueCount(_feed, key),
                        onTap: () {
                          Navigator.of(sheetContext).pop();
                          _pickLeague(key);
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _leagueTile(
    String key,
    String title,
    int count, {
    required VoidCallback onTap,
  }) {
    const symbols = <String, String>{
      'premierleague': 'ENG',
      'laliga': 'ESP',
      'bundesliga': 'GER',
      'seriea': 'ITA',
      'primeiraliga': 'POR',
      'ligue1': 'FRA',
      'eredivisie': 'NED',
      'roshnleague': 'KSA',
      'iraqleague': 'IRQ',
    };
    final selected = key == _selectedLeagueKey;
    return InkWell(
      borderRadius: BorderRadius.circular(15),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        decoration: BoxDecoration(
          color: selected ? Colors.white : _card,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: selected ? Colors.white : _border),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: selected
                    ? Colors.black.withOpacity(0.08)
                    : Colors.white.withOpacity(0.10),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: selected ? Colors.black.withOpacity(0.18) : _border,
                ),
              ),
              child: Text(
                symbols[key] ?? 'LEAGUE',
                style: TextStyle(
                  color: selected ? Colors.black : _text,
                  fontSize: 9.5,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.6,
                ),
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: selected ? Colors.black : _text,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            Text(
              '$count مباراة',
              style: TextStyle(
                color: selected ? Colors.black54 : _muted,
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
            if (selected) ...[
              const SizedBox(width: 8),
              const Icon(Icons.check_rounded, color: Colors.black, size: 19),
            ],
          ],
        ),
      ),
    );
  }

  Widget _standingsTable() {
    if (_standingsLoading && _standings == null) {
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 34),
        decoration: _tableDecoration(),
        child: const Center(
          child: CircularProgressIndicator(color: Colors.white),
        ),
      );
    }
    if (_standingsError != null && _standings == null) {
      return Container(
        padding: const EdgeInsets.all(18),
        decoration: _tableDecoration(),
        child: Column(
          children: [
            Text(
              _standingsError!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: _muted, fontSize: 12.5),
            ),
            const SizedBox(height: 12),
            InkWell(
              borderRadius: BorderRadius.circular(13),
              onTap: () => unawaited(_loadStandings(refresh: true)),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 11,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: const Text(
                  'إعادة المحاولة',
                  style: TextStyle(
                    color: Colors.black,
                    fontWeight: FontWeight.w900,
                    fontSize: 13,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }
    final entries = _standings ?? const <LeagueStandingEntry>[];
    if (entries.isEmpty) {
      return _inlineEmpty('لا يتوفر ترتيب لهذا الدوري حالياً.');
    }
    return Container(
      decoration: _tableDecoration(),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          _standingsHeaderRow(),
          for (var i = 0; i < entries.length; i++) ...[
            _standingRow(entries[i], alternate: i.isOdd),
            if (i != entries.length - 1) _rowDivider(),
          ],
        ],
      ),
    );
  }

  BoxDecoration _tableDecoration() => BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _border),
      );

  Widget _rowDivider() => Divider(
        height: 1,
        indent: 12,
        endIndent: 12,
        color: Colors.white.withOpacity(0.08),
      );

  Widget _standingsHeaderRow() {
    const style = TextStyle(
      color: _muted,
      fontSize: 10.5,
      fontWeight: FontWeight.w900,
    );
    Widget cell(String label, double width) => SizedBox(
          width: width,
          child: Text(label, textAlign: TextAlign.center, style: style),
        );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.06),
        border: Border(
          bottom: BorderSide(color: Colors.white.withOpacity(0.14)),
        ),
      ),
      child: Row(
        children: [
          cell('#', 26),
          const Expanded(
            child: Text('الفريق', style: style),
          ),
          cell('لعب', 32),
          cell('فاز', 32),
          cell('تعادل', 38),
          cell('خسر', 32),
          cell('+/-', 36),
          cell('نقاط', 38),
        ],
      ),
    );
  }

  Widget _standingRow(LeagueStandingEntry entry, {required bool alternate}) {
    Widget number(int value, {bool bold = false}) => SizedBox(
          width: 32,
          child: Text(
            '$value',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: _text,
              fontSize: 12,
              fontWeight: bold ? FontWeight.w900 : FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        );
    final diff = entry.goalDifference;
    return Container(
      color: alternate ? Colors.white.withOpacity(0.03) : Colors.transparent,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          SizedBox(
            width: 26,
            child: Text(
              '${entry.rank}',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: _text,
                fontSize: 12.5,
                fontWeight: FontWeight.w900,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
          Expanded(
            child: Row(
              children: [
                Container(
                  width: 27,
                  height: 27,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.08),
                    shape: BoxShape.circle,
                    border: Border.all(color: _border),
                  ),
                  child: entry.logoUrl == null
                      ? const Icon(
                          Icons.shield_rounded,
                          color: _faint,
                          size: 15,
                        )
                      : Image.network(
                          entry.logoUrl!,
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => const Icon(
                            Icons.shield_rounded,
                            color: _faint,
                            size: 15,
                          ),
                        ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      TvEventsTeamNames.arabicName(entry.teamName),
                      maxLines: 1,
                      softWrap: false,
                      style: const TextStyle(
                        color: _text,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          number(entry.played),
          number(entry.wins),
          SizedBox(width: 38, child: number(entry.draws)),
          number(entry.losses),
          SizedBox(
            width: 36,
            child: Text(
              diff > 0 ? '+$diff' : '$diff',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: _muted,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
          SizedBox(width: 38, child: number(entry.points, bold: true)),
        ],
      ),
    );
  }

  Widget _inlineEmpty(String message) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 22),
      decoration: _tableDecoration(),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: const TextStyle(color: _muted, fontSize: 12.5),
      ),
    );
  }

  /// League matches as a clear white-on-translucent-black table.
  Widget _matchTable(
    List<TvEventsMatch> matches, {
    required bool showLeagueName,
  }) {
    return Container(
      decoration: _tableDecoration(),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.06),
              border: Border(
                bottom: BorderSide(color: Colors.white.withOpacity(0.14)),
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
                      color: _muted,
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
                      color: _muted,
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
                      color: _muted,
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
            if (i != matches.length - 1) _rowDivider(),
          ],
        ],
      ),
    );
  }

  Widget _matchRow(TvEventsMatch match, {required bool showLeagueName}) {
    final kickoff = match.kickoffUtc.toLocal();
    final statusColor = switch (match.status) {
      'live' => const Color(0xFF45D6A5),
      'finished' => _faint,
      'postponed' => const Color(0xFFF2BD62),
      'cancelled' => const Color(0xFFF16D78),
      _ => _text,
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
                    color: _text,
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${_twoDigits(kickoff.day)}/${_twoDigits(kickoff.month)}',
                  style: const TextStyle(
                    color: _faint,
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
                          color: _muted,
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
                    color: Colors.black.withOpacity(0.45),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: statusColor.withOpacity(0.45)),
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
            color: Colors.white.withOpacity(0.08),
            shape: BoxShape.circle,
            border: Border.all(color: _border),
          ),
          child: logoUrl == null
              ? const Icon(Icons.shield_rounded, color: _faint, size: 17)
              : Image.network(
                  logoUrl,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Icon(
                    Icons.shield_rounded,
                    color: _faint,
                    size: 17,
                  ),
                ),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              TvEventsTeamNames.arabicName(team),
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                color: _text,
                fontSize: widget.isTv ? 15 : 13,
                fontWeight: FontWeight.w800,
              ),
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
          color: _faint,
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
        color: Colors.white,
        borderRadius: BorderRadius.circular(11),
      ),
      child: Text(
        score,
        textDirection: TextDirection.ltr,
        style: TextStyle(
          color: Colors.black,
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
                color: _card,
                shape: BoxShape.circle,
                border: Border.all(color: _border),
              ),
              child: Icon(icon, color: _text, size: 32),
            ),
            const SizedBox(height: 15),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(color: _muted, fontSize: 13),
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
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Text(
                  actionLabel,
                  style: const TextStyle(
                    color: Colors.black,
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
          color: Colors.black.withOpacity(0.55),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: const Color(0xFFF16D78).withOpacity(0.45),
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
