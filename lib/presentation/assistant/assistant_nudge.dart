import 'package:flutter/material.dart';

/// سياسة رسالة المساعد المنبثقة: تظهر مرة واحدة في الجلسة بعد
/// تصفح يتجاوز ثلاث دقائق دون دخول المساعد ودون صفحة مشغّلة
/// فوق الشاشة الرئيسية (تشغيل محتوى/قناة يوقف العدّ ويعيد بدءه).
class AssistantNudgePolicy {
  AssistantNudgePolicy._();

  static const Duration browseDelay = Duration(minutes: 3);
  static const Duration visibleFor = Duration(seconds: 14);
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
class AssistantNudgeBanner extends StatelessWidget {
  const AssistantNudgeBanner({
    super.key,
    required this.onTap,
    required this.onDismissed,
  });

  final VoidCallback onTap;
  final VoidCallback onDismissed;

  @override
  Widget build(BuildContext context) {
    return Dismissible(
      key: const ValueKey<String>('assistant-nudge'),
      direction: DismissDirection.horizontal,
      onDismissed: (_) => onDismissed(),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 430),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: <Color>[Color(0xF53A2A10), Color(0xF5140E06)],
              ),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: const Color(0xFFF0C96A).withOpacity(0.75),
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
            child: Row(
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
                const Flexible(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Aram',
                        maxLines: 1,
                        style: TextStyle(
                          color: Color(0xFFFFD98A),
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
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
          ),
        ),
      ),
    );
  }
}
