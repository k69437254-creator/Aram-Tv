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
                          MaterialPageRoute<void>(
                            builder: (_) => _BeinPlaylistChannelsScreen(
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

class _BeinPlaylistChannelsScreen extends ConsumerWidget {
  const _BeinPlaylistChannelsScreen({
    required this.isTv,
    required this.title,
    required this.transponderId,
  });

  final bool isTv;
  final String title;
  final String transponderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final channels =
        ref
            .watch(allChannelsProvider)
            .where((c) => c.transponderId == transponderId)
            .toList()
          ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    return Scaffold(
      backgroundColor: AppColors.backgroundDeep,
      appBar: AppBar(
        backgroundColor: AppColors.backgroundPanel,
        title: Text(
          title,
          style: const TextStyle(color: AppColors.textPrimary),
        ),
      ),
      body: channels.isEmpty
          ? const Center(
              child: Text(
                'لا توجد قنوات في هذه القائمة',
                style: TextStyle(color: AppColors.textSecondary),
              ),
            )
          : ListView.builder(
              padding: EdgeInsets.all(isTv ? 24 : 12),
              itemCount: channels.length,
              itemBuilder: (context, index) {
                final channel = channels[index];
                return Card(
                  color: AppColors.backgroundPanel,
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    autofocus: isTv && index == 0,
                    leading: const CircleAvatar(
                      backgroundColor: Color(0x222FD3C7),
                      child: Icon(
                        Icons.live_tv_rounded,
                        color: AppColors.accentPrimary,
                      ),
                    ),
                    title: Text(
                      channel.name,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    trailing: const Icon(
                      Icons.play_circle_fill_rounded,
                      color: AppColors.accentPrimary,
                      size: 27,
                    ),
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => isTv
                              ? TvPlayerScreen(initialChannelId: channel.id)
                              : PhonePlayerScreen(initialChannelId: channel.id),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
    );
  }
}
