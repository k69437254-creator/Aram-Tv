import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/image_cache_sizing.dart';
import '../../core/utils/tv_focus.dart';
import '../../data/models/models.dart';

/// بطاقة قناة موحدة بلمعة ذهبية خفيفة؛ يحافظ النقر على سلوكه الأصلي.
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
    final card = Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(19),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1B2938), Color(0xFF0D1420)],
        ),
        border: Border.all(color: AppColors.goldHairline.withOpacity(0.28)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.20),
            blurRadius: 16,
            offset: const Offset(0, 7),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: AspectRatio(
          aspectRatio: 1,
          child: Stack(
            fit: StackFit.expand,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: AppColors.ambientGlow(AppColors.accentPrimary),
                ),
              ),
              Center(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 24, 12, 24),
                  child: channel.logoUrl != null
                      ? Image.network(
                          channel.logoUrl!,
                          cacheWidth: imageCacheWidthFor(
                            context,
                            width - 24,
                          ),
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => _fallbackIcon(),
                        )
                      : _fallbackIcon(),
                ),
              ),
              PositionedDirectional(
                top: 9,
                start: 9,
                child: _FtaBadge(),
              ),
              if (channel.isFavorite)
                const PositionedDirectional(
                  top: 9,
                  end: 9,
                  child: Icon(Icons.favorite_rounded, size: 16, color: AppColors.accentGold),
                ),
              PositionedDirectional(
                bottom: 0,
                start: 0,
                end: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 9),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.transparent, Color(0xF5070A10)],
                    ),
                  ),
                  child: Text(
                    channel.name,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return SizedBox(
      width: width,
      child: useTvFocus
          ? FocusableScale(onSelect: onTap, autofocus: autofocus, child: card)
          : GestureDetector(onTap: onTap, child: card),
    );
  }

  Widget _fallbackIcon() => const Icon(
        Icons.live_tv_rounded,
        color: AppColors.accentGold,
        size: 36,
      );
}

class _FtaBadge extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.accentPrimary.withOpacity(0.94),
        borderRadius: BorderRadius.circular(7),
        boxShadow: [
          BoxShadow(color: Colors.black.withOpacity(0.18), blurRadius: 7),
        ],
      ),
      child: const Text(
        'مفتوحة',
        style: TextStyle(
          fontSize: 9,
          height: 1.1,
          fontWeight: FontWeight.w800,
          color: AppColors.backgroundDeep,
        ),
      ),
    );
  }
}
/// بطاقة اختيار القمر، مع مؤشر واضح للعنصر المحدد.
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
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(15),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 190),
          curve: Curves.easeOutCubic,
          margin: const EdgeInsets.symmetric(horizontal: 4),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          decoration: BoxDecoration(
            color: selected ? null : AppColors.backgroundElevated.withOpacity(0.68),
            gradient: selected
                ? LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      AppColors.accentPrimary.withOpacity(0.20),
                      AppColors.backgroundElevated.withOpacity(0.94),
                    ],
                  )
                : null,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(
              color: selected
                  ? AppColors.accentPrimary.withOpacity(0.88)
                  : Colors.white.withOpacity(0.09),
              width: selected ? 1.25 : 1,
            ),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: AppColors.accentPrimary.withOpacity(0.10),
                      blurRadius: 12,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : const [],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                satellite.name,
                style: TextStyle(
                  color: selected ? AppColors.accentGold : AppColors.textPrimary,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                satellite.orbitalLabel,
                style: AppTypography.tabularNumbers(
                  size: 10,
                  weight: FontWeight.w500,
                  color: selected ? AppColors.accentPrimary : AppColors.textMuted,
                ),
              ),
            ],
          ),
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
