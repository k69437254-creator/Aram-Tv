import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/utils/constants.dart';
import '../assistant/aram_assistant_screen.dart';
import '../cinema/cinema_screen.dart';
import '../announcements/announcements_screen.dart';
import '../sports/sports_hub_screen.dart';
import '../../services/assistant/aram_assistant_service.dart';
import '../../services/news/football_news_service.dart';
import 'screens/phone_settings_screen.dart';

class PhoneShell extends StatefulWidget {
  const PhoneShell({super.key});

  @override
  State<PhoneShell> createState() => _PhoneShellState();
}

class _PhoneShellState extends State<PhoneShell> {
  int _index = 0;

  /// Cinema browsing and the entered news section fade the bottom bar out.
  late final Listenable _bottomBarSignals = Listenable.merge(<Listenable>[
    CinemaScreen.phoneBottomBarVisible,
    SportsHubScreen.phoneBottomBarHidden,
  ]);
  double _horizontalDragDistance = 0;

  // رياضة ثم سينما ثم المساعد، وبقية الأقسام كما هي.
  static const _items = [
    (icon: Icons.sports_soccer_rounded, labelKey: 'sports'),
    (icon: Icons.weekend_rounded, labelKey: 'cinema'),
    (icon: Icons.smart_toy_rounded, labelKey: 'assistant'),
    (icon: Icons.campaign_rounded, labelKey: 'announcements'),
    (icon: Icons.settings_rounded, labelKey: 'settings'),
  ];

  @override
  void initState() {
    super.initState();
    // تحديث الأخبار كل دقيقة ما دام التطبيق يعمل، للإشعارات والقسم معاً.
    FootballNewsService.instance.start();
  }

  void _navigateFromAssistant(AssistantDestination destination) {
    switch (destination) {
      case AssistantDestination.sportsLive:
        SportsHubScreen.requestSection(0);
        _selectTab(0);
      case AssistantDestination.matchSchedule:
        SportsHubScreen.requestSection(1);
        _selectTab(0);
      case AssistantDestination.footballNews:
        SportsHubScreen.requestSection(2);
        _selectTab(0);
      case AssistantDestination.cinema:
        _selectTab(1);
      case AssistantDestination.announcements:
        _selectTab(3);
      case AssistantDestination.settings:
        _selectTab(4);
    }
  }

  void _selectTab(int index) {
    if (index < 0 || index >= _items.length) return;
    // Tapping the cinema icon always returns its list to the start,
    // whether switching to it or already on it.
    if (index == 1) CinemaScreen.scrollToTopRequests.value++;
    if (index == _index) return;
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
      SportsHubScreen(isTv: false, isActive: _index == 0),
      const CinemaScreen(isTv: false),
      AramAssistantScreen(isTv: false, onNavigate: _navigateFromAssistant),
      const AnnouncementsScreen(),
      const PhoneSettingsScreen(),
    ];
    // System back: a pushed page above the shell pops normally; on a
    // non-home tab it returns to the home tab; only the home tab exits.
    return PopScope(
      canPop: _index == 0,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _index != 0) _selectTab(0);
      },
      child: Scaffold(
        extendBody: true,
        body: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragStart: _onHorizontalDragStart,
          onHorizontalDragUpdate: _onHorizontalDragUpdate,
          onHorizontalDragEnd: _onHorizontalDragEnd,
          child: IndexedStack(index: _index, children: screens),
        ),
        // داخل المساعد تختفي القوائم السفلية حتى لا تحجب مكان الكتابة؛
        // رجوع الهاتف يعيد لتبويب رياضة وتظهر القوائم من جديد. وفي السينما
        // عند النزول وفي قسم الأخبار المختار تتلاشى دون حجب اللمس.
        bottomNavigationBar: _index == 2
            ? null
            : AnimatedBuilder(
                animation: _bottomBarSignals,
                builder: (context, child) {
                  final hidden = (_index == 1 &&
                          !CinemaScreen.phoneBottomBarVisible.value) ||
                      (_index == 0 &&
                          SportsHubScreen.phoneBottomBarHidden.value);
                  return IgnorePointer(
                    key: const ValueKey<String>('phone-bottom-navigation'),
                    ignoring: hidden,
                    child: ExcludeSemantics(
                      excluding: hidden,
                      child: AnimatedOpacity(
                        opacity: hidden ? 0 : 1,
                        duration: const Duration(milliseconds: 260),
                        curve: Curves.easeOut,
                        child: child,
                      ),
                    ),
                  );
                },
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 7),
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
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 3),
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
                                      duration:
                                          const Duration(milliseconds: 220),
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
                                        color:
                                            active ? null : Colors.transparent,
                                        borderRadius: BorderRadius.circular(19),
                                        border: Border.all(
                                          color: active
                                              ? const Color(0xFFF0C96A)
                                                  .withOpacity(0.85)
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
                                            duration: const Duration(
                                                milliseconds: 180),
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
              ),
      ),
    );
  }
}
