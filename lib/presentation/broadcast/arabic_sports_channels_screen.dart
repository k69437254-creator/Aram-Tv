import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../services/live/live_source_player.dart';
import '../../services/live/arabic_sports_channels_service.dart';

class ArabicSportsChannelsScreen extends ConsumerStatefulWidget {
  const ArabicSportsChannelsScreen({
    super.key,
    required this.isTv,
    required this.arabicOnly,
  });

  final bool isTv;
  final bool arabicOnly;

  @override
  ConsumerState<ArabicSportsChannelsScreen> createState() =>
      _ArabicSportsChannelsScreenState();
}

class _ArabicSportsChannelsScreenState
    extends ConsumerState<ArabicSportsChannelsScreen> {
  final ArabicSportsChannelsService _service = ArabicSportsChannelsService();
  final TextEditingController _searchController = TextEditingController();
  List<ArabicSportsChannel> _channels = const <ArabicSportsChannel>[];
  ArabicSportsChannel? _selectedChannel;
  bool _loading = false;
  String? _error;
  String? _playingUrl;
  String _query = '';

  String get _sectionTitle =>
      widget.arabicOnly ? 'قنوات رياضية عربية' : 'قنوات رياضية عالمية';
  String get _sourceKey =>
      widget.arabicOnly ? 'tvgarden_arabic_sports' : 'tvgarden_world_sports';
  String get _sourceName =>
      widget.arabicOnly ? 'قنوات رياضية عربية' : 'قنوات رياضية عربية';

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

  Future<void> _loadChannels() async {
    setState(() {
      _loading = true;
      _error = null;
      _selectedChannel = null;
    });
    try {
      final channels = await _service.fetchChannels(
        arabicOnly: widget.arabicOnly,
      );
      if (!mounted) return;
      setState(() => _channels = channels);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<ArabicSportsChannel> get _filteredChannels {
    final query = _query.trim().toLowerCase();
    if (query.isEmpty) return _channels;
    return _channels
        .where(
          (channel) =>
              channel.name.toLowerCase().contains(query) ||
              channel.countryName.toLowerCase().contains(query) ||
              channel.countryCode.toLowerCase().contains(query),
        )
        .toList(growable: false);
  }

  Future<void> _playStream(
    ArabicSportsChannel channel,
    ArabicSportsStream stream,
  ) async {
    if (_playingUrl != null) return;
    setState(() {
      _playingUrl = stream.url;
      _error = null;
    });
    try {
      await playLiveSourceStream(
        context: context,
        ref: ref,
        isTv: widget.isTv,
        sourceKey: _sourceKey,
        sourceName: _sourceName,
        channelName: channel.name,
        streamUrl: stream.url,
        headers: stream.headers,
      );
    } catch (error) {
      if (mounted) setState(() => _error = 'تعذّر فتح القناة المحددة: $error');
    } finally {
      if (mounted) setState(() => _playingUrl = null);
    }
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
                    Icons.sports_rounded,
                    color: AppColors.accentGold,
                    size: widget.isTv ? 32 : 27,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _sectionTitle,
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: widget.isTv ? 25 : 21,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'قنوات ذات روابط بث مباشرة قابلة للتجربة',
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: widget.isTv ? 14 : 12,
                          ),
                        ),
                      ],
                    ),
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
                  hintText: 'ابحث عن قناة أو بلد',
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
              Expanded(child: _messageState(_error!, retry: _loadChannels))
            else if (channels.isEmpty)
              Expanded(
                child: _messageState(
                  _query.isEmpty
                      ? 'لا توجد قنوات رياضية قابلة للتشغيل في هذا التصنيف.'
                      : 'لا توجد نتائج تطابق البحث.',
                  retry: _loadChannels,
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

  Widget _channelCard(ArabicSportsChannel channel) {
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
              decoration: BoxDecoration(
                color: AppColors.backgroundDeep,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                Icons.live_tv_rounded,
                color: AppColors.accentGold,
                size: widget.isTv ? 30 : 24,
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
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '${channel.countryName} • ${channel.streams.length} سيرفر',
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
            onTap: () =>
                setState(() => _selectedChannel = selected ? null : channel),
          ),
          if (selected) _streamChoices(channel),
        ],
      ),
    );
  }

  Widget _streamChoices(ArabicSportsChannel channel) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Divider(color: Colors.white12),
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
          for (final stream in channel.streams)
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
              Icons.sports_rounded,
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
