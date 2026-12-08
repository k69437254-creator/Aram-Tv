import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/tv_focus.dart';
import '../../data/models/models.dart';

/// بطاقة قناة تُستخدم في شبكات التصفح على الهاتف والتلفاز، مع هالة إضاءة
/// محيطية ديناميكية (Dynamic Ambient Glow) وشارة FTA واضحة.
class ChannelCard extends StatelessWidget {
  const ChannelCard({
    super.key,
    required this.channel,
    required this.onTap,
    this.useTvFocus = false,
    this.autofocus = false,
    this.width = 150,
  });

  final Channel channel;
  final VoidCallback onTap;
  final bool useTvFocus;
  final bool autofocus;
  final double width;

  @override
  Widget build(BuildContext context) {
    final content = AspectRatio(
      aspectRatio: 1,
      child: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: AppColors.ambientGlow(AppColors.accentPrimary),
              color: AppColors.backgroundElevated,
            ),
          ),
          Center(
            child: channel.logoUrl != null
                ? Image.network(channel.logoUrl!, fit: BoxFit.contain, errorBuilder: (_, __, ___) => _fallbackIcon())
                : _fallbackIcon(),
          ),
          PositionedDirectional(
            top: 6,
            start: 6,
            child: _FtaBadge(),
          ),
          if (channel.isFavorite)
            const PositionedDirectional(
              top: 6,
              end: 6,
              child: Icon(Icons.favorite, size: 16, color: AppColors.accentGold),
            ),
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Colors.black87],
                ),
              ),
              child: Text(
                channel.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ),
          ),
        ],
      ),
    );

    final card = ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: content,
    );

    return SizedBox(
      width: width,
      child: useTvFocus
          ? FocusableScale(onSelect: onTap, autofocus: autofocus, child: card)
          : GestureDetector(onTap: onTap, child: card),
    );
  }

  Widget _fallbackIcon() =>
      const Icon(Icons.live_tv_rounded, color: AppColors.textSecondary, size: 36);
}

class _FtaBadge extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.ftaBadge.withOpacity(0.85),
        borderRadius: BorderRadius.circular(6),
      ),
      child: const Text(
        'مفتوحة',
        style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: Colors.black),
      ),
    );
  }
}

/// بطاقة قمر صناعي (مستخدمة في استوديو الإدارة وفي فلتر التصفح).
class SatelliteTile extends StatelessWidget {
  const SatelliteTile({
    super.key,
    required this.satellite,
    required this.selected,
    required this.onTap,
  });

  final Satellite satellite;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        margin: const EdgeInsets.symmetric(horizontal: 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.accentPrimary.withOpacity(0.18)
              : AppColors.backgroundElevated.withOpacity(0.5),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? AppColors.accentPrimary : Colors.white10,
          ),
        ),
        child: Column(
          children: [
            Text(satellite.name,
                style: TextStyle(
                  color: selected ? AppColors.accentPrimary : AppColors.textPrimary,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                )),
            Text(satellite.orbitalLabel,
                style: AppTypography.tabularNumbers(
                  size: 11,
                  color: AppColors.textMuted,
                )),
          ],
        ),
      ),
    );
  }
}

/// شريط تبديل سريع للقنوات (Zapping Bar) يظهر فوق البث دون الخروج من وضع
/// ملء الشاشة.
class ZappingBar extends StatelessWidget {
  const ZappingBar({
    super.key,
    required this.channels,
    required this.currentChannelId,
    required this.onSelect,
  });

  final List<Channel> channels;
  final String? currentChannelId;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 92,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: channels.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final c = channels[index];
          final isActive = c.id == currentChannelId;
          return SizedBox(
            width: 70,
            child: GestureDetector(
              onTap: () => onSelect(c.id),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: isActive ? AppColors.accentPrimary : Colors.white12,
                    width: isActive ? 2 : 1,
                  ),
                  color: AppColors.backgroundElevated.withOpacity(0.6),
                ),
                child: Center(
                  child: Text(
                    c.name,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: isActive ? AppColors.accentPrimary : AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// شريط دليل البرامج الحي (الآن/القادم) مع نسبة التقدم الزمني.
class NowNextBar extends StatelessWidget {
  const NowNextBar({super.key, this.nowTitle, this.nextTitle, this.progress});

  final String? nowTitle;
  final String? nextTitle;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    if (nowTitle == null) return const SizedBox.shrink();
    return GlassPanel(
      borderRadius: 14,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Icon(Icons.play_circle_fill, size: 16, color: AppColors.accentPrimary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(nowTitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
          if (progress != null) ...[
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 4,
                backgroundColor: Colors.white12,
                valueColor: const AlwaysStoppedAnimation(AppColors.accentPrimary),
              ),
            ),
          ],
          if (nextTitle != null) ...[
            const SizedBox(height: 6),
            Text('التالي: $nextTitle',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
          ],
        ],
      ),
    );
  }
}
