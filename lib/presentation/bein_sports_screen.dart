import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_theme.dart';
import '../state/providers.dart';
import '../data/local/bein_playlist_importer.dart';
import 'phone/player/phone_player_screen.dart';
import 'tv/player/tv_player_screen.dart';

class BeinSportsScreen extends ConsumerWidget {
  const BeinSportsScreen({super.key, required this.isTv});
  final bool isTv;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final channels = ref.watch(allChannelsProvider);
    final sections = <(String, String)>[
      ('القنوات الأصلية', 'tp_bein_sports'),
      for (final p in BeinPlaylistImporter.playlists)
        (p.$2, 'tp_bein_playlist_${p.$3}'),
    ];

    return SafeArea(
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          isTv ? 34 : 14,
          isTv ? 28 : 18,
          isTv ? 34 : 14,
          30,
        ),
        children: [
          Row(
            children: [
              const Icon(
                Icons.sports_soccer_rounded,
                color: AppColors.accentPrimary,
                size: 30,
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'beIN SPORTS',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 23,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                '${sections.length} أقسام',
                style: const TextStyle(
                  color: AppColors.accentPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'اختر قائمة لعرض قنواتها وتشغيلها داخل مشغّل آرام',
            style: TextStyle(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 18),
          for (var i = 0; i < sections.length; i++)
            Builder(
              builder: (context) {
                final section = sections[i];
                final count = channels
                    .where((c) => c.transponderId == section.$2)
                    .length;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Card(
                    color: AppColors.backgroundPanel,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(15),
                      side: BorderSide(
                        color: AppColors.goldHairline.withOpacity(.25),
                      ),
                    ),
                    child: ListTile(
                      autofocus: isTv && i == 0,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: isTv ? 22 : 14,
                        vertical: isTv ? 12 : 5,
                      ),
                      leading: CircleAvatar(
                        backgroundColor: const Color(0x222FD3C7),
                        child: Icon(
                          i == 0
                              ? Icons.verified_rounded
                              : Icons.playlist_play_rounded,
                          color: AppColors.accentPrimary,
                        ),
                      ),
                      title: Text(
                        section.$1,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(
                        '$count قناة',
                        style: const TextStyle(color: AppColors.textSecondary),
                      ),
                      trailing: const Icon(
                        Icons.arrow_forward_ios_rounded,
                        color: AppColors.accentPrimary,
                        size: 19,
                      ),
                      onTap: () {
                        Navigator.of(context).push(
                          _premiumRoute<void>(
                            (_) => _BeinPlaylistChannelsScreen(
                              isTv: isTv,
                              title: section.$1,
                              transponderId: section.$2,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

class _BeinPlaylistChannelsScreen extends ConsumerStatefulWidget {
  const _BeinPlaylistChannelsScreen({
    required this.isTv,
    required this.title,
    required this.transponderId,
  });

  final bool isTv;
  final String title;
  final String transponderId;

  @override
  ConsumerState<_BeinPlaylistChannelsScreen> createState() =>
      _BeinPlaylistChannelsScreenState();
}

class _BeinPlaylistChannelsScreenState
    extends ConsumerState<_BeinPlaylistChannelsScreen> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _normalizeChannelSearch(String value) => value
      .toLowerCase()
      .replaceAll('أ', 'ا')
      .replaceAll('إ', 'ا')
      .replaceAll('آ', 'ا')
      .replaceAll('ى', 'ي')
      .replaceAll('ة', 'ه')
      .replaceAll(RegExp(r'[\u064B-\u065F\u0670\u0640]'), '')
      .replaceAll(RegExp(r'[^a-z0-9\u0600-\u06FF]'), '');

  @override
  Widget build(BuildContext context) {
    final channels = ref
        .watch(allChannelsProvider)
        .where((channel) => channel.transponderId == widget.transponderId)
        .toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final query = _normalizeChannelSearch(_searchController.text);
    final visibleChannels = channels.where((channel) {
      if (query.isEmpty) return true;
      return _normalizeChannelSearch(channel.name).contains(query);
    }).toList(growable: false);

    return Scaffold(
      backgroundColor: AppColors.backgroundDeep,
      appBar: AppBar(
        backgroundColor: AppColors.backgroundPanel,
        title: Text(
          widget.title,
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              widget.isTv ? 24 : 14,
              widget.isTv ? 20 : 14,
              widget.isTv ? 24 : 14,
              12,
            ),
            child: TextField(
              controller: _searchController,
              onChanged: (_) => setState(() {}),
              textDirection: TextDirection.rtl,
              textInputAction: TextInputAction.search,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w600,
              ),
              decoration: InputDecoration(
                hintText: 'ابحث عن قناة beIN SPORTS...',
                prefixIcon: const Icon(
                  Icons.search_rounded,
                  color: AppColors.accentPrimary,
                  size: 24,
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
              ),
            ),
          ),
          Expanded(
            child: visibleChannels.isEmpty
                ? _emptySearchState(query.isNotEmpty)
                : ListView.builder(
                    padding: EdgeInsets.fromLTRB(
                      widget.isTv ? 24 : 12,
                      2,
                      widget.isTv ? 24 : 12,
                      24,
                    ),
                    itemCount: visibleChannels.length,
                    itemBuilder: (context, index) {
                      final channel = visibleChannels[index];
                      return TweenAnimationBuilder<double>(
                        key: ValueKey(channel.id),
                        tween: Tween<double>(begin: 0, end: 1),
                        duration: Duration(
                          milliseconds: 230 + (index < 6 ? index * 28 : 168),
                        ),
                        curve: Curves.easeOutCubic,
                        builder: (context, value, child) => Opacity(
                          opacity: value,
                          child: Transform.translate(
                            offset: Offset(0, (1 - value) * 12),
                            child: child,
                          ),
                        ),
                        child: Card(
                          clipBehavior: Clip.antiAlias,
                          color: AppColors.backgroundPanel,
                          margin: const EdgeInsets.only(bottom: 10),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(17),
                            side: BorderSide(
                              color: AppColors.skyHairline.withOpacity(0.24),
                            ),
                          ),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(17),
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => widget.isTv
                                      ? TvPlayerScreen(
                                          initialChannelId: channel.id,
                                        )
                                      : PhonePlayerScreen(
                                          initialChannelId: channel.id,
                                        ),
                                ),
                              );
                            },
                            child: ListTile(
                              autofocus: widget.isTv && index == 0,
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: widget.isTv ? 22 : 14,
                                vertical: widget.isTv ? 10 : 4,
                              ),
                              leading: Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: AppColors.accentMint.withOpacity(0.10),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: AppColors.accentMint.withOpacity(0.16),
                                  ),
                                ),
                                child: const Icon(
                                  Icons.live_tv_rounded,
                                  color: AppColors.accentPrimary,
                                  size: 23,
                                ),
                              ),
                              title: Text(
                                channel.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: AppColors.textPrimary,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              trailing: Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: AppColors.accentPrimary.withOpacity(0.12),
                                  borderRadius: BorderRadius.circular(13),
                                  border: Border.all(
                                    color: AppColors.accentPrimary.withOpacity(0.20),
                                  ),
                                ),
                                child: const Icon(
                                  Icons.play_arrow_rounded,
                                  color: AppColors.accentGold,
                                  size: 26,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _emptySearchState(bool hasQuery) {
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
                  color: AppColors.goldHairline.withOpacity(0.24),
                ),
              ),
              child: Icon(
                hasQuery ? Icons.search_off_rounded : Icons.live_tv_rounded,
                color: AppColors.accentPrimary,
                size: 29,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              hasQuery
                  ? 'لا توجد نتائج مطابقة لبحثك'
                  : 'لا توجد قنوات في هذه القائمة',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13,
                height: 1.5,
              ),
            ),
            if (hasQuery) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () {
                  _searchController.clear();
                  setState(() {});
                },
                icon: const Icon(Icons.close_rounded),
                label: const Text('مسح البحث'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

Route<T> _premiumRoute<T>(WidgetBuilder builder) {
  return PageRouteBuilder<T>(
    pageBuilder: (context, animation, secondaryAnimation) => builder(context),
    transitionDuration: const Duration(milliseconds: 280),
    reverseTransitionDuration: const Duration(milliseconds: 220),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0.035, 0),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}
