import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../bein_sports_screen.dart';
import '../matches/sports_source_picker_screen.dart';
import 'syria_live_screen.dart';
import 'tv_garden_sports_screen.dart';
import 'oscar_tv_screen.dart';
import '../phone/screens/phone_home_screen.dart';
import '../phone/screens/vip_screen.dart';
import '../tv/screens/tv_home_screen.dart';

enum _BroadcastDestination {
  aramChannels,
  openChannels,
  beinSports,
  vip,
  syriaLive,
  arabSports,
  worldSports,
  oscarTv,
}

class _BroadcastSectionInfo {
  const _BroadcastSectionInfo({
    required this.destination,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accent,
    required this.gradient,
  });

  final _BroadcastDestination destination;
  final String title;
  final String subtitle;
  final IconData icon;
  final Color accent;
  final List<Color> gradient;
}

/// One clean entry point for all live-TV sources on phone and Android TV.
/// Existing screens and player routes are intentionally reused unchanged.
class LiveBroadcastScreen extends StatefulWidget {
  const LiveBroadcastScreen({super.key, required this.isTv});

  final bool isTv;

  @override
  State<LiveBroadcastScreen> createState() => _LiveBroadcastScreenState();
}

class _LiveBroadcastScreenState extends State<LiveBroadcastScreen> {
  _BroadcastDestination? _selectedDestination;

  static const _sections = <_BroadcastSectionInfo>[
    _BroadcastSectionInfo(
      destination: _BroadcastDestination.aramChannels,
      title: 'قنوات آرام',
      subtitle: 'المباريات ومصادر البث الخاصة بآرام',
      icon: Icons.live_tv_rounded,
      accent: Color(0xFFF0D397),
      gradient: [Color(0xFF2B261C), Color(0xFF101722)],
    ),
    _BroadcastSectionInfo(
      destination: _BroadcastDestination.openChannels,
      title: 'القنوات المفتوحة',
      subtitle: 'تصفّح مكتبة القنوات المتاحة',
      icon: Icons.tv_rounded,
      accent: Color(0xFF67D6C4),
      gradient: [Color(0xFF153331), Color(0xFF101722)],
    ),
    _BroadcastSectionInfo(
      destination: _BroadcastDestination.beinSports,
      title: 'beIN SPORTS',
      subtitle: 'قوائم القنوات الرياضية',
      icon: Icons.sports_soccer_rounded,
      accent: Color(0xFFE6C77D),
      gradient: [Color(0xFF302416), Color(0xFF101722)],
    ),
    _BroadcastSectionInfo(
      destination: _BroadcastDestination.vip,
      title: 'VIP',
      subtitle: 'قنوات Yacine TV وسيرفراتها',
      icon: Icons.workspace_premium_rounded,
      accent: Color(0xFFF0D397),
      gradient: [Color(0xFF302416), Color(0xFF171827)],
    ),
    _BroadcastSectionInfo(
      destination: _BroadcastDestination.syriaLive,
      title: 'مباريات سوريا لايف',
      subtitle: 'المباريات المباشرة والقادمة',
      icon: Icons.sports_soccer_rounded,
      accent: Color(0xFFFF8A80),
      gradient: [Color(0xFF311F27), Color(0xFF101722)],
    ),
    _BroadcastSectionInfo(
      destination: _BroadcastDestination.arabSports,
      title: 'قنوات رياضية عربية',
      subtitle: 'قنوات رياضية عربية من TVgarden',
      icon: Icons.sports_rounded,
      accent: Color(0xFF67D6C4),
      gradient: [Color(0xFF153331), Color(0xFF101722)],
    ),
    _BroadcastSectionInfo(
      destination: _BroadcastDestination.worldSports,
      title: 'قنوات رياضية عالمية',
      subtitle: 'قائمة رياضية عالمية عبر TVgarden',
      icon: Icons.public_rounded,
      accent: Color(0xFF93B9FF),
      gradient: [Color(0xFF1B2940), Color(0xFF101722)],
    ),
    _BroadcastSectionInfo(
      destination: _BroadcastDestination.oscarTv,
      title: 'قنوات أوسكار',
      subtitle: 'قنوات أوسكار المباشرة وسيرفراتها',
      icon: Icons.live_tv_rounded,
      accent: Color(0xFF80CBC4),
      gradient: [Color(0xFF173331), Color(0xFF101722)],
    ),
  ];

  void _returnToHub() {
    if (!mounted) return;
    setState(() => _selectedDestination = null);
  }

