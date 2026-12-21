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

  const SportsHubScreen({super.key, required this.isTv, this.isActive = true});

  final bool isTv;
  final bool isActive;

  @override
  State<SportsHubScreen> createState() => _SportsHubScreenState();
}

class _SportsHubScreenState extends State<SportsHubScreen> {
  int _section = 0;

  /// قوائم رأس الرياضة الثلاث ظاهرة حتى يختار المستخدم قسماً،
  /// ثم تختفي ويعود إليها بزر رجوع الهاتف.
  bool _menusVisible = true;

  @override
  void initState() {
    super.initState();
    SportsHubScreen.sectionRequests.addListener(_applySectionRequest);
  }

  @override
  void dispose() {
    SportsHubScreen.sectionRequests.removeListener(_applySectionRequest);
    super.dispose();
  }

  void _applySectionRequest() {
    final target = SportsHubScreen.sectionRequests.value.clamp(0, 2);
    if (mounted) {
      setState(() {
        _section = target;
        _menusVisible = false;
      });
    }
  }

  static const _sections = <({IconData icon, String label})>[
    (icon: Icons.live_tv_rounded, label: 'البث المباشر'),
    (icon: Icons.sports_soccer_rounded, label: 'جدول المباريات'),
    (icon: Icons.newspaper_rounded, label: 'الأخبار'),
  ];

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // داخل قسم مختار: رجوع الهاتف يعيد قوائم الرياضة لا يخرج.
      canPop: _menusVisible,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_menusVisible) {
          setState(() => _menusVisible = true);
        }
      },
      child: Scaffold(
        backgroundColor: Golden.bg,
        body: Column(
          children: [
            SafeArea(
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
                                children: List.generate(_sections.length, (i) {
                                  final section = _sections[i];
                                  final active = i == _section;
                                  return Expanded(
                                    child: Padding(
                                      padding: EdgeInsetsDirectional.only(
                                        end: i == _sections.length - 1 ? 0 : 8,
                                      ),
                                      child: Material(
                                        color: Colors.transparent,
                                        child: InkWell(
                                          borderRadius:
                                              BorderRadius.circular(16),
                                          onTap: () => setState(() {
                                            _section = i;
                                            _menusVisible = false;
                                          }),
                                          child: AnimatedContainer(
                                            duration: const Duration(
                                                milliseconds: 240),
                                            curve: Curves.easeOutCubic,
                                            padding: const EdgeInsets.symmetric(
                                              vertical: 11,
                                              horizontal: 4,
                                            ),
                                            decoration: BoxDecoration(
                                              gradient: active
                                                  ? const LinearGradient(
                                                      colors: <Color>[
                                                        Color(0xFF6B4E16),
                                                        Color(0xFF2A1D07),
                                                      ],
                                                    )
                                                  : null,
                                              color: active
                                                  ? null
                                                  : Colors.white
                                                      .withOpacity(0.03),
                                              borderRadius:
                                                  BorderRadius.circular(16),
                                              border: Border.all(
                                                color: active
                                                    ? Golden.gold
                                                        .withOpacity(0.9)
                                                    : Golden.gold
                                                        .withOpacity(0.28),
                                              ),
                                              boxShadow: active
                                                  ? <BoxShadow>[
                                                      BoxShadow(
                                                        color: Golden.gold
                                                            .withOpacity(0.25),
                                                        blurRadius: 16,
                                                      ),
                                                    ]
                                                  : const <BoxShadow>[],
                                            ),
                                            child: Column(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  section.icon,
                                                  size: 21,
                                                  color: active
                                                      ? Golden.goldLight
                                                      : const Color(0xFFC9B99A),
                                                ),
                                                const SizedBox(height: 5),
                                                Text(
                                                  section.label,
                                                  maxLines: 1,
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: active
                                                        ? FontWeight.w900
                                                        : FontWeight.w600,
                                                    color: active
                                                        ? Golden.goldLight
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
            Expanded(
              child: IndexedStack(
                index: _section,
                children: [
                  LiveBroadcastScreen(isTv: widget.isTv),
                  MatchGuideScreen(
                    isTv: widget.isTv,
                    isActive: widget.isActive && _section == 1,
                  ),
                  const FootballNewsScreen(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
