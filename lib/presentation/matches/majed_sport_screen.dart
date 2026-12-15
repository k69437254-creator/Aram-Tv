import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../services/sports/majed_sport_service.dart';
import 'majed_sport_player_screen.dart';

class MajedSportScreen extends StatefulWidget {
  const MajedSportScreen({
    super.key,
    this.isTv = false,
    this.service,
    this.isSirTvSource = false,
  });

  final bool isTv;
  final MajedSportService? service;
  final bool isSirTvSource;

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
      if (_openingMatchId == null) {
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
      final playerUri = await _service.loadPlayerUri(match);
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => MajedSportPlayerScreen(
            playerUri: playerUri,
            matchTitle: match.title,
            referrerUri: match.pageUri,
            isTv: widget.isTv,
            isSirTvSource: widget.isSirTvSource,
          ),
        ),
      );
    } on FormatException catch (error) {
      if (!mounted) return;
      _showMessage(error.message);
    } catch (_) {
      if (!mounted) return;
      _showMessage('تعذّر جلب رابط المشاهدة الحالي لهذه المباراة.');
    } finally {
      if (mounted) setState(() => _openingMatchId = null);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final feed = _feed;
    return Scaffold(
      backgroundColor: AppColors.backgroundDeep,
      appBar: widget.isTv
          ? null
          : AppBar(
              title: const Text('قنوات آرام'),
              actions: [
                IconButton(
                  tooltip: 'تحديث المباريات',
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
                widget.isTv ? 28 : 14,
                10,
                widget.isTv ? 28 : 14,
                8,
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
                                fontSize: widget.isTv ? 16 : 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          selected: _selectedDay == day,
                          onSelected: (_) => _selectDay(day),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                child: _warningBanner(_error!),
              ),
            if (feed != null)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  widget.isTv ? 30 : 16,
                  0,
                  widget.isTv ? 30 : 16,
                  8,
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
                        feed.fromCache
                            ? 'آخر نسخة محفوظة'
                            : 'تحديث تلقائي كل دقيقة',
                        style: const TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 11,
                        ),
                      ),
                    ),
                    Text(
                      '${feed.matches.length} مباراة',
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            Expanded(child: _buildMatches(feed)),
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
                  'قنوات آرام',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 27,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  'مباريات محدثة تلقائياً',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 13),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'تحديث المباريات',
            onPressed: _loading
                ? null
                : () => unawaited(_loadMatches(refresh: true)),
            icon: const Icon(Icons.refresh_rounded, size: 28),
          ),
        ],
      ),
    );
  }

  Widget _buildMatches(MajedSportFeed? feed) {
    if (feed == null && _loading) {
      return const Center(child: CircularProgressIndicator());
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
          widget.isTv ? 28 : 12,
          4,
          widget.isTv ? 28 : 12,
          26,
        ),
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: feed.matches.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (context, index) => _matchCard(feed.matches[index]),
      ),
    );
  }

  Widget _matchCard(MajedSportMatch match) {
    final isOpening = _openingMatchId == match.id;
    final statusColor = match.status == MajedSportMatchStatus.live
        ? AppColors.accentPrimary
        : match.status == MajedSportMatchStatus.finished
        ? AppColors.textMuted
        : AppColors.accentGold;

    return Card(
      color: AppColors.backgroundElevated,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: isOpening ? null : () => _openMatch(match),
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
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: widget.isTv ? 19 : 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: statusColor.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      match.statusLabel,
                      style: TextStyle(
                        color: statusColor,
                        fontSize: widget.isTv ? 12 : 10,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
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
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                  if (match.league != null) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        match.league!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textDirection: TextDirection.rtl,
                        style: const TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ],
                  const Spacer(),
                  if (isOpening)
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    Icon(
                      Icons.play_circle_fill_rounded,
                      size: widget.isTv ? 29 : 25,
                      color: AppColors.accentPrimary,
                    ),
                ],
              ),
            ],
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
        color: AppColors.backgroundElevated,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.goldHairline.withOpacity(0.35)),
      ),
      child: Text(
        message,
        style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
      ),
    );
  }
}
