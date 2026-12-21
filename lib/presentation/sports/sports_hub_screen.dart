import 'package:flutter/material.dart';

import '../../core/theme/golden_design.dart';
import '../broadcast/live_broadcast_screen.dart';
import '../matches/match_guide_screen.dart';
import '../news/football_news_screen.dart';

/// قسم «رياضة»: يجمع البث المباشر وجدول المباريات والأخبار في مكان واحد،
/// مع إعادة استخدام الشاشات القائمة كما هي دون تغيير وظائفها.
class SportsHubScreen extends StatefulWidget {
  /// طلب خارجي لفتح قسم داخلي محدد (0 بث، 1 جدول، 2 أخبار) من المساعد.
  static final ValueNotifier<int> sectionRequests = ValueNotifier<int>(0);

  /// Phone only: true while the news section is entered (menus hidden), so
  /// the phone shell fades its bottom bar out. Back restores both.
  static final ValueNotifier<bool> phoneBottomBarHidden =
      ValueNotifier<bool>(false);

  /// طلب إظهار القوائم الثلاث (مثلاً عند الضغط على أيقونة رياضة وهي
  /// التبويب الحالي)؛ رجوع الهاتف بعدها يخفيها كحالة الدخول.
  static final ValueNotifier<int> menuShowRequests = ValueNotifier<int>(0);

  static void requestMenus() => menuShowRequests.value++;

  /// Opens a section even when it is already the last requested one, so
  /// re-entering e.g. news from the assistant hides the menus again.
  static void requestSection(int section) {
    final target = section.clamp(0, 2);
    if (sectionRequests.value == target) sectionRequests.value = -1;
    sectionRequests.value = target;
  }

  const SportsHubScreen({super.key, required this.isTv, this.isActive = true});

  final bool isTv;
  final bool isActive;

  @override
  State<SportsHubScreen> createState() => _SportsHubScreenState();
}

class _SportsHubScreenState extends State<SportsHubScreen> {
  int _section = 0;

  /// Sections build lazily on first entry and then stay alive with
  /// [TickerMode] off while hidden: the match guide's refresh timer and
  /// the news section do no work until first opened, and hidden sections
  /// do not animate. (The guide also gates its own timer.)
  final Set<int> _visitedSections = <int>{0};

  /// الدخول إلى رياضة يبدأ والقوائم الثلاث ظاهرة أعلاها. يخفيها
  /// المستخدم بزر رجوع الهاتف أو بالضغط على أحد أزرارها الثلاثة.
  bool _menusVisible = true;

  /// true ما دامت القوائم ظاهرة كحالة دخول/عودة للرئيسية: عندها
  /// رجوع الهاتف يخفيها. بعد إخفائها (رجوعاً أو اختيار قسم) يصبح
  /// false، فالرجوع وهي مخفية يُظهرها للاختيار، والرجوع التالي وهي
  /// ظاهرة يمرّ فيخرج/يعود للرئيسية؛ لا حبس في حلقة إظهار/إخفاء.
  bool _backHidesMenus = true;

  /// طلب قسم من المساعد أثناء وجودنا خارج تبويب رياضة: عند تفعيل
  /// التبويب ندخل القسم المطلوب مخفي القوائم، لا نعيد إظهارها فوقه.
  bool _suppressMenuShowOnActivate = false;

