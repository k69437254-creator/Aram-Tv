import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/constants.dart';
import '../announcements/announcements_screen.dart';
import 'screens/phone_home_screen.dart';
import '../bein_sports_screen.dart';
import '../matches/match_guide_screen.dart';
import '../matches/sports_source_picker_screen.dart';
import 'screens/phone_settings_screen.dart';
import 'screens/studio_hub_screen.dart';

class PhoneShell extends StatefulWidget {
  const PhoneShell({super.key});

  @override
  State<PhoneShell> createState() => _PhoneShellState();
}

class _PhoneShellState extends State<PhoneShell> {
  int _index = 0;
  double _horizontalDragDistance = 0;

  static const _items = [
    (icon: Icons.live_tv_rounded, labelKey: 'majed_sport'),
    (icon: Icons.tv_rounded, labelKey: 'open_channels'),
    (icon: Icons.sports_soccer_rounded, labelKey: 'beIN SPORTS'),
    (icon: Icons.sports_soccer_rounded, labelKey: 'match_schedule'),
    (icon: Icons.settings_rounded, labelKey: 'settings'),
    (icon: Icons.campaign_rounded, labelKey: 'announcements'),
  ];

  void _selectTab(int index) {
    if (index < 0 || index >= _items.length || index == _index) return;
    // Hidden TextFields in IndexedStack children must not retain the Android keyboard.
    FocusManager.instance.primaryFocus?.unfocus();
    HapticFeedback.selectionClick();
    setState(() => _index = index);
  }

  void _onHorizontalDragStart(DragStartDetails details) {
    _horizontalDragDistance = 0;
  }

  void _onHorizontalDragUpdate(DragUpdateDetails details) {
    _horizontalDragDistance += details.delta.dx;
  }

  void _onHorizontalDragEnd(DragEndDetails details) {
    // Search inputs keep full control of horizontal drags while the keyboard is active.
    if (FocusManager.instance.primaryFocus?.context?.widget is EditableText) return;
    final velocity = details.velocity.pixelsPerSecond.dx;
    final distance = _horizontalDragDistance.abs() >= 72
        ? _horizontalDragDistance
        : velocity;
    if (distance.abs() < 420 && _horizontalDragDistance.abs() < 72) return;
    final target = distance < 0 ? _index + 1 : _index - 1;
    if (target >= 0 && target < _items.length) _selectTab(target);
  }

  @override
  Widget build(BuildContext context) {
    final screens = <Widget>[
      const SportsSourcePickerScreen(),
      const PhoneHomeScreen(),
      const BeinSportsScreen(isTv: false),
      MatchGuideScreen(isActive: _index == 3),
      const PhoneSettingsScreen(),
      const AnnouncementsScreen(),
    ];
    return Scaffold(
      extendBody: true,
      body: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragStart: _onHorizontalDragStart,
              onHorizontalDragUpdate: _onHorizontalDragUpdate,
              onHorizontalDragEnd: _onHorizontalDragEnd,
              child: IndexedStack(index: _index, children: screens),
            ),
          ),
          if (_index != 0)
            PositionedDirectional(
              top: 8,
              end: 12,
              child: SafeArea(
                bottom: false,
                child: Container(
                  decoration: BoxDecoration(
                    color: AppColors.backgroundPanel.withOpacity(0.96),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: AppColors.goldHairline.withOpacity(0.40),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.24),
                        blurRadius: 15,
                        offset: const Offset(0, 5),
                      ),
                    ],
                  ),
                  child: IconButton(
                    tooltip: 'الرجوع إلى قنوات آرام',
                    onPressed: () => _selectTab(0),
                    icon: const Icon(Icons.arrow_back_rounded, size: 21),
                  ),
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
            decoration: BoxDecoration(
              color: AppColors.backgroundPanel.withOpacity(0.97),
              borderRadius: BorderRadius.circular(25),
              border: Border.all(
                color: AppColors.goldHairline.withOpacity(0.30),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.38),
                  blurRadius: 25,
                  offset: const Offset(0, 8),
                ),
                BoxShadow(
                  color: AppColors.accentPrimary.withOpacity(0.035),
                  blurRadius: 18,
                  spreadRadius: 1,
                ),
              ],
            ),
            child: Row(
              children: List.generate(_items.length, (i) {
                final item = _items[i];
                final active = i == _index;
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Semantics(
                      button: true,
                      selected: active,
                      label: Strings.of(item.labelKey),
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(18),
                          onTap: () => _selectTab(i),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                            padding: const EdgeInsets.symmetric(
                              vertical: 8,
                              horizontal: 2,
                            ),
                            decoration: BoxDecoration(
                              color: active
                                  ? AppColors.accentPrimary.withOpacity(0.13)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: active
                                    ? AppColors.accentPrimary.withOpacity(0.48)
                                    : Colors.transparent,
                              ),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                AnimatedScale(
                                  scale: active ? 1.05 : 1.0,
                                  duration: const Duration(milliseconds: 180),
                                  child: Icon(
                                    item.icon,
                                    color: active
                                        ? AppColors.accentPrimary
                                        : AppColors.textMuted,
                                    size: 22,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  Strings.of(item.labelKey),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: active
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: active
                                        ? AppColors.accentGold
                                        : AppColors.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
        ),
      ),
    );
  }
}
