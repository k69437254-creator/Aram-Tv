import 'dart:async';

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
        _error = loaded.warning;
      });
    } catch (_) {
      if (!mounted || !_sameCalendarDay(requestedDay, _selectedDay)) return;
      setState(() {
        _loading = false;
        _error =
            'تعذّر تحميل جدول المباريات. تحقق من الإنترنت ثم أعد المحاولة.';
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
      helpText: 'اختر تاريخ جدول المباريات',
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

  List<TvEventsMatch> _filterMatches(TvEventsFeed? feed) {
    if (feed == null) return const <TvEventsMatch>[];
    final query = TvEventsTeamNames.normalizeSearch(_searchController.text);
    return feed.matches.where((match) {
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

  Map<String, List<TvEventsMatch>> _groupByLeague(List<TvEventsMatch> matches) {
    final groups = <String, List<TvEventsMatch>>{};
    for (final match in matches) {
      final label = TvEventsCompetitionFilter.arabicLabel(match.league);
      groups.putIfAbsent(label, () => <TvEventsMatch>[]).add(match);
    }
    return groups;
  }

  @override
  Widget build(BuildContext context) {
    final feed = _feed;
    final matches = _filterMatches(feed);
    final groups = _groupByLeague(matches);
    final selectedDate = _dateLabel(_selectedDay);

    return Scaffold(
      backgroundColor: AppColors.backgroundDeep,
      appBar: widget.isTv
          ? null
          : AppBar(
              title: const Text('جدول المباريات'),
              actions: [
                IconButton(
                  tooltip: 'اختيار التاريخ',
                  onPressed: _chooseDate,
                  icon: const Icon(Icons.calendar_month_rounded),
                ),
                IconButton(
                  tooltip: 'تحديث الجدول',
                  onPressed: _loading
                      ? null
                      : () => unawaited(_loadMatches(refresh: true)),
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ],
            ),
      body: SafeArea(
        child: Column(
          children: [
            if (widget.isTv) _tvHeader(),
            if (_loading && feed != null)
              const LinearProgressIndicator(minHeight: 2),
            Padding(
              padding: EdgeInsets.fromLTRB(
                widget.isTv ? 30 : 14,
                8,
                widget.isTv ? 30 : 14,
                8,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _chooseDate,
                      icon: const Icon(Icons.calendar_month_rounded, size: 18),
                      label: Text(
                        selectedDate,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: 'تحديث يدوي',
                    onPressed: _loading
                        ? null
                        : () => unawaited(_loadMatches(refresh: true)),
                    icon: const Icon(
                      Icons.refresh_rounded,
                      color: AppColors.accentPrimary,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                widget.isTv ? 30 : 14,
                0,
                widget.isTv ? 30 : 14,
                8,
              ),
              child: TextField(
                controller: _searchController,
                onChanged: (_) => setState(() {}),
                textDirection: TextDirection.rtl,
                textAlign: TextAlign.start,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'ابحث عن نادٍ أو فريق أو بطولة...',
                  prefixIcon: const Icon(Icons.search_rounded),
                  filled: true,
                  fillColor: AppColors.backgroundElevated,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: widget.isTv ? 30 : 14),
              child: Wrap(
                spacing: 7,
                runSpacing: 6,
                children: [
                  _statusChip('all', 'الكل'),
                  _statusChip('live', 'مباشرة'),
                  _statusChip('prematch', 'قادمة'),
                  _statusChip('finished', 'انتهت'),
                  _statusChip('postponed', 'مؤجلة'),
                ],
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                child: _warningBanner(_error!),
              ),
            if (feed != null)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  widget.isTv ? 30 : 16,
                  8,
                  widget.isTv ? 30 : 16,
                  2,
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.sync_rounded,
                      size: 15,
                      color: AppColors.textMuted,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'فحص تلقائي كل 10 ثوانٍ • المصدر يحدّث بياناته تقريباً كل 60 ثانية • آخر بيانات: ${_formatDateTime(feed.generatedAtUtc?.toLocal() ?? feed.savedAt)}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 10,
                        ),
                      ),
                    ),
                    Text(
                      '${matches.length} مباراة',
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            Expanded(child: _buildResults(feed, matches, groups)),
            const Padding(
              padding: EdgeInsets.only(bottom: 4, top: 2),
              child: Text(
                'مصدر بيانات المباريات: TVEvents.org',
                style: TextStyle(color: AppColors.textMuted, fontSize: 9),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tvHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(30, 22, 30, 8),
      child: Row(
        children: [
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'جدول المباريات',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 27,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  'جميع البطولات المتاحة في المصدر • التوقيت المحلي للجهاز',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 13),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'اختيار التاريخ',
            onPressed: _chooseDate,
            icon: const Icon(Icons.calendar_month_rounded, size: 26),
          ),
        ],
      ),
    );
  }

  Widget _statusChip(String value, String label) => ChoiceChip(
    label: Text(label),
    selected: _statusFilter == value,
    onSelected: (_) => setState(() => _statusFilter = value),
  );

  Widget _buildResults(
    TvEventsFeed? feed,
    List<TvEventsMatch> matches,
    Map<String, List<TvEventsMatch>> groups,
  ) {
    if (feed == null && _loading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: AppColors.accentPrimary),
            SizedBox(height: 12),
            Text('جارٍ تحميل جدول المباريات...'),
          ],
        ),
      );
    }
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
              Text(
                _error ?? 'لم نتمكن من تحميل المباريات.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _loading
                    ? null
                    : () => unawaited(_loadMatches(refresh: true)),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('إعادة المحاولة'),
              ),
            ],
          ),
        ),
      );
    }
    if (matches.isEmpty) {
      return RefreshIndicator(
        onRefresh: () => _loadMatches(refresh: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            const SizedBox(height: 100),
            const Icon(
              Icons.sports_soccer_rounded,
              size: 42,
              color: AppColors.textMuted,
            ),
            const SizedBox(height: 12),
            Center(
              child: Text(
                feed.matches.isEmpty
                    ? 'لا توجد مباريات في هذا التاريخ ضمن البيانات المتاحة.'
                    : 'لا توجد نتائج تطابق البحث أو الحالة المختارة.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            ),
          ],
        ),
      );
    }

    final rows = <Widget>[];
    for (final entry in groups.entries) {
      rows.add(_leagueHeader(entry.key, entry.value.length));
      for (final match in entry.value) {
        rows.add(_matchCard(match));
      }
    }
    return RefreshIndicator(
      onRefresh: () => _loadMatches(refresh: true),
      child: ListView.separated(
        padding: EdgeInsets.fromLTRB(
          widget.isTv ? 28 : 12,
          8,
          widget.isTv ? 28 : 12,
          18,
        ),
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: rows.length,
        separatorBuilder: (_, __) => SizedBox(height: widget.isTv ? 10 : 8),
        itemBuilder: (context, index) => rows[index],
      ),
    );
  }

  Widget _leagueHeader(String league, int count) => Container(
    padding: EdgeInsets.symmetric(
      horizontal: widget.isTv ? 18 : 14,
      vertical: widget.isTv ? 13 : 11,
    ),
    decoration: BoxDecoration(
      color: AppColors.backgroundPanel,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: AppColors.goldHairline.withOpacity(0.28)),
    ),
    child: Row(
      children: [
        const Icon(
          Icons.emoji_events_rounded,
          color: AppColors.accentPrimary,
          size: 20,
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            league,
            textDirection: TextDirection.rtl,
            style: TextStyle(
              color: AppColors.accentGold,
              fontWeight: FontWeight.w800,
              fontSize: widget.isTv ? 18 : 14,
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

  Widget _matchCard(TvEventsMatch match) {
    final kickoff = match.kickoffUtc.toLocal();
    final statusColor = switch (match.status) {
      'live' => AppColors.success,
      'finished' => AppColors.textMuted,
      'postponed' => AppColors.warning,
      _ => AppColors.accentPrimary,
    };
    return Container(
      padding: EdgeInsets.all(widget.isTv ? 18 : 14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [Color(0xFF192637), Color(0xFF101722), Color(0xFF0B1019)],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.goldHairline.withOpacity(0.30)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  TvEventsTeamNames.arabicName(match.homeTeam),
                  textAlign: TextAlign.start,
                  textDirection: TextDirection.rtl,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: widget.isTv ? 21 : 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  'VS',
                  style: TextStyle(
                    color: AppColors.textMuted,
                    fontSize: widget.isTv ? 15 : 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  TvEventsTeamNames.arabicName(match.awayTeam),
                  textAlign: TextAlign.end,
                  textDirection: TextDirection.rtl,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: widget.isTv ? 21 : 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              const Icon(
                Icons.schedule_rounded,
                size: 16,
                color: AppColors.textMuted,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${_twoDigits(kickoff.hour)}:${_twoDigits(kickoff.minute)}  •  ${_twoDigits(kickoff.day)}/${_twoDigits(kickoff.month)}/${kickoff.year}',
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: statusColor.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(25),
                  border: Border.all(color: statusColor.withOpacity(0.36)),
                ),
                child: Text(
                  _statusLabel(match.status),
                  style: TextStyle(
                    color: statusColor,
                    fontWeight: FontWeight.w800,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _statusLabel(String status) => switch (status) {
    'live' => 'مباشرة',
    'finished' => 'انتهت',
    'postponed' => 'مؤجلة',
    'cancelled' => 'أُلغيت',
    _ => 'قادمة',
  };

  Widget _warningBanner(String warning) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: AppColors.warning.withOpacity(0.09),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: AppColors.warning.withOpacity(0.25)),
    ),
    child: Text(
      warning,
      style: const TextStyle(color: AppColors.warning, fontSize: 12),
    ),
  );

  bool _sameCalendarDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  String _dateLabel(DateTime value) =>
      '${_twoDigits(value.day)}/${_twoDigits(value.month)}/${value.year}';

  String _formatDateTime(DateTime value) =>
      '${_twoDigits(value.day)}/${_twoDigits(value.month)} ${_twoDigits(value.hour)}:${_twoDigits(value.minute)}';

  static String _twoDigits(int value) => value.toString().padLeft(2, '0');
}
