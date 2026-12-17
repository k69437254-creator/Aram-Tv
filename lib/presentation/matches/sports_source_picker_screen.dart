import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import 'aram_stadium_background.dart';
import 'live_hd_screen.dart';
import 'majed_sport_screen.dart';

/// Both match sources remain behind the existing Aram TV channels entry.
/// This is a presentation-only redesign; source navigation is unchanged.
class SportsSourcePickerScreen extends StatelessWidget {
  const SportsSourcePickerScreen({super.key, this.isTv = false});

  final bool isTv;

  void _openSource(BuildContext context, {required bool second}) {
    if (second) {
      Navigator.of(context).push<void>(
        PageRouteBuilder<void>(
          opaque: true,
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
          pageBuilder: (_, __, ___) => LiveHdScreen(isTv: isTv),
        ),
      );
      return;
    }

    // Keep source one's existing route and playback behavior unchanged.
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => MajedSportScreen(isTv: isTv),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundDeep,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const AramStadiumBackground(),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xC9070B14),
                  Color(0xA8070B14),
                  Color(0x78070B14),
                  Color(0xC9070B14),
                ],
              ),
            ),
          ),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  isTv ? 34 : 22,
                  isTv ? 22 : 15,
                  isTv ? 34 : 22,
                  isTv ? 30 : 22,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight - 37),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _AramBrandHeader(isTv: isTv),
                      SizedBox(height: isTv ? 94 : 78),
                      Text(
                        'اختر مصدر المباريات',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: AppColors.accentGold,
                          fontSize: isTv ? 38 : 30,
                          height: 1.25,
                          fontWeight: FontWeight.w900,
                          shadows: const [
                            Shadow(color: Color(0xAA000000), blurRadius: 18, offset: Offset(0, 3)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'يمكنك العودة إلى هنا لتغيير المصدر في أي وقت.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: isTv ? 17 : 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      Container(
                        height: 1.2,
                        width: 120,
                        margin: EdgeInsets.symmetric(vertical: isTv ? 38 : 29),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Colors.transparent,
                              AppColors.accentGold.withOpacity(.95),
                              Colors.transparent,
                            ],
                          ),
                          boxShadow: [
                            BoxShadow(color: AppColors.accentPrimary.withOpacity(.34), blurRadius: 13),
                          ],
                        ),
                      ),
                      _SourceCard(
                        title: 'المصدر الأول',
                        subtitle: 'قائمة المباريات والبث المباشر',
                        ribbon: 'بث مباشر بجودة عالية',
                        icon: Icons.sports_soccer_rounded,
                        isTv: isTv,
                        primary: true,
                        autofocus: true,
                        onTap: () => _openSource(context, second: false),
                      ),
                      SizedBox(height: isTv ? 30 : 23),
                      _SourceCard(
                        title: 'المصدر الثاني',
                        subtitle: 'قائمة المباريات والبث داخل التطبيق',
                        ribbon: 'مشاهدة داخل التطبيق',
                        icon: Icons.live_tv_rounded,
                        isTv: isTv,
                        primary: false,
                        onTap: () => _openSource(context, second: true),
                      ),
                      SizedBox(height: isTv ? 48 : 35),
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
}

class _AramBrandHeader extends StatelessWidget {
  const _AramBrandHeader({required this.isTv});

