import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/tv_focus.dart';
import '../../data/models/models.dart';
import '../../services/sports/tvevents_match_service.dart';
import '../../state/providers.dart';
import '../phone/player/phone_player_screen.dart';
import '../tv/player/tv_player_screen.dart';

class MatchGuideScreen extends ConsumerStatefulWidget {
  const MatchGuideScreen({super.key, this.isTv = false});

  final bool isTv;

  @override
  ConsumerState<MatchGuideScreen> createState() => _MatchGuideScreenState();
}

class _MatchGuideScreenState extends ConsumerState<MatchGuideScreen> {
  final TvEventsMatchService _service = TvEventsMatchService();
  final TextEditingController _searchController = TextEditingController();
  TvEventsFeed? _feed;
  bool _loading = true;
  String? _error;
  String _statusFilter = 'all';
  final Map<String, bool> _channelHealth = {};
  final Set<String> _checkingChannelIds = {};

  @override
  void initState() {
    super.initState();
    unawaited(_loadMatches());
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadMatches({bool refresh = false}) async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      if (_feed == null) _error = null;
    });
    try {
      final loaded = await _service.load(refresh: refresh);
      if (!mounted) return;
      setState(() {
        _feed = loaded;
        _loading = false;
        _error = loaded.warning;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error =
            'تعذّر تحميل جدول المباريات. تحقق من الإنترنت ثم أعد المحاولة.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(allChannelsProvider);
    final feed = _feed;
    final matches = feed == null
        ? <TvEventsMatch>[]
        : _filterMatches(feed, library);
    final candidateChannels = feed == null
        ? <Channel>[]
        : _candidateChannels(feed, library);
    if (candidateChannels.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_validateChannels(candidateChannels));
      });
    }

    return Scaffold(
      backgroundColor: AppColors.backgroundDeep,
      appBar: widget.isTv
          ? null
          : AppBar(
              title: const Text('المباريات والقنوات الناقلة'),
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
                widget.isTv ? 30 : 14,
                widget.isTv ? 10 : 8,
                widget.isTv ? 30 : 14,
                8,
              ),
              child: TextField(
                controller: _searchController,
                onChanged: (_) => setState(() {}),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'ابحث عن فريق أو بطولة أو قناة متوفرة…',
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
                ],
              ),
            ),
            if (_error != null && feed != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                child: _warningBanner(_error!),
              ),
            _buildLibraryNote(),
            Expanded(child: _buildResults(feed, matches, library)),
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
                  'المباريات والقنوات الناقلة',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  'جدول منتقى للبطولات الأوروبية الأهم · توقيت مكة المكرمة',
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

  Widget _statusChip(String value, String label) {
    return ChoiceChip(
      label: Text(label),
      selected: _statusFilter == value,
      onSelected: (_) => setState(() => _statusFilter = value),
    );
  }

  List<Channel> _candidateChannels(TvEventsFeed feed, List<Channel> library) {
    final candidates = <String, Channel>{};
    for (final match in feed.matches.where(
      TvEventsCompetitionFilter.isRelevant,
    )) {
      for (final channel in TvEventsChannelMatcher.availableChannelsFor(
        match.tvChannels,
        library,
      )) {
        candidates.putIfAbsent(channel.id, () => channel);
      }
    }
    return candidates.values.toList();
  }

  Future<void> _validateChannels(List<Channel> candidates) async {
    final pending = candidates
        .where(
          (channel) =>
              !_channelHealth.containsKey(channel.id) &&
              !_checkingChannelIds.contains(channel.id),
        )
        .toList();
    if (pending.isEmpty || !mounted) return;
    setState(
      () => _checkingChannelIds.addAll(pending.map((channel) => channel.id)),
    );

    // Limit parallel stream checks to avoid opening too many connections at once.
    for (var offset = 0; offset < pending.length; offset += 4) {
      final batch = pending.skip(offset).take(4).toList();
      final results = await Future.wait(
        batch.map(TvEventsChannelMatcher.isStreamHealthy),
      );
      if (!mounted) return;
      setState(() {
        for (var i = 0; i < batch.length; i++) {
          _channelHealth[batch[i].id] = results[i];
          _checkingChannelIds.remove(batch[i].id);
        }
      });
    }
  }

  List<TvEventsMatch> _filterMatches(TvEventsFeed feed, List<Channel> library) {
    final query = TvEventsTeamNames.normalizeSearch(_searchController.text);
    return feed.matches.where((match) {
      if (!TvEventsCompetitionFilter.isRelevant(match)) return false;
      if (_statusFilter != 'all' && match.status != _statusFilter) return false;
      if (query.isEmpty) return true;
      final available = TvEventsChannelMatcher.availableChannelsFor(
        match.tvChannels,
        library,
      ).where((channel) => _channelHealth[channel.id] == true);
      final searchable = <String>[
        ...TvEventsTeamNames.searchTerms(match.homeTeam),
        ...TvEventsTeamNames.searchTerms(match.awayTeam),
        match.league,
        TvEventsCompetitionFilter.arabicLabel(match.league),
        ...available.map((channel) => channel.name),
      ].map(TvEventsTeamNames.normalizeSearch).join(' ');
      return searchable.contains(query);
    }).toList();
  }

  Widget _buildResults(
    TvEventsFeed? feed,
    List<TvEventsMatch> matches,
    List<Channel> library,
  ) {
    if (feed == null && _loading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: AppColors.accentPrimary),
            SizedBox(height: 12),
            Text('جارٍ تحميل جدول المباريات…'),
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
              const SizedBox(height: 12),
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
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(26),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.sports_soccer_rounded,
                size: 42,
                color: AppColors.textMuted,
              ),
              const SizedBox(height: 12),
              Text(
                feed.matches.where(TvEventsCompetitionFilter.isRelevant).isEmpty
                    ? 'لا توجد مباريات ضمن البطولات المحددة حالياً.'
                    : 'لا توجد مباريات تطابق البحث أو حالة المباراة المختارة.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              const Text(
                'القنوات الناقلة لا تظهر إلا إذا تطابق اسمها مع قناة موجودة في مكتبتك.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textMuted, fontSize: 12),
              ),
            ],
          ),
        ),
      );
    }

    final horizontalPadding = widget.isTv ? 30.0 : 12.0;
    final firstMatchWithChannel = matches.indexWhere(
      (match) => TvEventsChannelMatcher.availableChannelsFor(
        match.tvChannels,
        library,
      ).any((channel) => _channelHealth[channel.id] == true),
    );
    return ListView.separated(
      padding: EdgeInsets.fromLTRB(
        horizontalPadding,
        12,
        horizontalPadding,
        18,
      ),
      itemCount: matches.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) => _matchCard(
        matches[index],
        library,
        autofocusFirstChannel: widget.isTv && index == firstMatchWithChannel,
      ),
    );
  }

  Widget _matchCard(
    TvEventsMatch match,
    List<Channel> library, {
    required bool autofocusFirstChannel,
  }) {
    final matchingChannels = TvEventsChannelMatcher.availableChannelsFor(
      match.tvChannels,
      library,
    );
    final availableChannels = matchingChannels
        .where((channel) => _channelHealth[channel.id] == true)
        .toList();
    final checkingChannels = matchingChannels.any(
      (channel) => !_channelHealth.containsKey(channel.id),
    );
    final kickoff = match.kickoffUtc.toUtc().add(const Duration(hours: 3));

    return Container(
      padding: EdgeInsets.all(widget.isTv ? 18 : 14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [Color(0xFF192637), Color(0xFF101722), Color(0xFF0B1019)],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.goldHairline.withOpacity(0.34)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.22),
            blurRadius: 18,
            offset: const Offset(0, 7),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  TvEventsCompetitionFilter.arabicLabel(match.league),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.accentPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _statusBadge(match.status),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  TvEventsTeamNames.arabicName(match.homeTeam),
                  textAlign: TextAlign.start,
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
                padding: const EdgeInsets.symmetric(horizontal: 10),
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
          const SizedBox(height: 9),
          Row(
            children: [
              const Icon(
                Icons.schedule_rounded,
                size: 16,
                color: AppColors.textMuted,
              ),
              const SizedBox(width: 6),
              Text(
                'توقيت مكة: ${_twoDigits(kickoff.hour)}:${_twoDigits(kickoff.minute)}  •  ${_twoDigits(kickoff.day)}/${_twoDigits(kickoff.month)}',
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                ),
              ),
            ],
          ),
          const SizedBox(height: 13),
          const Divider(height: 1, color: Colors.white12),
          const SizedBox(height: 11),
          if (availableChannels.isEmpty)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(
                      Icons.hourglass_top_rounded,
                      color: AppColors.accentGold,
                      size: 17,
                    ),
                    SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        'نعمل على توفير قناة',
                        style: TextStyle(
                          color: AppColors.accentGold,
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                if (checkingChannels) ...[
                  const SizedBox(height: 7),
                  const Row(
                    children: [
                      SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(strokeWidth: 1.7),
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'جارٍ فحص روابط القنوات المطابقة...',
                          style: TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            )
          else ...[
            const Text(
              'القنوات المتوفرة في مكتبتك — اضغط للتشغيل داخل التطبيق',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                for (var i = 0; i < availableChannels.length; i++)
                  _channelButton(
                    availableChannels[i],
                    autofocus: autofocusFirstChannel && i == 0,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _statusBadge(String status) {
    late final String label;
    late final Color color;
    switch (status) {
      case 'live':
        label = 'مباشرة';
        color = AppColors.success;
        break;
      case 'finished':
        label = 'انتهت';
        color = AppColors.textMuted;
        break;
      case 'postponed':
        label = 'مؤجلة';
        color = AppColors.warning;
        break;
      default:
        label = 'قادمة';
        color = AppColors.accentPrimary;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: color.withOpacity(0.4)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w800,
          fontSize: 11,
        ),
      ),
    );
  }

  Widget _channelButton(Channel channel, {required bool autofocus}) {
    final button = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.accentPrimary.withOpacity(0.09),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.accentPrimary.withOpacity(0.44)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.play_circle_fill_rounded,
            color: AppColors.accentPrimary,
            size: 19,
          ),
          const SizedBox(width: 7),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: widget.isTv ? 260 : 180),
            child: Text(
              channel.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
    final onSelect = () => unawaited(_openChannel(channel));

    if (widget.isTv) {
      return FocusableScale(
        autofocus: autofocus,
        onSelect: onSelect,
        borderRadius: 12,
        child: button,
      );
    }
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onSelect,
        borderRadius: BorderRadius.circular(12),
        child: button,
      ),
    );
  }

  Future<void> _openChannel(Channel channel) async {
    FocusManager.instance.primaryFocus?.unfocus();
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => widget.isTv
            ? TvPlayerScreen(initialChannelId: channel.id)
            : PhonePlayerScreen(initialChannelId: channel.id),
      ),
    );
  }

  Widget _warningBanner(String warning) {
    return Container(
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
  }

  Widget _buildLibraryNote() {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        widget.isTv ? 30 : 14,
        8,
        widget.isTv ? 30 : 14,
        4,
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.accentPrimary.withOpacity(0.07),
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: AppColors.accentPrimary.withOpacity(0.22)),
        ),
        child: const Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.info_outline_rounded,
              color: AppColors.accentPrimary,
              size: 18,
            ),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'في حال لم تجد قناة ناقلة محددة للمباراة، استكشف مكتبة القنوات وافحصها بنفسك أثناء بث المباراة Live.',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 11,
                  height: 1.45,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _twoDigits(int value) => value.toString().padLeft(2, '0');
}
