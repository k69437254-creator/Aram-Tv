import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/golden_design.dart';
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
    final horizontal = widget.isTv ? 28.0 : 16.0;
    return Scaffold(
      backgroundColor: Golden.bg,
      body: GoldenBackground(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(horizontal, 16, horizontal, 12),
                child: GoldenHeader(
                  title: _sectionTitle,
                  subtitle: 'قنوات ذات روابط بث مباشرة قابلة للتجربة',
                  icon: Icons.sports_rounded,
                  actions: [
                    GoldenIconButton(
                      icon: Icons.refresh_rounded,
                      tooltip: 'تحديث القائمة',
                      onTap: _loading ? null : _loadChannels,
                    ),
                  ],
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(horizontal, 2, horizontal, 12),
                child: TextField(
                  controller: _searchController,
                  onChanged: (value) => setState(() => _query = value),
                  style: const TextStyle(color: Golden.text),
                  cursorColor: Golden.gold,
                  decoration: InputDecoration(
                    hintText: 'ابحث عن قناة أو بلد',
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
                        color: Golden.goldDeep.withOpacity(0.5),
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: const BorderSide(color: Golden.gold),
                    ),
                  ),
                ),
              ),
              if (!_loading && channels.isNotEmpty)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                      horizontal + 2, 0, horizontal + 2, 10),
                  child: GoldenSectionTitle(
                    'القنوات',
                    trailing: Text(
                      '${channels.length} قناة',
                      style: const TextStyle(
                        color: Golden.muted,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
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
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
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

  Widget _channelCard(ArabicSportsChannel channel) {
    final selected = _selectedChannel?.id == channel.id;
    return Container(
      decoration:
          Golden.card(radius: 20, borderOpacity: selected ? 0.95 : 0.55),
      child: Column(
        children: [
          Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () =>
                  setState(() => _selectedChannel = selected ? null : channel),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: widget.isTv ? 18 : 14,
                  vertical: widget.isTv ? 16 : 12,
                ),
                child: Row(
                  children: [
                    Container(
                      width: widget.isTv ? 58 : 50,
                      height: widget.isTv ? 58 : 50,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const RadialGradient(
                          colors: [Color(0xFF4A3512), Golden.panel],
                        ),
                        border: Border.all(
                          color: Golden.gold.withOpacity(0.75),
                          width: 1.2,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Golden.gold.withOpacity(0.18),
                            blurRadius: 14,
                          ),
                        ],
                      ),
                      child: Icon(
                        Icons.live_tv_rounded,
                        color: Golden.gold,
                        size: widget.isTv ? 30 : 25,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            channel.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Golden.text,
                              fontWeight: FontWeight.w900,
                              fontSize: widget.isTv ? 18 : 15,
                              height: 1.25,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Row(
                            children: [
                              const Icon(
                                Icons.public_rounded,
                                size: 14,
                                color: Golden.muted,
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  '${channel.countryName} • ${channel.streams.length} سيرفر',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Golden.muted,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    _goldPlayButton(selected: selected),
                  ],
                ),
              ),
            ),
          ),
          if (selected) _streamChoices(channel),
        ],
      ),
    );
  }

  Widget _goldPlayButton({required bool selected}) {
    final size = widget.isTv ? 47.0 : 40.0;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const RadialGradient(
          colors: [Color(0xFFFFE5A0), Golden.gold, Golden.goldDeep],
        ),
        border: Border.all(color: Golden.goldLight, width: 1.3),
        boxShadow: [
          BoxShadow(color: Golden.gold.withOpacity(0.42), blurRadius: 15),
        ],
      ),
      child: Icon(
        selected ? Icons.expand_less_rounded : Icons.play_arrow_rounded,
        color: const Color(0xFF2A1C05),
        size: widget.isTv ? 30 : 26,
      ),
    );
  }

  Widget _streamChoices(ArabicSportsChannel channel) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Divider(color: Golden.goldDeep.withOpacity(0.35)),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 5),
            child: Text(
              'اختر سيرفر البث',
              style: TextStyle(
                color: Golden.gold,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          for (final stream in channel.streams)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: _playingUrl == null
                      ? () => _playStream(channel, stream)
                      : null,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: Golden.card(radius: 14, borderOpacity: 0.4),
                    child: Row(
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: Golden.goldGradient,
                          ),
                          child: _playingUrl == stream.url
                              ? const Padding(
                                  padding: EdgeInsets.all(8),
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    valueColor: AlwaysStoppedAnimation<Color>(
                                      Color(0xFF2A1C05),
                                    ),
                                  ),
                                )
                              : const Icon(
                                  Icons.play_arrow_rounded,
                                  color: Color(0xFF2A1C05),
                                  size: 20,
                                ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            stream.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: _playingUrl == null
                                  ? Golden.text
                                  : Golden.muted,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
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
              color: Golden.gold.withOpacity(0.7),
            ),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Golden.subtitle(13),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: retry,
              icon: const Icon(Icons.refresh_rounded, color: Golden.gold),
              label: const Text(
                'إعادة المحاولة',
                style: TextStyle(color: Golden.gold),
              ),
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: Golden.goldDeep.withOpacity(0.6)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
