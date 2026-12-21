import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/utils/constants.dart';
import '../assistant/aram_assistant_screen.dart';
import '../cinema/cinema_screen.dart';
import '../shabakaty/shabakaty_screen.dart';
import '../announcements/announcements_screen.dart';
import '../news/news_reader_screen.dart';
import '../sports/sports_hub_screen.dart';
import '../../services/assistant/aram_assistant_service.dart';
import '../../services/news/football_news_service.dart';
import '../../services/sports/match_notifications_service.dart';
import 'screens/phone_settings_screen.dart';

class PhoneShell extends StatefulWidget {
  const PhoneShell({super.key});

  @override
  State<PhoneShell> createState() => _PhoneShellState();
}

class _PhoneShellState extends State<PhoneShell> {
  int _index = 0;

  /// Tabs are built lazily on first visit and then kept alive: building
  /// every tab at startup (cinema catalog load, assistant, announcements
  /// stream/timer, settings) made launch and scrolling heavy for screens
  /// the user may never open. Hidden visited tabs get [TickerMode] off so
  /// their animations do no work while another tab is showing.
  final Set<int> _visitedTabs = <int>{0};

  /// Cinema browsing and the entered news section fade the bottom bar out.
  late final Listenable _bottomBarSignals = Listenable.merge(<Listenable>[
    CinemaScreen.phoneBottomBarVisible,
    ShabakatyScreen.phoneBottomBarVisible,
    SportsHubScreen.phoneBottomBarHidden,
  ]);
  int? _swipePointer;
  Offset _swipeStart = Offset.zero;
  DateTime _swipeStartedAt = DateTime.now();

  // رياضة ثم سينما ثم المساعد، وبقية الأقسام كما هي.
  static const _items = [
    (icon: Icons.sports_soccer_rounded, labelKey: 'sports'),
    (icon: Icons.weekend_rounded, labelKey: 'cinema'),
    (icon: Icons.movie_filter_rounded, labelKey: 'shabakaty'),
    (icon: Icons.smart_toy_rounded, labelKey: 'assistant'),
    (icon: Icons.campaign_rounded, labelKey: 'announcements'),
    (icon: Icons.settings_rounded, labelKey: 'settings'),
  ];

  static const _newsNotificationsChannel =
      MethodChannel('aramtv/news_notifications');

  @override
  void initState() {
    super.initState();
    // تحديث الأخبار كل دقيقة ما دام التطبيق يعمل، للإشعارات والقسم معاً.
    FootballNewsService.instance.start();
    // ضغط إشعار خبر يفتح قارئ الخبر نفسه داخل التطبيق: أثناء
    // التشغيل عبر openNews، وعند الإقلاع البارد باستهلاك المعلّق.
    _newsNotificationsChannel.setMethodCallHandler((call) async {
      if (call.method == 'openNews') {
        await _openNewsFromNotification(call.arguments);
        // مسح المعلّق الأصلي حتى لا يُفتح الخبر مرة ثانية لاحقاً.
        try {
          await _newsNotificationsChannel
              .invokeMethod<dynamic>('consumePendingNewsOpen');
        } catch (_) {}
      }
      return null;
    });
    _consumePendingNewsOpen();
    // إشعارات المباريات الفورية: فحص واجهة متكيّف + جدولة خلفية.
    MatchNotificationsService.instance.start();
  }

  Future<void> _consumePendingNewsOpen() async {
    try {
      final pending = await _newsNotificationsChannel
          .invokeMethod<dynamic>('consumePendingNewsOpen');
      if (pending != null) await _openNewsFromNotification(pending);
    } catch (_) {
      // منصة بلا القناة (اختبار): لا خبر معلّقاً يُفتح.
    }
  }