  Widget _buildDestination(_BroadcastDestination destination) {
    switch (destination) {
      case _BroadcastDestination.aramChannels:
        return SportsSourcePickerScreen(isTv: widget.isTv);
      case _BroadcastDestination.openChannels:
        return widget.isTv ? const TvHomeScreen() : const PhoneHomeScreen();
      case _BroadcastDestination.beinSports:
        return BeinSportsScreen(isTv: widget.isTv);
      case _BroadcastDestination.vip:
        return VipScreen(isTv: widget.isTv, onExit: _returnToHub);
      case _BroadcastDestination.syriaLive:
        return SyriaLiveScreen(isTv: widget.isTv);
      case _BroadcastDestination.arabSports:
        return TvGardenSportsScreen(isTv: widget.isTv, arabicOnly: true);
      case _BroadcastDestination.worldSports:
        return TvGardenSportsScreen(isTv: widget.isTv, arabicOnly: false);
      case _BroadcastDestination.oscarTv:
        return OscarTvScreen(isTv: widget.isTv);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selectedDestination;
    if (selected == _BroadcastDestination.vip) {
      // VIP already has its own toolbar; its back arrow returns to this hub.
      return VipScreen(isTv: widget.isTv, onExit: _returnToHub);
    }
    if (selected != null) {
      return Scaffold(
        backgroundColor: AppColors.backgroundDeep,
        body: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(child: _buildDestination(selected)),
            PositionedDirectional(
              top: 6,
              end: 8,
              child: SafeArea(
                bottom: false,
                child: Material(
                  color: AppColors.backgroundPanel.withOpacity(0.97),
                  shape: const CircleBorder(),
                  child: IconButton(
                    tooltip: 'العودة إلى بث مباشر',
                    onPressed: _returnToHub,
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.backgroundDeep,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 1000;
            return SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                widget.isTv ? 32 : 16,
                widget.isTv ? 28 : 16,
                widget.isTv ? 32 : 16,
                28,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: widget.isTv ? 64 : 52,
                        height: widget.isTv ? 64 : 52,
                        decoration: BoxDecoration(
                          color: AppColors.accentGold.withOpacity(0.12),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppColors.accentGold.withOpacity(0.4),
                          ),
                        ),
                        child: Icon(
                          Icons.live_tv_rounded,
                          color: AppColors.accentGold,
                          size: widget.isTv ? 34 : 28,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'بث مباشر',
                              style: TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: widget.isTv ? 30 : 24,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'اختر القسم الذي تريد مشاهدته',
                              style: TextStyle(
                                color: AppColors.textSecondary,
                                fontSize: widget.isTv ? 16 : 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: widget.isTv ? 30 : 22),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: _sections.length,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: isWide ? 4 : 2,
                      crossAxisSpacing: widget.isTv ? 18 : 12,
                      mainAxisSpacing: widget.isTv ? 18 : 12,
                      childAspectRatio: isWide ? 1.32 : 0.98,
                    ),
                    itemBuilder: (context, index) {
                      final section = _sections[index];
                      return _sectionCard(section);
                    },
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _sectionCard(_BroadcastSectionInfo section) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(widget.isTv ? 22 : 18),
      child: InkWell(
        borderRadius: BorderRadius.circular(widget.isTv ? 22 : 18),
        onTap: () => setState(() => _selectedDestination = section.destination),
        child: Ink(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: AlignmentDirectional.topStart,
              end: AlignmentDirectional.bottomEnd,
              colors: section.gradient,
            ),
            borderRadius: BorderRadius.circular(widget.isTv ? 22 : 18),
            border: Border.all(color: section.accent.withOpacity(0.38)),
          ),
          child: Padding(
            padding: EdgeInsets.all(widget.isTv ? 20 : 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: widget.isTv ? 58 : 46,
                  height: widget.isTv ? 58 : 46,
                  decoration: BoxDecoration(
                    color: section.accent.withOpacity(0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    section.icon,
                    color: section.accent,
                    size: widget.isTv ? 32 : 25,
                  ),
                ),
                const Spacer(),
                Text(
                  section.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: widget.isTv ? 21 : 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  section.subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    height: 1.25,
                    fontSize: widget.isTv ? 14 : 11,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Text(
                      'فتح القسم',
                      style: TextStyle(
                        color: section.accent,
                        fontSize: widget.isTv ? 14 : 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    Icon(
                      Icons.arrow_forward_rounded,
                      color: section.accent,
                      size: widget.isTv ? 22 : 19,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
