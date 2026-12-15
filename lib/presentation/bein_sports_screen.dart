import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_theme.dart';
import '../state/providers.dart';
import 'phone/player/phone_player_screen.dart';
import 'tv/player/tv_player_screen.dart';

class BeinSportsScreen extends ConsumerWidget {
  const BeinSportsScreen({super.key, required this.isTv});
  final bool isTv;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final channels = ref.watch(allChannelsProvider)
        .where((c) => c.transponderId == 'tp_bein_sports')
        .toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return SafeArea(
      child: ListView(
        padding: EdgeInsets.fromLTRB(isTv ? 34 : 14, isTv ? 28 : 18,
            isTv ? 34 : 14, 30),
        children: [
          Row(children: [
            const Icon(Icons.sports_soccer_rounded,
                color: AppColors.accentPrimary, size: 30),
            const SizedBox(width: 12),
            const Expanded(child: Text('beIN SPORTS', style: TextStyle(
              color: AppColors.textPrimary, fontSize: 23,
              fontWeight: FontWeight.w800))),
            Text('${channels.length} قناة', style: const TextStyle(
              color: AppColors.accentPrimary, fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: 8),
          const Text('اختر القناة لبدء التشغيل داخل مشغّل آرام',
              style: TextStyle(color: AppColors.textSecondary)),
          const SizedBox(height: 18),
          if (channels.isEmpty)
            const Center(child: Padding(
              padding: EdgeInsets.all(28),
              child: CircularProgressIndicator()))
          else
            for (final channel in channels)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Card(
                  color: AppColors.backgroundPanel,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(15),
                    side: BorderSide(
                      color: AppColors.goldHairline.withOpacity(.25))),
                  child: ListTile(
                    autofocus: isTv && channel == channels.first,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: isTv ? 22 : 14, vertical: isTv ? 9 : 3),
                    leading: const CircleAvatar(
                      backgroundColor: Color(0x222FD3C7),
                      child: Icon(Icons.live_tv_rounded,
                          color: AppColors.accentPrimary)),
                    title: Text(channel.name, style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w700)),
                    trailing: const Icon(Icons.play_circle_fill_rounded,
                        color: AppColors.accentPrimary, size: 27),
                    onTap: () {
                      Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => isTv
                          ? TvPlayerScreen(initialChannelId: channel.id)
                          : PhonePlayerScreen(initialChannelId: channel.id)));
                    },
                  ),
                ),
              ),
        ],
      ),
    );
  }
}