  Future<void> _openNewsFromNotification(dynamic arguments) async {
    final map = arguments is Map ? arguments : const <dynamic, dynamic>{};
    final newsId = (map['newsId'] ?? '').toString();
    final newsLink = (map['newsLink'] ?? '').toString();
    if (newsId.isEmpty && newsLink.isEmpty) return;
    FootballNewsItem? find() {
      for (final item in FootballNewsService.instance.items) {
        if ((newsId.isNotEmpty && item.id == newsId) ||
            (newsLink.isNotEmpty && item.link == newsLink)) {
          return item;
        }
      }
      return null;
    }

    var item = find();
    if (item == null) {
      // خبر الإشعار قد لا يكون في الكاش بعد: جلب واحد ثم بحث.
      try {
        await FootballNewsService.instance.refresh();
      } catch (_) {}
      item = find();
    }
    if (!mounted) return;
    if (item == null) {
      // لم يعد الخبر في القائمة: قسم الأخبار نفسه، لا صفحة فارغة.
      SportsHubScreen.requestSection(2);
      _selectTab(0, fromAssistant: true);
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => NewsReaderScreen(item: item!),
      ),
    );
  }

  void _navigateFromAssistant(AssistantDestination destination) {
    switch (destination) {
      case AssistantDestination.sportsLive:
        SportsHubScreen.requestSection(0);
        _selectTab(0, fromAssistant: true);
      case AssistantDestination.matchSchedule:
        SportsHubScreen.requestSection(1);
        _selectTab(0, fromAssistant: true);
      case AssistantDestination.footballNews:
        SportsHubScreen.requestSection(2);
        _selectTab(0, fromAssistant: true);
      case AssistantDestination.cinema:
        _selectTab(1);
      case AssistantDestination.announcements:
        _selectTab(4);
      case AssistantDestination.settings:
        _selectTab(5);
    }
  }

  void _selectTab(int index, {bool fromAssistant = false}) {
    if (index < 0 || index >= _items.length) return;
    // Tapping the cinema icon always returns its list to the start,
    // whether switching to it or already on it.
    if (index == 1) CinemaScreen.scrollToTopRequests.value++;
    // الضغط على أيقونة رياضة وهي الحالية يُظهر القوائم الثلاث من جديد؛
    // طلب المساعد لقسم بعينه يدخله مخفي القوائم فلا يُظهرها فوقه.
    if (index == 0 && index == _index && !fromAssistant) {
      SportsHubScreen.requestMenus();
    }
    if (index == _index) return;
    // Hidden TextFields in IndexedStack children must not retain the Android keyboard.
    FocusManager.instance.primaryFocus?.unfocus();
    HapticFeedback.selectionClick();
    setState(() {
      _visitedTabs.add(index);
      _index = index;
    });
  }

  void _onPointerDown(PointerDownEvent event) {
    if (_swipePointer != null) return;
    _swipePointer = event.pointer;
    _swipeStart = event.position;
    _swipeStartedAt = DateTime.now();
  }

  void _onPointerUp(PointerUpEvent event) {
    if (event.pointer != _swipePointer) return;
    _swipePointer = null;
    final delta = event.position - _swipeStart;
    final elapsedMs = DateTime.now().difference(_swipeStartedAt).inMilliseconds;
    final velocityX = elapsedMs > 0 ? delta.dx / elapsedMs * 1000 : 0.0;
    _onHorizontalDragEnd(delta, velocityX);
  }

  void _onPointerCancel(PointerCancelEvent event) {
    if (event.pointer == _swipePointer) _swipePointer = null;
  }

  /// Tab swipe, decided only on release from a clearly horizontal travel,
  /// so it can never steal or block a vertical scroll drag in a tab.
  /// Disabled inside cinema (tab 1) and Shabakaty (tab 2): horizontal
  /// drags there belong to the section's own content and must not switch tabs.
  void _onHorizontalDragEnd(Offset delta, double velocityX) {
    if (_index == 1) return;
    if (_index == 2) return;
    // Search inputs keep full control of horizontal drags while the keyboard is active.
    if (FocusManager.instance.primaryFocus?.context?.widget is EditableText) {
      return;
    }
    if (delta.dx.abs() < delta.dy.abs() * 1.5) return;
    final distance = delta.dx.abs() >= 72 ? delta.dx : velocityX;
    if (velocityX.abs() < 420 && delta.dx.abs() < 72) return;
    final target = distance < 0 ? _index + 1 : _index - 1;
    if (target >= 0 && target < _items.length) _selectTab(target);
  }

  @override
  Widget build(BuildContext context) {
    Widget tab(int index, Widget Function() build) => TickerMode(
          enabled: _index == index,
          child:
              _visitedTabs.contains(index) ? build() : const SizedBox.shrink(),
        );
    final screens = <Widget>[
      tab(0, () => SportsHubScreen(isTv: false, isActive: _index == 0)),
      tab(1, () => CinemaScreen(isTv: false, isActive: _index == 1)),
      tab(2, () => ShabakatyScreen(isTv: false, isActive: _index == 2)),
      tab(
        3,
        () => AramAssistantScreen(
          isTv: false,
          onNavigate: _navigateFromAssistant,
        ),
      ),
      tab(4, () => AnnouncementsScreen(isActive: _index == 4)),
      tab(5, () => const PhoneSettingsScreen()),
    ];
    // System back: a pushed page above the shell pops normally. In cinema
    // with the bottom bar faded out, back first restores the bar (staying
    // in cinema); a further back returns to the home tab; only the home
    // tab exits. The user is never trapped without navigation.
    return PopScope(
      canPop: _index == 0,
      onPopInvokedWithResult: (didPop, result) {
        if (_index == 1 && !CinemaScreen.phoneBottomBarVisible.value) {
          if (!didPop) CinemaScreen.phoneBottomBarVisible.value = true;
        } else if (!didPop && _index != 0) {
          _selectTab(0);
        }
      },
      child: Scaffold(
        extendBody: true,
        body: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: _onPointerDown,
          onPointerUp: _onPointerUp,
          onPointerCancel: _onPointerCancel,
          child: IndexedStack(index: _index, children: screens),
        ),
        // داخل المساعد تختفي القوائم السفلية حتى لا تحجب مكان الكتابة؛
        // رجوع الهاتف يعيد لتبويب رياضة وتظهر القوائم من جديد. وفي السينما
        // عند النزول وفي قسم الأخبار المختار تتلاشى دون حجب اللمس.
        bottomNavigationBar: _index == 3
            ? null
            : AnimatedBuilder(
                animation: _bottomBarSignals,
                builder: (context, child) {
                  final hidden = (_index == 1 &&
                          !CinemaScreen.phoneBottomBarVisible.value) ||
                      (_index == 0 &&
                          SportsHubScreen.phoneBottomBarHidden.value) ||
                      (_index == 2 &&
                          !ShabakatyScreen.phoneBottomBarVisible.value);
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
