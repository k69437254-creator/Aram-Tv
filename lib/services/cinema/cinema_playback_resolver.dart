import 'dart:async';

import 'cinema_catalog_connectors.dart';

typedef CinemaPlaybackAttempt = Future<List<CinemaStreamSource>> Function();

/// مسارات الاستخراج المستقلة تتسابق بالتوازي وأول رابط صالح يفوز،
/// بدل انتظار CloudStream كاملاً ثم الموصل ثم المستخرج تباعاً.
/// المستخرج الداخلي (واجهة) يبقى أخيراً لأنه يفتح شاشة.
class CinemaPlaybackResolver {
  static Future<List<CinemaStreamSource>> resolve({
    required String providerId,
    required CinemaPlaybackAttempt cloudStream,
    CinemaPlaybackAttempt? sourceConnector,
    required CinemaPlaybackAttempt concealedWebView,
  }) async {
    final diagnostics = <String>[];
    final attempts = <(String, CinemaPlaybackAttempt)>[
      ('إضافة CloudStream للمصدر $providerId', cloudStream),
      if (sourceConnector != null) ('موصل المصدر $providerId', sourceConnector),
    ];
    if (sourceConnector == null) {
      diagnostics.add(
          'موصل المصدر $providerId: مسار احتياطي غير متاح لهذا المصدر (الاستخراج عبر إضافته فقط).');
    }

    final winner = Completer<List<CinemaStreamSource>?>();
    var remaining = attempts.length;
    var secondLaunched = false;
    for (var i = 0; i < attempts.length; i++) {
      final (label, attempt) = attempts[i];
      // سباق متدرج: CloudStream له مهلة سماح قصيرة يبقى فيها
      // الأساسي إن رد سريعاً، وبعدها ينطلق الموصل بالتوازي فلا
      // يحبس CloudStream البطيء التشغيل كاملاً.
      if (i > 0) {
        unawaited(Future<void>.delayed(
          const Duration(milliseconds: 1500),
        ).then((_) {
          if (!winner.isCompleted && !secondLaunched) {
            secondLaunched = true;
            _launch(label, attempt, winner, diagnostics, () => --remaining);
          }
        }));
        continue;
      }
      _launch(label, attempt, winner, diagnostics, () {
        final left = --remaining;
        // فشل الأساسي سريعاً: الاحتياطي ينطلق فوراً لا بعد السماح.
        if (!winner.isCompleted && attempts.length > 1 && !secondLaunched) {
          secondLaunched = true;
          _launch(attempts[1].$1, attempts[1].$2, winner, diagnostics,
              () => --remaining);
        }
        return left;
      });
    }
    final raced = await winner.future;
    if (raced != null && raced.isNotEmpty) return raced;

    try {
      final sources = _contentOnly(await concealedWebView());
      if (sources.isNotEmpty) return sources;
      diagnostics.add(
          'المستخرج الداخلي المخفي (WebView): اكتملت المحاولة دون إرجاع روابط.');
    } catch (error) {
      diagnostics.add('المستخرج الداخلي المخفي (WebView): ${_describe(error)}');
    }

    throw CinemaResolutionException(
      'فشلت جميع مسارات استخراج الوسائط لهذا العمل. لم يُفتح المشغّل لأن أي مسار لم يُرجع مرشحًا صالحًا.',
      diagnostics,
    );
  }

  static void _launch(
    String label,
    CinemaPlaybackAttempt attempt,
    Completer<List<CinemaStreamSource>?> winner,
    List<String> diagnostics,
    int Function() decrement,
  ) {
    unawaited(() async {
      try {
        // الإعلانات تُحذف من كل مسار؛ إن لم يبقَ إلا إعلان فالمسار
        // فاشل ويُجرَّب غيره حتى يظهر المحتوى الحقيقي فقط.
        final sources = _contentOnly(await attempt());
        if (sources.isNotEmpty) {
          if (!winner.isCompleted) winner.complete(sources);
          return;
        }
        diagnostics.add('$label: اكتملت المحاولة دون إرجاع روابط.');
      } catch (error) {
        diagnostics.add('$label: ${_describe(error)}');
      }
      if (decrement() == 0 && !winner.isCompleted) {
        winner.complete(null);
      }
    }());
  }

  static List<CinemaStreamSource> _contentOnly(
          List<CinemaStreamSource> sources) =>
      sources
          .where((s) => !isCinemaAdStream(s.name, s.url))
          .toList(growable: false);

  static String _describe(Object error) {
    final value = error.toString().trim();
    return value.isEmpty ? error.runtimeType.toString() : value;
  }
}
