import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../assistant/aram_assistant_screen.dart';
import '../assistant/assistant_avatar.dart';
import '../assistant/assistant_nudge.dart';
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
  Timer? _replyNoticeHideTimer;
  String? _replyNoticeText;

  @override
  void initState() {
    super.initState();
    AssistantReplyNotice.latest.addListener(_onAssistantReplyNotice);
  }

  @override
  void dispose() {
    AssistantReplyNotice.latest.removeListener(_onAssistantReplyNotice);
    _replyNoticeHideTimer?.cancel();
    super.dispose();
  }

  /// نتيجة رد المساعد والمستخدم خارج خانته: إشعار داخلي 10 ثوانٍ.
  void _onAssistantReplyNotice() {
    final notice = AssistantReplyNotice.latest.value;
    if (!mounted || notice == null || _index == 2) return;
    setState(() => _replyNoticeText = notice.preview);
    _replyNoticeHideTimer?.cancel();
    _replyNoticeHideTimer = Timer(AssistantReplyNotice.visibleFor, () {
      if (mounted) setState(() => _replyNoticeText = null);
    });
  }

  void _hideReplyNotice() {
    _replyNoticeHideTimer?.cancel();
    if (mounted && _replyNoticeText != null) {
      setState(() => _replyNoticeText = null);
    }
  }

  /// Sections are built lazily on first visit and then kept alive, with
  /// [TickerMode] off while hidden, instead of building all seven
  /// sections (cinema catalog, assistant, EPG, pairing, announcements)
  /// at startup and letting hidden ones keep animating/working.
  final Set<int> _visitedTabs = <int>{0};

  void _selectTab(int index) {
    if (index == 2) _hideReplyNotice();
    setState(() {
      _visitedTabs.add(index);
      _index = index;
    });
  }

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
    Widget tab(int index, Widget Function() build) => TickerMode(
          enabled: _index == index,
          child:
              _visitedTabs.contains(index) ? build() : const SizedBox.shrink(),
        );
    final screens = <Widget>[
      tab(0, () => SportsHubScreen(isTv: true, isActive: _index == 0)),
      tab(1, () => CinemaScreen(isTv: true, isActive: _index == 1)),
      tab(
        2,
        () => AramAssistantScreen(
          isTv: true,
          onNavigate: (destination) {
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
                _selectTab(5);
              case AssistantDestination.settings:
                _selectTab(6);
            }
          },
        ),
      ),
      tab(3, () => const TvEpgScreen()),
      tab(4, () => const TvPairingScreen()),
      tab(5, () => AnnouncementsScreen(isActive: _index == 5)),
      tab(6, () => const TvSettingsScreen()),
    ];
    return PopScope(
      canPop: _index != 2,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _index == 2) _selectTab(0);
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
                child: Stack(
                  children: <Widget>[
                    Positioned.fill(
                      child: IndexedStack(index: _index, children: screens),
                    ),
                    if (_replyNoticeText != null)
                      Positioned(
                        top: 18,
                        left: 0,
                        right: 0,
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: AssistantNudgeBanner(
                            key: ValueKey<String>(
                                'tv-reply-${_replyNoticeText.hashCode}'),
                            message: _replyNoticeText!,
                            visibleFor: AssistantReplyNotice.visibleFor,
                            onTap: () {
                              _hideReplyNotice();
                              _selectTab(2);
                            },
                            onDismissed: _hideReplyNotice,
                          ),
                        ),
                      ),
                  ],
                ),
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
            onTap: () => _selectTab(i),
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
                  if (i == 2)
                    AramAssistantAvatar(size: 26, active: active)
                  else
                    Icon(
                      item.icon,
                      color: active
                          ? AppColors.accentPrimary
                          : AppColors.textMuted,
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
