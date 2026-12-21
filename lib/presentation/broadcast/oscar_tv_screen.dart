import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/golden_design.dart';
import '../../core/utils/image_cache_sizing.dart';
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
          _error = 'لم يُرجع المصدر أي قنوات مباشرة حالياً.';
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
          _streamError =
              'لم يُرجع المصدر روابط تشغيل لهذه القناة حالياً. جرّب تحديثها لاحقاً.';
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
        sourceName: 'VIP3',
        channelName: channel.name,
        streamUrl: stream.url,
        logoUrl: channel.logoUrl,
        headers: stream.headers,
        // This source's provider marks every non-MP4 live link as HLS.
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

  /// Display-only guard so a literal "null" from the source is never shown
  /// as a channel name/description. Data and playback are untouched.
  String _displayText(String? value, String fallback) {
    final text = value?.trim() ?? '';
    if (text.isEmpty || text.toLowerCase() == 'null') return fallback;
    return text;
  }

  String _errorMessage(Object error) {
    if (error is OscarTvException) return error.message;
    return 'تعذّر تحميل القنوات حالياً. تحقق من الإنترنت ثم أعد المحاولة.';
  }

  @override
  Widget build(BuildContext context) {
    final channels = _filteredChannels;
    return Scaffold(
      backgroundColor: Golden.bg,
      body: GoldenBackground(
        child: SafeArea(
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
                child: GoldenHeader(
                  title: 'قنوات VIP3',
                  subtitle:
                      '${_channels.length} قناة مباشرة • التشغيل داخل أرام TV',
                  icon: Icons.live_tv_rounded,
                  actions: [
                    GoldenIconButton(
                      icon: Icons.sync_rounded,
                      tooltip: 'تحديث مصدر القنوات',
                      onTap: _loading
                          ? null
                          : () => _loadChannels(refreshSource: true),
                    ),
                    GoldenIconButton(
                      icon: Icons.refresh_rounded,
                      tooltip: 'تحديث القائمة',
                      onTap: _loading ? null : _loadChannels,
                    ),
                  ],
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  widget.isTv ? 24 : 14,
                  4,
                  widget.isTv ? 24 : 14,
                  10,
                ),
                child: TextField(
                  controller: _searchController,
                  onChanged: (value) => setState(() => _query = value),
                  cursorColor: Golden.gold,
                  style: const TextStyle(color: Golden.text),
                  decoration: InputDecoration(
                    hintText: 'ابحث عن قناة',
                    hintStyle: const TextStyle(color: Golden.muted),
                    prefixIcon: const Icon(
                      Icons.search_rounded,
                      color: Golden.gold,
                    ),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _query = '');
                            },
                            icon: const Icon(
                              Icons.close_rounded,
                              color: Golden.gold,
                            ),
                          ),
                    filled: true,
                    fillColor: Golden.panel.withOpacity(0.85),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide(
                        color: Golden.goldDeep.withOpacity(0.55),
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: const BorderSide(
                        color: Golden.gold,
                        width: 1.4,
                      ),
                    ),
                  ),
                ),
              ),
              if (_loading)
                const Expanded(
                  child: Center(
                    child: CircularProgressIndicator(color: Golden.gold),
                  ),
                )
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
      ),
    );
  }

  Widget _channelCard(OscarTvChannel channel) {
    final selected = _selectedChannel?.id == channel.id;
    final logo = channel.logoUrl?.trim();
    final hasLogo =
        logo != null && logo.isNotEmpty && logo.toLowerCase() != 'null';
    final frequency = _displayText(channel.frequency, '');
    final fallbackIcon = Icon(
      Icons.live_tv_rounded,
      color: Golden.gold,
      size: widget.isTv ? 30 : 24,
    );
    return Container(
      decoration: Golden.card(
        radius: 18,
        borderOpacity: selected ? 0.9 : 0.45,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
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
                  gradient: const RadialGradient(
                    colors: <Color>[Color(0xFF4A3512), Golden.panel],
                  ),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: Golden.goldDeep.withOpacity(0.55),
                  ),
                ),
                child: !hasLogo
                    ? fallbackIcon
                    : Image.network(
                        logo,
                        cacheWidth: imageCacheWidthFor(
                          context,
                          widget.isTv ? 56 : 46,
                        ),
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => fallbackIcon,
                      ),
              ),
              title: Text(
                _displayText(channel.name, 'قناة مباشرة'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Golden.title(widget.isTv ? 18 : 14),
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  children: [
                    Icon(
                      frequency.isEmpty
                          ? Icons.live_tv_rounded
                          : Icons.satellite_alt_rounded,
                      color: Golden.gold,
                      size: 14,
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        frequency.isEmpty ? 'قناة مباشرة' : frequency,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Golden.subtitle(12),
                      ),
                    ),
                  ],
                ),
              ),
              trailing: Icon(
                selected
                    ? Icons.expand_less_rounded
                    : Icons.play_circle_outline_rounded,
                color: Golden.gold,
                size: widget.isTv ? 30 : 25,
              ),
              onTap: () => _selectChannel(channel),
            ),
            if (selected) _streamChoices(channel),
          ],
        ),
      ),
    );
  }

  Widget _streamChoices(OscarTvChannel channel) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Divider(color: Golden.goldDeep.withOpacity(0.35)),
          if (_loadingStreams)
            const Padding(
              padding: EdgeInsets.all(14),
              child: Center(
                child: CircularProgressIndicator(color: Golden.gold),
              ),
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
                      style: TextButton.styleFrom(
                        foregroundColor: Golden.goldLight,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else ...[
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Icon(
                    Icons.auto_awesome_rounded,
                    color: Golden.gold,
                    size: 17,
                  ),
                  SizedBox(width: 6),
                  Text(
                    'اختر سيرفر البث',
                    style: TextStyle(
                      color: Golden.goldLight,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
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
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Golden.gold,
                          ),
                        )
                      : const Icon(
                          Icons.play_arrow_rounded,
                          color: Golden.gold,
                        ),
                  label: Text(_displayText(stream.name, 'سيرفر تشغيل')),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Golden.text,
                    backgroundColor: Golden.panel.withOpacity(0.6),
                    side: BorderSide(
                      color: Golden.goldDeep.withOpacity(0.55),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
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
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 22),
          decoration: Golden.card(radius: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.live_tv_rounded,
                size: 42,
                color: Golden.gold,
              ),
              const SizedBox(height: 12),
              Text(
                message,
                textAlign: TextAlign.center,
                style: Golden.subtitle(13.5),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: retry,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('إعادة المحاولة'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Golden.goldLight,
                  side: BorderSide(color: Golden.goldDeep.withOpacity(0.7)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
