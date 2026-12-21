import 'package:flutter/material.dart';

/// سياسة رسالة المساعد المنبثقة: تظهر مرة واحدة في الجلسة بعد
/// تصفح يتجاوز ثلاث دقائق دون دخول المساعد ودون صفحة مشغّلة
/// فوق الشاشة الرئيسية (تشغيل محتوى/قناة يوقف العدّ ويعيد بدءه).
class AssistantNudgePolicy {
  AssistantNudgePolicy._();

  static const Duration browseDelay = Duration(minutes: 3);
  static const Duration visibleFor = Duration(seconds: 30);
  static const String message = 'شكلك تايه يالحبيب، تحب ادليك عن الي تريده؟';

  static bool shouldShow({
    required Duration browsedFor,
    required bool alreadyShown,
    required bool inAssistant,
    required bool shellIsCurrentRoute,
  }) {
    if (alreadyShown || inAssistant || !shellIsCurrentRoute) return false;
    return browsedFor >= browseDelay;
  }
}

/// رسالة صغيرة فخمة أعلى الشاشة باسم وصورة المساعد، بتأثير
/// ظهور سينمائي (انزلاق + تلاشٍ + توهج ذهبي). الضغط يدخل خانة
/// المساعد، والسحب يميناً أو يساراً يخفيها.
class AssistantNudgeBanner extends StatefulWidget {
  const AssistantNudgeBanner({
    super.key,
    required this.onTap,
    required this.onDismissed,
  });

  final VoidCallback onTap;
  final VoidCallback onDismissed;

  @override
  State<AssistantNudgeBanner> createState() => _AssistantNudgeBannerState();
}

class _AssistantNudgeBannerState extends State<AssistantNudgeBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _progress = AnimationController(
    vsync: this,
    duration: AssistantNudgePolicy.visibleFor,
  )..forward();

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dismissible(
      key: const ValueKey<String>('assistant-nudge'),
      direction: DismissDirection.horizontal,
      onDismissed: (_) => widget.onDismissed(),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: widget.onTap,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 430),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: <Color>[
                  Color(0xFA4A3512),
                  Color(0xF51C1207),
                  Color(0xF50D0905)
                ],
              ),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: const Color(0xFFFFD98A).withOpacity(0.9),
                width: 1.2,
              ),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withOpacity(0.45),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
                BoxShadow(
                  color: const Color(0xFFF0C96A).withOpacity(0.18),
                  blurRadius: 20,
                  spreadRadius: 1,
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: <Color>[Color(0xFFFFD98A), Color(0xFFC99635)],
                        ),
                        border: Border.all(color: const Color(0xFFFFE7B0)),
                        boxShadow: <BoxShadow>[
                          BoxShadow(
                            color: const Color(0xFFF0C96A).withOpacity(0.35),
                            blurRadius: 14,
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.smart_toy_rounded,
                        color: Color(0xFF2A1D08),
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Container(
                                width: 7,
                                height: 7,
                                decoration: const BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Color(0xFF7BE495),
                                  boxShadow: <BoxShadow>[
                                    BoxShadow(
                                      color: Color(0xFF7BE495),
                                      blurRadius: 6,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Aram',
                                maxLines: 1,
                                style: TextStyle(
                                  color: Color(0xFFFFD98A),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: 2),
                          Text(
                            AssistantNudgePolicy.message,
                            maxLines: 2,
                            style: TextStyle(
                              color: Color(0xFFFFF4D6),
                              fontSize: 13.5,
                              height: 1.35,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Icon(
                      Icons.arrow_back_ios_new_rounded,
                      color: Color(0xFFF0C96A),
                      size: 16,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                AnimatedBuilder(
                  animation: _progress,
                  builder: (context, _) => ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: 1 - _progress.value,
                      minHeight: 2.5,
                      backgroundColor: const Color(0x33F0C96A),
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        Color(0xFFFFD98A),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
