import 'package:flutter/material.dart';

import '../../core/theme/golden_design.dart';
import '../bein_sports_screen.dart';
import '../matches/sports_source_picker_screen.dart';
import 'syria_live_screen.dart';
import 'arabic_sports_channels_screen.dart';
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
  oscarTv,
}

class _BroadcastSectionInfo {
  const _BroadcastSectionInfo({
    required this.destination,
    required this.title,
    required this.subtitle,
    required this.icon,
  });

  final _BroadcastDestination destination;
  final String title;
  final String subtitle;
  final IconData icon;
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

  // الصدارة لـbeIN SPORTS وVIP3، و«قنوات آرام» وVIP2 المقفلتان
  // في الأسفل جداً مع بقاء قفلهما ورسالته دون حذف محتواهما.
  static const _sections = <_BroadcastSectionInfo>[
    _BroadcastSectionInfo(
      destination: _BroadcastDestination.beinSports,
      title: 'beIN SPORTS',
      subtitle: 'قوائم القنوات الرياضية',
      icon: Icons.live_tv_rounded,
    ),
    _BroadcastSectionInfo(
      destination: _BroadcastDestination.oscarTv,
      title: 'VIP3',
      subtitle: 'قنوات مباشرة وسيرفراتها',
      icon: Icons.live_tv_rounded,
    ),
    _BroadcastSectionInfo(
      destination: _BroadcastDestination.openChannels,
      title: 'القنوات المفتوحة',
      subtitle: 'تصفّح مكتبة القنوات المتاحة',
      icon: Icons.live_tv_rounded,
    ),
    _BroadcastSectionInfo(
      destination: _BroadcastDestination.syriaLive,
      title: 'Flash',
      subtitle: 'المباريات المباشرة والقادمة',
      icon: Icons.live_tv_rounded,
    ),
    _BroadcastSectionInfo(
      destination: _BroadcastDestination.arabSports,
      title: 'قنوات رياضية عربية',
      subtitle: 'قنوات رياضية عربية مباشرة',
      icon: Icons.live_tv_rounded,
    ),
    _BroadcastSectionInfo(
      destination: _BroadcastDestination.aramChannels,
      title: 'قنوات آرام',
      subtitle: 'المباريات ومصادر البث الخاصة بآرام',
      icon: Icons.live_tv_rounded,
    ),
    _BroadcastSectionInfo(
      destination: _BroadcastDestination.vip,
      title: 'VIP2',
      subtitle: 'قنوات مباشرة وسيرفراتها',
      icon: Icons.live_tv_rounded,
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
        return ArabicSportsChannelsScreen(isTv: widget.isTv, arabicOnly: true);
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
      // No visible back arrow over any broadcast section; the phone's
      // system back button steps back to this hub instead of exiting.
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop) _returnToHub();
        },
        child: Scaffold(
          backgroundColor: Golden.bg,
          body: _buildDestination(selected),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Golden.bg,
      body: GoldenBackground(
        child: SafeArea(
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
                    const GoldenHeader(
                      title: 'بث مباشر',
                      subtitle: 'اختر القسم الذي تريد مشاهدته',
                      icon: Icons.live_tv_rounded,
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
      ),
    );
  }

  Widget _sectionCard(_BroadcastSectionInfo section) {
    final radius = widget.isTv ? 22.0 : 18.0;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(radius),
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        onTap: () {
          // «قنوات آرام» وVIP2 مقفلتان مؤقتاً للصيانة بنفس الرسالة
          // ودون حذف محتواهما.
          if (section.destination == _BroadcastDestination.aramChannels ||
              section.destination == _BroadcastDestination.vip) {
            showDialog<void>(
              context: context,
              builder: (dialogContext) => AlertDialog(
                backgroundColor: const Color(0xFF171006),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                  side: BorderSide(color: Golden.gold.withOpacity(0.55)),
                ),
                icon:
                    Icon(Icons.lock_rounded, color: Golden.goldLight, size: 34),
                content: const Text(
                  'تم قفل هذا القسم مؤقتًا من قبل المطور لغرض الصيانة، يُفتح لاحقًا',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: Color(0xFFFFE9B0),
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      height: 1.6),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    child: const Text('حسناً',
                        style: TextStyle(color: Golden.gold)),
                  ),
                ],
              ),
            );
            return;
          }
          setState(() => _selectedDestination = section.destination);
        },
        child: Ink(
          decoration: Golden.card(radius: radius),
          child: Padding(
            padding: EdgeInsets.all(widget.isTv ? 20 : 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: widget.isTv ? 58 : 46,
                  height: widget.isTv ? 58 : 46,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const RadialGradient(
                      colors: <Color>[Color(0xFF4A3512), Color(0xFF171006)],
                    ),
                    border: Border.all(
                      color: Golden.gold.withOpacity(0.8),
                      width: 1.3,
                    ),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: Golden.gold.withOpacity(0.28),
                        blurRadius: 18,
                      ),
                    ],
                  ),
                  child: Icon(
                    section.icon,
                    color: Golden.goldLight,
                    size: widget.isTv ? 32 : 25,
                  ),
                ),
                const Spacer(),
                GoldenText(
                  section.title,
                  maxLines: 1,
                  style: Golden.title(widget.isTv ? 21 : 16),
                ),
                const SizedBox(height: 6),
                Text(
                  section.subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Golden.subtitle(widget.isTv ? 14 : 11),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Text(
                      'فتح القسم',
                      style: TextStyle(
                        color: Golden.gold,
                        fontSize: widget.isTv ? 14 : 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const Spacer(),
                    Icon(
                      Icons.arrow_forward_rounded,
                      color: Golden.gold,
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
