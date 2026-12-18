import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../services/live/live_source_player.dart';
import '../../services/live/oscar_tv_service.dart';

class OscarTvScreen extends ConsumerStatefulWidget {
  const OscarTvScreen({super.key, required this.isTv});

  final bool isTv;

  @override
  ConsumerState<OscarTvScreen> createState() => _OscarTvScreenState();
}

class _OscarTvScreenState extends ConsumerState<OscarTvScreen> {
  final OscarTvService _service = OscarTvService();
  final TextEditingController _searchController = TextEditingController();
  List<OscarTvChannel> _channels = const <OscarTvChannel>[];
  OscarTvChannel? _selectedChannel;
  List<OscarTvStream> _streams = const <OscarTvStream>[];
  bool _loading = false;
  bool _loadingStreams = false;
  String? _error;
  String? _streamError;
  String? _playingUrl;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _loadChannels();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadChannels({bool refreshSource = false}) async {
    setState(() {
      _loading = true;
      _error = null;
      _selectedChannel = null;
      _streams = const <OscarTvStream>[];
      _streamError = null;
    });
    try {
      if (refreshSource) await _service.refreshSource();
      final channels = await _service.fetchChannels();
      if (!mounted) return;
      setState(() {
        _channels = channels;
        if (channels.isEmpty) {
          _error = 'لم يُرجع مصدر أوسكار أي قنوات مباشرة حالياً.';
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = _errorMessage(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<OscarTvChannel> get _filteredChannels {
    final query = _query.trim().toLowerCase();
    if (query.isEmpty) return _channels;
    return _channels
        .where(
          (channel) =>
              channel.name.toLowerCase().contains(query) ||
              channel.frequency.toLowerCase().contains(query),
        )
        .toList(growable: false);
  }

  Future<void> _selectChannel(
    OscarTvChannel channel, {
    bool forceReload = false,
  }) async {
    if (!forceReload &&
        _selectedChannel?.id == channel.id &&
        !_loadingStreams) {
      setState(() {
        _selectedChannel = null;
        _streams = const <OscarTvStream>[];
        _streamError = null;
      });
      return;
    }
    if (_loadingStreams) return;
    setState(() {
      _selectedChannel = channel;
      _streams = const <OscarTvStream>[];
      _streamError = null;
      _loadingStreams = true;
    });
    try {
      final streams = await _service.fetchStreams(channel.id);
      if (!mounted) return;
      setState(() {
        _streams = streams;
        if (streams.isEmpty) {
          _streamError = 'لم يُرجع أوسكار روابط تشغيل لهذه القناة حالياً. جرّب تحديثها لاحقاً.';
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _streamError = _errorMessage(error));
    } finally {
      if (mounted) setState(() => _loadingStreams = false);
    }
  }

  Future<void> _playStream(OscarTvChannel channel, OscarTvStream stream) async {
    if (_playingUrl != null) return;
    setState(() {
      _playingUrl = stream.url;
      _streamError = null;
    });
    try {
      await playLiveSourceStream(
        context: context,
        ref: ref,
        isTv: widget.isTv,
        sourceKey: 'oscar_tv',
        sourceName: 'Oscar TV',
        channelName: channel.name,
        streamUrl: stream.url,
        logoUrl: channel.logoUrl,
        headers: stream.headers,
        // The upstream OscarTvProvider emits M3U8 for every stream
        // except URLs containing .mp4, including index.m3u URLs.
        forceHls: !stream.url.toLowerCase().contains('.mp4'),
      );
    } catch (_) {
      if (mounted) {
        setState(
          () => _streamError = 'تعذّر فتح السيرفر المحدد. اختر سيرفراً آخر.',
        );
      }
    } finally {
      if (mounted) setState(() => _playingUrl = null);
    }
  }

  String _errorMessage(Object error) {
    if (error is OscarTvException) return error.message;
    return 'تعذّر تحميل قنوات أوسكار حالياً. تحقق من الإنترنت ثم أعد المحاولة.';
  }

  @override
  Widget build(BuildContext context) {
    final channels = _filteredChannels;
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
                8,
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.live_tv_rounded,
                    color: AppColors.accentGold,
                    size: widget.isTv ? 32 : 27,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'قنوات أوسكار',
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: widget.isTv ? 25 : 21,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${_channels.length} قناة مباشرة • التشغيل داخل أرام TV',
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: widget.isTv ? 14 : 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'اكتشاف مصدر أوسكار وتحديث القنوات',
                    onPressed: _loading
                        ? null
                        : () => _loadChannels(refreshSource: true),
                    icon: Icon(Icons.sync_rounded, color: AppColors.accentGold),
                  ),
                  IconButton(
                    tooltip: 'تحديث القائمة',
                    onPressed: _loading ? null : _loadChannels,
                    icon: Icon(
                      Icons.refresh_rounded,
                      color: AppColors.accentGold,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
              child: TextField(
                controller: _searchController,
                onChanged: (value) => setState(() => _query = value),
                style: const TextStyle(color: AppColors.textPrimary),
                decoration: InputDecoration(
                  hintText: 'ابحث عن قناة أوسكار',
                  hintStyle: const TextStyle(color: AppColors.textSecondary),
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _query = '');
                          },
                          icon: const Icon(Icons.close_rounded),
                        ),
                  filled: true,
                  fillColor: AppColors.backgroundPanel,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            if (_loading)
              const Expanded(child: Center(child: CircularProgressIndicator()))
            else if (_error != null && _channels.isEmpty)
              Expanded(
                child: _messageState(_error!, retry: () => _loadChannels()),
              )
            else if (channels.isEmpty)
              Expanded(
                child: _messageState(
                  _query.isEmpty
                      ? 'لا توجد قنوات للعرض.'
                      : 'لا توجد نتائج تطابق البحث.',
                  retry: () => _loadChannels(),
                ),
              )
            else
              Expanded(
                child: ListView.separated(
                  padding: EdgeInsets.fromLTRB(
                    widget.isTv ? 24 : 12,
                    2,
                    widget.isTv ? 24 : 12,
                    24,
                  ),
                  itemCount: channels.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, index) =>
                      _channelCard(channels[index]),
                ),
              ),
            if (_error != null && _channels.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                child: Text(
                  _error!,
                  style: const TextStyle(
                    color: Color(0xFFFFA7A7),
                    fontSize: 12,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _channelCard(OscarTvChannel channel) {
    final selected = _selectedChannel?.id == channel.id;
    return Container(
      decoration: BoxDecoration(
        color: AppColors.backgroundPanel,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: selected
              ? AppColors.accentGold.withOpacity(0.65)
              : Colors.white10,
        ),
      ),
      child: Column(
        children: [
          ListTile(
            contentPadding: EdgeInsets.symmetric(
              horizontal: widget.isTv ? 18 : 12,
              vertical: 4,
            ),
            leading: Container(
              width: widget.isTv ? 56 : 46,
              height: widget.isTv ? 56 : 46,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: AppColors.backgroundDeep,
                borderRadius: BorderRadius.circular(12),
              ),
              child: channel.logoUrl == null
                  ? Icon(
                      Icons.live_tv_rounded,
                      color: AppColors.accentGold,
                      size: widget.isTv ? 30 : 24,
                    )
                  : Image.network(
                      channel.logoUrl!,
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => Icon(
                        Icons.live_tv_rounded,
                        color: AppColors.accentGold,
                        size: widget.isTv ? 30 : 24,
                      ),
                    ),
            ),
            title: Text(
              channel.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w800,
                fontSize: widget.isTv ? 18 : 14,
              ),
            ),
            subtitle: channel.frequency.isEmpty
                ? const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text(
                      'قناة مباشرة',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  )
                : Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      channel.frequency,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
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
            onTap: () => _selectChannel(channel),
          ),
          if (selected) _streamChoices(channel),
        ],
      ),
    );
  }

  Widget _streamChoices(OscarTvChannel channel) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Divider(color: Colors.white12),
          if (_loadingStreams)
            const Padding(
              padding: EdgeInsets.all(14),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_streamError != null)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _streamError!,
                    style: const TextStyle(
                      color: Color(0xFFFFA7A7),
                      height: 1.5,
                    ),
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      onPressed: () =>
                          _selectChannel(channel, forceReload: true),
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('إعادة جلب السيرفرات'),
                    ),
                  ),
                ],
              ),
            )
          else ...[
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 5),
              child: Text(
                'اختر سيرفر البث',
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
                  onPressed: _playingUrl == null
                      ? () => _playStream(channel, stream)
                      : null,
                  icon: _playingUrl == stream.url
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
        ],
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
              Icons.live_tv_rounded,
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
