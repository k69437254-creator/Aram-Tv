import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/models.dart';
import '../../../core/utils/constants.dart';
import '../../../state/providers.dart';
import '../../widgets/common_widgets.dart';
import '../player/tv_player_screen.dart';
import '../../phone/screens/vip_screen.dart';

class TvHomeScreen extends ConsumerWidget {
  const TvHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final allChannels = ref
        .watch(allChannelsProvider)
        .where((c) => c.transponderId != 'tp_yacine_vip')
        .toList();
    final channels = allChannels
        .where(
          (c) =>
              c.transponderId != 'tp_bein_sports' &&
              c.transponderId != 'tp_vip_oscar' &&
              c.transponderId != 'tp_vip_yacine',
        )
        .toList();
    final byCategory = <ChannelCategory, List<Channel>>{};
    for (final c in channels) {
      byCategory.putIfAbsent(c.category, () => []).add(c);
    }
    final categoryEntries = byCategory.entries.toList();

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 28),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 36),
            child: Row(
              children: [
                Image.asset(
                  'assets/images/aram_tv_logo.jpg',
                  width: 88,
                  height: 88,
                  fit: BoxFit.contain,
                  semanticLabel: 'ARAM TV',
                ),
                const SizedBox(width: 18),
                Text(
                  AppConstants.appNameAr,
                  style: const TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 36),
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const VipScreen(isTv: true),
                ),
              ),
              child: Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  gradient: const LinearGradient(
                    colors: [Color(0xFF302416), Color(0xFF141A25)],
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                  ),
                  border: Border.all(
                    color: AppColors.accentGold.withOpacity(0.65),
                  ),
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.workspace_premium_rounded,
                      color: AppColors.accentGold,
                      size: 34,
                    ),
                    SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'VIP | Yacine TV',
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'أقسام وقنوات وسيرفرات تشغيل مباشرة',
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: AppColors.accentGold,
                      size: 30,
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 24),
          for (
            var categoryIndex = 0;
            categoryIndex < categoryEntries.length;
            categoryIndex++
          )
            _TvCategoryRow(
              title: categoryEntries[categoryIndex].key.labelAr,
              channels: categoryEntries[categoryIndex].value,
              autofocusFirst: categoryIndex == 0,
            ),
        ],
      ),
    );
  }
}

class _TvCategoryRow extends StatelessWidget {
  const _TvCategoryRow({
    required this.title,
    required this.channels,
    this.autofocusFirst = false,
  });
  final String title;
  final List<Channel> channels;
  final bool autofocusFirst;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 36),
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 190,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 36),
              itemCount: channels.length,
              separatorBuilder: (_, __) => const SizedBox(width: 18),
              itemBuilder: (context, i) {
                final c = channels[i];
                return ChannelCard(
                  channel: c,
                  width: 190,
                  useTvFocus: true,
                  autofocus: autofocusFirst && i == 0,
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => TvPlayerScreen(initialChannelId: c.id),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
