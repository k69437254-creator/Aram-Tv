import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/constants.dart';
import '../broadcast/live_broadcast_screen.dart';
import '../cinema/cinema_screen.dart';
import '../announcements/announcements_screen.dart';
import '../matches/match_guide_screen.dart';
import 'screens/phone_settings_screen.dart';

class PhoneShell extends StatefulWidget {
  const PhoneShell({super.key});

  @override
  State<PhoneShell> createState() => _PhoneShellState();
}

class _PhoneShellState extends State<PhoneShell> {
  int _index = 0;
  double _horizontalDragDistance = 0;

  static const _items = [
    (icon: Icons.sensors_rounded, labelKey: 'live_broadcasts'),
    (icon: Icons.weekend_rounded, labelKey: 'cinema'),
    (icon: Icons.sports_soccer_rounded, labelKey: 'match_schedule'),
    (icon: Icons.campaign_rounded, labelKey: 'announcements'),
    (icon: Icons.settings_rounded, labelKey: 'settings'),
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
    if (FocusManager.instance.primaryFocus?.context?.widget is EditableText)
      return;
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
      const LiveBroadcastScreen(isTv: false),
      const CinemaScreen(isTv: false),
      MatchGuideScreen(isActive: _index == 2),
      const AnnouncementsScreen(),
      const PhoneSettingsScreen(),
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
                    gradient: const RadialGradient(
                      colors: <Color>[Color(0xFF241B0E), Color(0xFF100C07)],
                    ),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: const Color(0xFFC99635).withOpacity(0.65),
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
                    icon: const Directionality(
                      textDirection: TextDirection.ltr,
                      child: Icon(
                        Icons.chevron_left_rounded,
                        size: 24,
                        color: Color(0xFFF0D397),
                      ),
                    ),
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
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[Color(0xF2241B0E), Color(0xF20D0905)],
              ),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                color: const Color(0xFFC99635).withOpacity(0.55),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.38),
                  blurRadius: 25,
                  offset: const Offset(0, 8),
                ),
                BoxShadow(
                  color: const Color(0xFFF0C96A).withOpacity(0.10),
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
                              gradient: active
                                  ? const LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: <Color>[
                                        Color(0xFF4A3512),
                                        Color(0xFF241806),
                                      ],
                                    )
                                  : null,
                              color: active ? null : Colors.transparent,
                              borderRadius: BorderRadius.circular(19),
                              border: Border.all(
                                color: active
                                    ? const Color(0xFFF0C96A).withOpacity(0.85)
                                    : Colors.transparent,
                              ),
                              boxShadow: active
                                  ? <BoxShadow>[
                                      BoxShadow(
                                        color: const Color(0xFFF0C96A)
                                            .withOpacity(0.22),
                                        blurRadius: 16,
                                      ),
                                    ]
                                  : const <BoxShadow>[],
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
                                        ? const Color(0xFFFFD98A)
                                        : const Color(0xFFC9B99A),
                                    size: 23,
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
                                        ? const Color(0xFFFFD98A)
                                        : const Color(0xFFC9B99A),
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
