import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../assistant/aram_assistant_screen.dart';
import '../cinema/cinema_screen.dart';
import '../announcements/announcements_screen.dart';
import '../sports/sports_hub_screen.dart';
import '../../services/assistant/aram_assistant_service.dart';
import 'screens/tv_epg_screen.dart';
import 'screens/tv_pairing_screen.dart';
import 'screens/tv_settings_screen.dart';

class TvShell extends StatefulWidget {
  const TvShell({super.key});

  @override
  State<TvShell> createState() => _TvShellState();
}

class _TvShellState extends State<TvShell> {
  int _index = 0;
  bool _railExpanded = false;

  static const _items = [
    (icon: Icons.sports_soccer_rounded, label: 'رياضة'),
    (icon: Icons.movie_filter_rounded, label: 'سينما'),
    (icon: Icons.smart_toy_rounded, label: 'المساعد'),
    (icon: Icons.calendar_view_week_rounded, label: 'دليل البرامج'),
    (icon: Icons.phonelink_ring_rounded, label: 'ربط الهاتف'),
    (icon: Icons.campaign_rounded, label: 'الإعلانات'),
    (icon: Icons.settings_rounded, label: 'الإعدادات'),
  ];

  @override
  Widget build(BuildContext context) {
    final screens = <Widget>[
      SportsHubScreen(isTv: true, isActive: _index == 0),
      const CinemaScreen(isTv: true),
      AramAssistantScreen(
        isTv: true,
        onNavigate: (destination) {
          switch (destination) {
            case AssistantDestination.sportsLive:
              SportsHubScreen.requestSection(0);
              setState(() => _index = 0);
            case AssistantDestination.matchSchedule:
              SportsHubScreen.requestSection(1);
              setState(() => _index = 0);
            case AssistantDestination.footballNews:
              SportsHubScreen.requestSection(2);
              setState(() => _index = 0);
            case AssistantDestination.cinema:
              setState(() => _index = 1);
            case AssistantDestination.announcements:
              setState(() => _index = 5);
            case AssistantDestination.settings:
              setState(() => _index = 6);
          }
        },
      ),
      const TvEpgScreen(),
      const TvPairingScreen(),
      const AnnouncementsScreen(),
      const TvSettingsScreen(),
    ];
    return PopScope(
      canPop: _index != 2,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _index == 2) setState(() => _index = 0);
      },
      child: Scaffold(
        backgroundColor: AppColors.backgroundDeep,
        body: FocusTraversalGroup(
          policy: ReadingOrderTraversalPolicy(),
          child: Row(
            children: [
              // داخل المساعد يختفي شريط التنقل الجانبي أيضاً. يبقى ظاهراً في
              // السينما والأخبار حتى لا يفقد الريموت طريقه للتنقل.
              if (_index != 2)
                MouseRegion(
                  onEnter: (_) => setState(() => _railExpanded = true),
                  onExit: (_) => setState(() => _railExpanded = false),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    width: _railExpanded ? 220 : 84,
                    color: AppColors.backgroundPanel,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 28),
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 20),
                          child: Icon(
                            Icons.satellite_alt,
                            color: AppColors.accentPrimary,
                            size: 30,
                          ),
                        ),
                        const SizedBox(height: 18),
                        Expanded(
                          child: SingleChildScrollView(
                            child: Column(
                              children: [
                                for (var i = 0; i < _items.length; i++)
                                  _railItem(i),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              Expanded(
                child: IndexedStack(index: _index, children: screens),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _railItem(int i) {
    final item = _items[i];
    final active = i == _index;
    return Focus(
      onKeyEvent: (node, event) => KeyEventResult.ignored,
      child: Builder(
        builder: (ctx) {
          return InkWell(
            onTap: () => setState(() => _index = i),
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
              decoration: BoxDecoration(
                color: active
                    ? AppColors.accentPrimary.withOpacity(0.16)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
                border:
                    active ? Border.all(color: AppColors.accentPrimary) : null,
              ),
              child: Row(
                children: [
                  Icon(
                    item.icon,
                    color:
                        active ? AppColors.accentPrimary : AppColors.textMuted,
                  ),
                  if (_railExpanded) ...[
                    const SizedBox(width: 12),
                    Text(
                      item.label,
                      style: TextStyle(
                        color: active
                            ? AppColors.accentPrimary
                            : AppColors.textMuted,
                        fontSize: 15,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