  @override
  void initState() {
    super.initState();
    SportsHubScreen.sectionRequests.addListener(_applySectionRequest);
    SportsHubScreen.menuShowRequests.addListener(_applyMenuShowRequest);
    // Clear any stale signal from a previous hub instance.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _publishPhoneBottomBarHidden();
    });
  }

  void _publishPhoneBottomBarHidden() {
    if (widget.isTv) return;
    SportsHubScreen.phoneBottomBarHidden.value =
        _section == 2 && !_menusVisible;
  }

  void _selectSection(int section) {
    setState(() {
      _visitedSections.add(section);
      _section = section;
      // الضغط على أي زر من القوائم الثلاث يخفيها ويدخل قسمه.
      _menusVisible = false;
      _backHidesMenus = false;
    });
    _publishPhoneBottomBarHidden();
  }

  void _applyMenuShowRequest() {
    if (!mounted || !widget.isActive) return;
    setState(() {
      _menusVisible = true;
      _backHidesMenus = true;
    });
    _publishPhoneBottomBarHidden();
  }

  @override
  void didUpdateWidget(SportsHubScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isActive && widget.isActive) {
      // العودة إلى تبويب رياضة تبدأ بالقوائم الثلاث ظاهرة، إلا إن
      // كان المساعد قد طلب قسماً بعينه للدخول إليه مباشرة.
      if (_suppressMenuShowOnActivate) {
        _suppressMenuShowOnActivate = false;
      } else if (!_menusVisible || !_backHidesMenus) {
        setState(() {
          _menusVisible = true;
          _backHidesMenus = true;
        });
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _publishPhoneBottomBarHidden();
      });
    }
  }

  @override
  void dispose() {
    SportsHubScreen.sectionRequests.removeListener(_applySectionRequest);
    SportsHubScreen.menuShowRequests.removeListener(_applyMenuShowRequest);
    super.dispose();
  }

  void _applySectionRequest() {
    final target = SportsHubScreen.sectionRequests.value.clamp(0, 2);
    if (!widget.isActive) _suppressMenuShowOnActivate = true;
    if (mounted) _selectSection(target);
  }

  static const _sections = <({IconData icon, String label})>[
    (icon: Icons.live_tv_rounded, label: 'البث المباشر'),
    (icon: Icons.sports_soccer_rounded, label: 'جدول المباريات'),
    (icon: Icons.newspaper_rounded, label: 'الأخبار'),
  ];

  @override
  Widget build(BuildContext context) {
    // جدول المباريات المختار: لا رأس رياضة فوقه، شريطه المؤشر هو الأعلى.
    final compactSchedule = _section == 1 && !_menusVisible;
    return PopScope(
      // القوائم ظاهرة كحالة دخول: رجوع الهاتف يخفيها. مخفية داخل قسم:
      // الرجوع يُظهرها (ويعيد القائمة السفلية في الأخبار). ظاهرة بعد
      // إظهارها بالرجوع: الرجوع التالي يمرّ فيخرج/يعود للرئيسية.
      // خارج تبويب رياضة لا نعترض الرجوع حتى لا نحبس تنقل القشرة.
      canPop: !widget.isActive || (_menusVisible && !_backHidesMenus),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || !widget.isActive) return;
        if (_menusVisible && _backHidesMenus) {
          setState(() {
            _menusVisible = false;
            _backHidesMenus = false;
          });
          _publishPhoneBottomBarHidden();
        } else if (!_menusVisible) {
          setState(() => _menusVisible = true);
          _publishPhoneBottomBarHidden();
        }
      },
      child: Scaffold(
        backgroundColor: Golden.bg,
        body: Column(
          children: [
            AnimatedSize(
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: compactSchedule
                  ? const SizedBox.shrink()
                  : SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          widget.isTv ? 32 : 16,
                          widget.isTv ? 20 : 12,
                          widget.isTv ? 32 : 16,
                          10,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            GoldenHeader(
                              title: 'رياضة',
                              // العنوان الفرعي يتبع القسم المختار داخل رياضة.
                              subtitle: switch (_section) {
                                1 => 'جدول المباريات',
                                2 => 'قسم الأخبار',
                                _ => 'قسم البث المباشر',
                              },
                              icon: Icons.sports_soccer_rounded,
                            ),
                            AnimatedSize(
                              duration: const Duration(milliseconds: 280),
                              curve: Curves.easeOutCubic,
                              child: _menusVisible
                                  ? Padding(
                                      padding: const EdgeInsets.only(top: 14),
                                      child: Row(
                                        children: List.generate(
                                            _sections.length, (i) {
                                          final section = _sections[i];
                                          final active = i == _section;
                                          return Expanded(
                                            child: Padding(
                                              padding:
                                                  EdgeInsetsDirectional.only(
                                                end: i == _sections.length - 1
                                                    ? 0
                                                    : 8,
                                              ),
                                              child: Material(
                                                color: Colors.transparent,
                                                child: InkWell(
                                                  borderRadius:
                                                      BorderRadius.circular(16),
                                                  onTap: () =>
                                                      _selectSection(i),
                                                  child: AnimatedContainer(
                                                    duration: const Duration(
                                                        milliseconds: 240),
                                                    curve: Curves.easeOutCubic,
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      vertical: 11,
                                                      horizontal: 4,
                                                    ),
                                                    decoration: BoxDecoration(
                                                      gradient: active
                                                          ? const LinearGradient(
                                                              colors: <Color>[
                                                                Color(
                                                                    0xFF6B4E16),
                                                                Color(
                                                                    0xFF2A1D07),
                                                              ],
                                                            )
                                                          : null,
                                                      color: active
                                                          ? null
                                                          : Colors.white
                                                              .withOpacity(
                                                                  0.03),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              16),
                                                      border: Border.all(
                                                        color: active
                                                            ? Golden.gold
                                                                .withOpacity(
                                                                    0.9)
                                                            : Golden.gold
                                                                .withOpacity(
                                                                    0.28),
                                                      ),
                                                      boxShadow: active
                                                          ? <BoxShadow>[
                                                              BoxShadow(
                                                                color: Golden
                                                                    .gold
                                                                    .withOpacity(
                                                                        0.25),
                                                                blurRadius: 16,
                                                              ),
                                                            ]
                                                          : const <BoxShadow>[],
                                                    ),
                                                    child: Column(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        Icon(
                                                          section.icon,
                                                          size: 21,
                                                          color: active
                                                              ? Golden.goldLight
                                                              : const Color(
                                                                  0xFFC9B99A),
                                                        ),
                                                        const SizedBox(
                                                            height: 5),
                                                        Text(
                                                          section.label,
                                                          maxLines: 1,
                                                          style: TextStyle(
                                                            fontSize: 12,
                                                            fontWeight: active
                                                                ? FontWeight
                                                                    .w900
                                                                : FontWeight
                                                                    .w600,
                                                            color: active
                                                                ? Golden
                                                                    .goldLight
                                                                : const Color(
                                                                    0xFFC9B99A),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          );
                                        }),
                                      ),
                                    )
                                  : const SizedBox.shrink(),
                            ),
                          ],
                        ),
                      ),
                    ),
            ),
            Expanded(
              child: IndexedStack(
                index: _section,
                children: [
                  for (var i = 0; i < 3; i++)
                    TickerMode(
                      enabled: widget.isActive && _section == i,
                      child: !_visitedSections.contains(i)
                          ? const SizedBox.shrink()
                          : switch (i) {
                              0 => LiveBroadcastScreen(isTv: widget.isTv),
                              1 => MatchGuideScreen(
                                  isTv: widget.isTv,
                                  isActive: widget.isActive && _section == 1,
                                ),
                              _ => const FootballNewsScreen(),
                            },
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
