import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../services/live/live_source_player.dart';
import '../../services/live/syria_live_service.dart';
import '../widgets/web_stream_resolver_screen.dart';

class SyriaLiveScreen extends ConsumerStatefulWidget {
  const SyriaLiveScreen({super.key, required this.isTv});

  final bool isTv;

  @override
  ConsumerState<SyriaLiveScreen> createState() => _SyriaLiveScreenState();
}

class _SyriaLiveScreenState extends ConsumerState<SyriaLiveScreen> {
  final SyriaLiveService _service = SyriaLiveService();
  String _day = 'today';
  List<SyriaLiveMatch> _matches = const <SyriaLiveMatch>[];
  SyriaLiveMatch? _selectedMatch;
  List<SyriaLiveStream> _streams = const <SyriaLiveStream>[];
  bool _loading = false;
  bool _loadingStreams = false;
  String? _error;
  String? _streamError;
  String? _playingId;

  @override
  void initState() {
    super.initState();
    _loadMatches();
  }

  Future<void> _loadMatches() async {
    setState(() {
      _loading = true;
      _error = null;
      _selectedMatch = null;
      _streams = const <SyriaLiveStream>[];
      _streamError = null;
    });
    try {
      final matches = await _service.fetchMatches(day: _day);
      if (!mounted) return;
      setState(() => _matches = matches);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _selectMatch(
    SyriaLiveMatch match, {
    bool forceReload = false,
  }) async {
    if (_selectedMatch?.id == match.id && _loadingStreams) return;
    if (_selectedMatch?.id == match.id && !_loadingStreams && !forceReload) {
      setState(() {
        _selectedMatch = null;
        _streams = const <SyriaLiveStream>[];
        _streamError = null;
      });
      return;
    }
    setState(() {
      _selectedMatch = match;
      _streams = const <SyriaLiveStream>[];
      _loadingStreams = true;
      _streamError = null;
    });
    try {
      final streams = await _service
          .fetchStreams(match)
          .timeout(
            const Duration(seconds: 45),
            onTimeout: () => throw const SyriaLiveException(
              'انتهت مهلة تحليل صفحات البث بعد 45 ثانية؛ أعد المحاولة.',
            ),
          );
      if (!mounted) return;
      setState(() {
        _streams = streams;
        if (streams.isEmpty) {
          _streamError =
              'لم يُعثر على رابط بث مباشر قابل للتشغيل لهذه المباراة حالياً.';
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _streamError = error.toString());
    } finally {
      if (mounted) setState(() => _loadingStreams = false);
    }
  }

  Future<void> _openBrowserResolver(SyriaLiveMatch match) async {
    try {
      final resolved = await Navigator.of(context).push<WebResolvedMedia>(
        MaterialPageRoute<WebResolvedMedia>(
          builder: (_) => WebStreamResolverScreen(
            title: '${match.title} • Flash',
            initialUrl: match.url,
          ),
        ),
      );
      if (resolved == null || !mounted) return;
      await _playStream(
        match,
        SyriaLiveStream(
          name: resolved.name,
          url: resolved.url,
          headers: resolved.headers,
          forceHls: resolved.name == 'قائمة بث HLS',
        ),
      );
    } catch (error) {
      if (mounted) {
        setState(() => _streamError = 'تعذّر فتح مشغّل المصدر: $error');
      }
    }
  }

  Future<void> _playStream(SyriaLiveMatch match, SyriaLiveStream stream) async {
    if (_playingId != null) return;
    setState(() {
      _playingId = stream.url;
      _streamError = null;
    });
    try {
      await playLiveSourceStream(
        context: context,
        ref: ref,
        isTv: widget.isTv,
        sourceKey: 'syria_live',
        sourceName: 'Flash',
        channelName: '${match.title} • ${stream.name}',
        streamUrl: stream.url,
        logoUrl: match.posterUrl,
        headers: stream.headers,
        forceHls: stream.forceHls,
      );
    } catch (error) {
      if (mounted)
        setState(() => _streamError = 'تعذّر فتح السيرفر المحدد: $error');
    } finally {
      if (mounted) setState(() => _playingId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final headingSize = widget.isTv ? 25.0 : 21.0;
    return Scaffold(
      backgroundColor: AppColors.backgroundDeep,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                widget.isTv ? 28 : 16,
                16,
                widget.isTv ? 28 : 16,
                10,
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.sports_soccer_rounded,
                    color: AppColors.accentGold,
                    size: widget.isTv ? 32 : 27,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Flash',
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: headingSize,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'اختر مباراة ثم اختر أحد سيرفرات البث',
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: widget.isTv ? 14 : 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'تحديث المباريات',
                    onPressed: _loading ? null : _loadMatches,
                    icon: Icon(
                      Icons.refresh_rounded,
                      color: AppColors.accentGold,
                    ),
                  ),
                ],
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Row(
                children: [
                  _dayChip('today', 'مباريات اليوم'),
                  const SizedBox(width: 8),
                  _dayChip('tomorrow', 'مباريات الغد'),
                  const SizedBox(width: 8),
                  _dayChip('yesterday', 'مباريات الأمس'),
                ],
              ),
            ),
            const SizedBox(height: 6),
            if (_loading)
              const Expanded(child: Center(child: CircularProgressIndicator()))
            else if (_error != null)
              Expanded(child: _messageState(_error!, retry: _loadMatches))
            else if (_matches.isEmpty)
              Expanded(
                child: _messageState(
                  'لا توجد مباريات في هذه القائمة حالياً.',
                  retry: _loadMatches,
                ),
              )
            else
              Expanded(
                child: ListView.separated(
                  padding: EdgeInsets.fromLTRB(
                    widget.isTv ? 24 : 12,
                    4,
                    widget.isTv ? 24 : 12,
                    24,
                  ),
                  itemCount: _matches.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 9),
                  itemBuilder: (context, index) => _matchCard(_matches[index]),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _dayChip(String value, String label) {
    final selected = _day == value;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: _loading
          ? null
          : (_) {
              if (_day == value) return;
              setState(() => _day = value);
              _loadMatches();
            },
      selectedColor: AppColors.accentGold.withOpacity(0.2),
      backgroundColor: AppColors.backgroundPanel,
      labelStyle: TextStyle(
        color: selected ? AppColors.accentGold : AppColors.textPrimary,
        fontWeight: FontWeight.w700,
      ),
      side: BorderSide(
        color: selected
            ? AppColors.accentGold.withOpacity(0.7)
            : Colors.white12,
      ),
    );
  }

  Widget _matchCard(SyriaLiveMatch match) {
    final selected = _selectedMatch?.id == match.id;
    final status = switch (match.status) {
      'live' => 'مباشر 🔴',
      'finished' => 'انتهت',
      _ => 'قادمة',
    };
    return Container(
      decoration: BoxDecoration(
        color: AppColors.backgroundPanel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: selected
              ? AppColors.accentGold.withOpacity(0.7)
              : Colors.white10,
        ),
      ),
      child: Column(
        children: [
          ListTile(
            contentPadding: EdgeInsets.symmetric(
              horizontal: widget.isTv ? 18 : 12,
              vertical: 5,
            ),
            leading: _poster(match.posterUrl),
            title: Text(
              match.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w800,
                fontSize: widget.isTv ? 18 : 14,
              ),
            ),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(
                match.timeText.isEmpty ? status : '$status • ${match.timeText}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: match.status == 'live'
                      ? const Color(0xFFFF7777)
                      : AppColors.textSecondary,
                  fontSize: 12,
                ),
              ),
            ),
            trailing: Icon(
              selected
                  ? Icons.expand_less_rounded
                  : Icons.play_circle_outline_rounded,
              color: AppColors.accentGold,
              size: widget.isTv ? 30 : 25,
            ),
            onTap: () => _selectMatch(match),
          ),
          if (selected) _serverPanel(match),
        ],
      ),
    );
  }

  Widget _serverPanel(SyriaLiveMatch match) {
    if (_loadingStreams) {
      return const Padding(
        padding: EdgeInsets.all(18),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_streamError != null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _streamError!,
              style: const TextStyle(color: Color(0xFFFFA7A7), fontSize: 12),
            ),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              children: <Widget>[
                TextButton.icon(
                  onPressed: () => _selectMatch(match, forceReload: true),
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('إعادة المحاولة'),
                ),
                TextButton.icon(
                  onPressed: () => _openBrowserResolver(match),
                  icon: const Icon(Icons.open_in_browser_rounded),
                  label: const Text('فتح صفحة البث داخل أرام'),
                ),
              ],
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Divider(color: Colors.white12),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 5),
            child: Text(
              'سيرفرات البث',
              style: TextStyle(
                color: AppColors.accentGold,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          for (final stream in _streams)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: OutlinedButton.icon(
                onPressed: _playingId == null
                    ? () => _playStream(match, stream)
                    : null,
                icon: _playingId == stream.url
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.play_arrow_rounded),
                label: Text(stream.name),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.textPrimary,
                  side: BorderSide(
                    color: AppColors.accentGold.withOpacity(0.3),
                  ),
                  alignment: Alignment.centerLeft,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _poster(String? url) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: widget.isTv ? 62 : 48,
        height: widget.isTv ? 62 : 48,
        child: url == null || url.isEmpty
            ? Container(
                color: AppColors.backgroundDeep,
                child: Icon(
                  Icons.sports_soccer_rounded,
                  color: AppColors.accentGold,
                  size: widget.isTv ? 30 : 24,
                ),
              )
            : Image.network(
                url,
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => Container(
                  color: AppColors.backgroundDeep,
                  child: Icon(
                    Icons.sports_soccer_rounded,
                    color: AppColors.accentGold,
                  ),
                ),
              ),
      ),
    );
  }

  Widget _messageState(String message, {required VoidCallback retry}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.sports_soccer_rounded,
              size: 42,
              color: AppColors.accentGold.withOpacity(0.7),
            ),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppColors.textSecondary,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: retry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('إعادة المحاولة'),
            ),
          ],
        ),
      ),
    );
  }
}
