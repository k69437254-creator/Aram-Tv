import 'syria_live_service.dart';

/// نتيجة محاولة تشغيل تلقائية واحدة في Flash.
enum FlashAutoplayOutcome {
  /// فُتح المشغّل على أحد السيرفرات المستخرجة مباشرة.
  playedDirect,

  /// فشل الاستخراج المباشر ففُتح محلل الويب الداخلي تلقائياً ونجح.
  playedViaResolver,

  /// لم ينجح أي مسار؛ تبقى إعادة المحاولة بضغطة على البطاقة نفسها.
  failed,
}

/// سياسة تشغيل Flash بضغطة واحدة: تُجرَّب السيرفرات المستخرجة
/// بالترتيب (بدءاً من مؤشر يدور بين الضغطات حتى لا يعلق المستخدم
/// على سيرفر ميت داخل المشغّل)، وإن فشلت كلها أو لم يُستخرج شيء
/// يُفتح محلل الويب الداخلي تلقائياً دون أي زر إضافي.
///
/// منطق خالص قابل للاختبار: لا واجهة ولا شبكة هنا، فقط ترتيب
/// المحاولات وقرار الانتقال للمحلل.
class FlashAutoplayPolicy {
  FlashAutoplayPolicy();

  final Map<String, int> _nextStartByMatch = <String, int>{};

  /// ترتيب تجربة السيرفرات لهذه الضغطة: يبدأ من المؤشر المحفوظ
  /// للمباراة ثم يلتف، فإعادة الضغط بعد الرجوع من المشغّل تجرّب
  /// السيرفر التالي أولاً بدل تكرار الميت نفسه.
  List<SyriaLiveStream> orderedStreams(
    String matchId,
    List<SyriaLiveStream> streams,
  ) {
    if (streams.length <= 1) return List<SyriaLiveStream>.of(streams);
    final start = (_nextStartByMatch[matchId] ?? 0) % streams.length;
    return <SyriaLiveStream>[
      ...streams.sublist(start),
      ...streams.sublist(0, start),
    ];
  }

  /// بعد فتح المشغّل على سيرفر ما، الضغطة التالية تبدأ من الذي يليه.
  void notePlayed(String matchId, List<SyriaLiveStream> streams, int index) {
    if (streams.isEmpty) return;
    _nextStartByMatch[matchId] = (index + 1) % streams.length;
  }

  /// ينفّذ التسلسل كاملاً: استخراج، تجربة بالترتيب، ثم المحلل
  /// الداخلي تلقائياً عند غياب/فشل المباشر. [play] يرمي عند فشل
  /// فتح المشغّل على سيرفر فيُجرَّب التالي؛ [resolveViaWeb] يرجع
  /// false عند فشل المحلل أو رجوع المستخدم منه.
  Future<FlashAutoplayOutcome> run({
    required String matchId,
    required Future<List<SyriaLiveStream>> Function() fetchStreams,
    required Future<void> Function(SyriaLiveStream stream) play,
    required Future<bool> Function() resolveViaWeb,
  }) async {
    List<SyriaLiveStream> streams;
    try {
      streams = await fetchStreams();
    } catch (_) {
      streams = const <SyriaLiveStream>[];
    }
    final ordered = orderedStreams(matchId, streams);
    for (var i = 0; i < ordered.length; i++) {
      try {
        await play(ordered[i]);
        notePlayed(matchId, streams, streams.indexOf(ordered[i]));
        return FlashAutoplayOutcome.playedDirect;
      } catch (_) {
        // سيرفر فشل فتحه: التالي بالترتيب دون تدخل المستخدم.
      }
    }
    try {
      final resolved = await resolveViaWeb();
      return resolved
          ? FlashAutoplayOutcome.playedViaResolver
          : FlashAutoplayOutcome.failed;
    } catch (_) {
      return FlashAutoplayOutcome.failed;
    }
  }
}
