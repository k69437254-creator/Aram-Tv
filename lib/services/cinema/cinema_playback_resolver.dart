import 'cinema_catalog_connectors.dart';

typedef CinemaPlaybackAttempt = Future<List<CinemaStreamSource>> Function();

/// Runs the independent Cinema extraction paths in a deterministic order.
/// A non-empty result is only a candidate list; CinemaPlayerScreen still has
/// to initialize the actual media before playback is considered successful.
class CinemaPlaybackResolver {
  static Future<List<CinemaStreamSource>> resolve({
    required String providerId,
    required CinemaPlaybackAttempt cloudStream,
    CinemaPlaybackAttempt? sourceConnector,
    required CinemaPlaybackAttempt concealedWebView,
  }) async {
    final diagnostics = <String>[];

    Future<List<CinemaStreamSource>> runAttempt(
      String label,
      CinemaPlaybackAttempt attempt,
    ) async {
      try {
        final sources = await attempt();
        if (sources.isNotEmpty) return sources;
        diagnostics.add('$label: اكتملت المحاولة دون إرجاع روابط.');
      } catch (error) {
        diagnostics.add('$label: ${_describe(error)}');
      }
      return const <CinemaStreamSource>[];
    }

    var sources = await runAttempt('إضافة CloudStream للمصدر $providerId', cloudStream);
    if (sources.isNotEmpty) return sources;

    if (sourceConnector != null) {
      sources = await runAttempt('موصل المصدر $providerId', sourceConnector);
      if (sources.isNotEmpty) return sources;
    } else {
      diagnostics.add('موصل المصدر $providerId: مسار احتياطي غير متاح لهذا المصدر (الاستخراج عبر إضافته فقط).');
    }

    sources = await runAttempt('المستخرج الداخلي المخفي (WebView)', concealedWebView);
    if (sources.isNotEmpty) return sources;

    throw CinemaResolutionException(
      'فشلت جميع مسارات استخراج الوسائط لهذا العمل. لم يُفتح المشغّل لأن أي مسار لم يُرجع مرشحًا صالحًا.',
      diagnostics,
    );
  }

  static String _describe(Object error) {
    final value = error.toString().trim();
    return value.isEmpty ? error.runtimeType.toString() : value;
  }
}