  final bool isTv;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              'قنوات آرام',
              style: TextStyle(
                color: AppColors.accentGold,
                fontSize: isTv ? 24 : 20,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 3),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.sensors_rounded, color: AppColors.accentPrimary, size: isTv ? 20 : 17),
                const SizedBox(width: 6),
                Text(
                  'البث الرياضي المباشر',
                  style: TextStyle(color: AppColors.textSecondary, fontSize: isTv ? 15 : 13),
                ),
              ],
            ),
          ],
        ),
        SizedBox(width: isTv ? 15 : 11),
        Container(
          width: isTv ? 64 : 54,
          height: isTv ? 64 : 54,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0x662A2419),
            border: Border.all(color: AppColors.accentGold.withOpacity(.75), width: 1.4),
            boxShadow: [
              BoxShadow(color: AppColors.accentGold.withOpacity(.19), blurRadius: 18),
            ],
          ),
          child: ClipOval(
            child: Image.asset(
              'assets/images/aram_tv_logo.jpg',
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => Icon(
                Icons.shield_moon_rounded,
                color: AppColors.accentGold,
                size: isTv ? 39 : 33,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SourceCard extends StatelessWidget {
  const _SourceCard({
    required this.title,
    required this.subtitle,
    required this.ribbon,
    required this.icon,
    required this.isTv,
    required this.primary,
    required this.onTap,
    this.autofocus = false,
  });

  final String title;
  final String subtitle;
  final String ribbon;
  final IconData icon;
  final bool isTv;
  final bool primary;
  final bool autofocus;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final gold = primary ? AppColors.accentGold : const Color(0xFFB8C2D0);
    final border = primary ? const Color(0xFFD1AE67) : const Color(0xFF8290A2);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(27),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: primary
                  ? const [Color(0xFF393021), Color(0xFF151C29), Color(0xFF101724)]
                  : const [Color(0xFF26303C), Color(0xFF151D2A), Color(0xFF101724)],
            ),
            border: Border.all(color: border.withOpacity(.76), width: 1.35),
            boxShadow: [
              BoxShadow(color: Colors.black.withOpacity(.46), blurRadius: 22, offset: const Offset(0, 11)),
              BoxShadow(color: border.withOpacity(primary ? .19 : .11), blurRadius: 18, spreadRadius: -3),
            ],
          ),
          child: Padding(
            padding: EdgeInsets.all(isTv ? 5 : 4),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(23),
                border: Border.all(color: Colors.white.withOpacity(.10)),
              ),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  autofocus: autofocus,
                  onTap: onTap,
                  borderRadius: BorderRadius.circular(22),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(isTv ? 23 : 17, isTv ? 34 : 30, isTv ? 23 : 17, isTv ? 24 : 20),
                    child: Row(
                      children: [
                        Icon(Icons.chevron_left_rounded, color: gold, size: isTv ? 37 : 32),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                title,
                                textAlign: TextAlign.right,
                                style: TextStyle(color: gold, fontSize: isTv ? 27 : 22, fontWeight: FontWeight.w900),
                              ),
                              const SizedBox(height: 7),
                              Text(
                                subtitle,
                                textAlign: TextAlign.right,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: AppColors.textPrimary.withOpacity(.88), fontSize: isTv ? 17 : 14, height: 1.35),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(width: isTv ? 19 : 13),
                        Container(
                          width: isTv ? 91 : 75,
                          height: isTv ? 91 : 75,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(
                              colors: [gold.withOpacity(.32), const Color(0xFF131B28), const Color(0xFF0B111B)],
                            ),
                            border: Border.all(color: gold.withOpacity(.88), width: 2),
                            boxShadow: [
                              BoxShadow(color: gold.withOpacity(.40), blurRadius: 21, spreadRadius: -3),
                              BoxShadow(color: Colors.black.withOpacity(.55), blurRadius: 10, offset: const Offset(0, 4)),
                            ],
                          ),
                          child: Container(
                            margin: const EdgeInsets.all(5),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(color: gold.withOpacity(.42), width: 1),
                            ),
                            child: Icon(icon, color: gold, size: isTv ? 49 : 40),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          top: -12,
          left: 0,
          right: 0,
          child: Center(
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: isTv ? 29 : 21, vertical: isTv ? 7 : 6),
              decoration: BoxDecoration(
                color: primary ? const Color(0xFFD8B66F) : const Color(0xFF5C6672),
                borderRadius: const BorderRadius.vertical(bottom: Radius.circular(15), top: Radius.circular(5)),
                border: Border.all(color: Colors.white.withOpacity(.32)),
                boxShadow: [BoxShadow(color: gold.withOpacity(.20), blurRadius: 12)],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (primary) ...[
                    Container(width: 6, height: 6, decoration: const BoxDecoration(color: Color(0xFFFFF2C5), shape: BoxShape.circle)),
                    const SizedBox(width: 6),
                  ],
                  Text(
                    ribbon,
                    style: TextStyle(color: const Color(0xFF171A20), fontSize: isTv ? 15 : 13, fontWeight: FontWeight.w900),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (primary)
          Positioned(
            top: isTv ? 20 : 17,
            left: isTv ? 20 : 14,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFF4B3A1F).withOpacity(.88),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.accentGold.withOpacity(.7)),
              ),
              child: const Text('● LIVE', style: TextStyle(color: AppColors.accentGold, fontSize: 10, fontWeight: FontWeight.w900)),
            ),
          ),
      ],
    );
  }
}
