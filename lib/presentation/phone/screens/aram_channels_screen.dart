import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/local/aram_server_data.dart';
import '../../../state/providers.dart';
import '../player/phone_player_screen.dart';

/// Dedicated phone tab for the seven configured Aram servers.
class AramChannelsScreen extends ConsumerWidget {
  const AramChannelsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final channels = ref
        .watch(allChannelsProvider)
        .where((channel) => channel.transponderId == AramServerData.transponderId)
        .toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    return SafeArea(
      bottom: false,
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'قنوات آرام',
                    style: TextStyle(
                      fontSize: 23,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '${channels.length} مصادر ضمن القائمة الخاصة',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.backgroundPanel,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: AppColors.goldHairline.withOpacity(0.3),
                  ),
                ),
                child: const Text(
                  'اختر أحد السيرفرات لبدء محاولة التشغيل. قد يختلف التوفر حسب حالة المصدر وشبكة الاتصال.',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                    height: 1.5,
                  ),
                ),
              ),
            ),
          ),
          if (channels.isEmpty)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Center(
                  child: Text(
                    'لم تُحمّل قائمة قنوات آرام بعد. أغلق التطبيق وافتحه مجددًا.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                ),
              ),
            )
          else
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final channel = channels[index];
                  final host = Uri.tryParse(channel.streamUrl)?.host ?? 'مصدر بث';
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFF172433), Color(0xFF0D1420)],
                        ),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: AppColors.goldHairline.withOpacity(0.28),
                        ),
                      ),
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 4,
                        ),
                        leading: Container(
                          width: 48,
                          height: 48,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: AppColors.accentPrimary.withOpacity(0.12),
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(
                              color: AppColors.accentPrimary.withOpacity(0.32),
                            ),
                          ),
                          child: Text(
                            '${index + 1}',
                            style: const TextStyle(
                              color: AppColors.accentPrimary,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        title: Text(
                          channel.name,
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        subtitle: Text(
                          host,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 10,
                          ),
                        ),
                        trailing: const Icon(
                          Icons.play_circle_outline_rounded,
                          color: AppColors.accentGold,
                          size: 29,
                        ),
                        onTap: () {
                          Navigator.of(context).push<void>(
                            MaterialPageRoute<void>(
                              builder: (_) => PhonePlayerScreen(
                                initialChannelId: channel.id,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  );
                },
                childCount: channels.length,
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 110)),
        ],
      ),
    );
  }
}
