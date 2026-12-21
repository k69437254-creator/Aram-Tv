/// Pure playback decisions shared by the Cinema player and its tests.
///
/// ExtractorLink carries no codec metadata, so compatibility can only be
/// decided from (a) what a candidate advertises in its name/URL, (b) the
/// variants inside an HLS master playlist, and (c) the classified error the
/// platform player returns after a real initialize attempt.
enum CinemaPlaybackFailureKind {
  unsupportedCodec,
  httpForbidden,
  timeout,
  network,
  unknown,
}

CinemaPlaybackFailureKind classifyCinemaPlaybackError(Object error) {
  final text = error.toString().toLowerCase();
  if (text.contains('no_exceeds_capabilities') ||
      text.contains('no_unsupported_type') ||
      text.contains('format_supported=no_') ||
      text.contains('mediacodecvideorenderer') ||
      text.contains('decoder') && text.contains('format')) {
    return CinemaPlaybackFailureKind.unsupportedCodec;
  }
  if (text.contains('timeout') ||
      text.contains('timed out') ||
      text.contains('لم يستجب')) {
    return CinemaPlaybackFailureKind.timeout;
  }
  if (text.contains('403') ||
      text.contains('401') ||
      text.contains('forbidden') ||
      text.contains('unauthorized')) {
    return CinemaPlaybackFailureKind.httpForbidden;
  }
  if (text.contains('socket') ||
      text.contains('connection') ||
      text.contains('network') ||
      text.contains('unknownhost') ||
      text.contains('failed host lookup')) {
    return CinemaPlaybackFailureKind.network;
  }
  return CinemaPlaybackFailureKind.unknown;
}

String cinemaPlaybackFailureLabel(CinemaPlaybackFailureKind kind) {
  switch (kind) {
    case CinemaPlaybackFailureKind.unsupportedCodec:
      return 'ترميز فيديو غير مدعوم على هذا الجهاز';
    case CinemaPlaybackFailureKind.httpForbidden:
      return 'رفض المصدر الطلب (401/403)';
    case CinemaPlaybackFailureKind.timeout:
      return 'انتهت مهلة الاستجابة';
    case CinemaPlaybackFailureKind.network:
      return 'خطأ شبكة';
    case CinemaPlaybackFailureKind.unknown:
      return 'خطأ مشغّل غير مصنّف';
  }
}

/// True when a candidate explicitly advertises HEVC/H.265/10-bit. This is a
/// tie-breaker only: absence of a marker does not prove AVC.
bool cinemaCandidateLooksHevc(String label, String url) {
  final text = '${label.toLowerCase()} ${url.toLowerCase()}';
  return RegExp(r'(hevc|h\.?265|x265|hvc1|hev1|10[-\s]?bit)').hasMatch(text);
}

bool cinemaCandidateLooksAvc(String label, String url) {
  final text = '${label.toLowerCase()} ${url.toLowerCase()}';
  return RegExp(r'(avc1|h\.?264|x264)').hasMatch(text);
}

/// Dedupe key that keeps the same URL when any request header differs
/// (Cookie/User-Agent/Authorization variants can be the working one).
String cinemaCandidateDedupeKey(String url, Map<String, String> headers) {
  final entries = headers.entries
      .map((e) => '${e.key.toLowerCase()}=${e.value}')
      .toList()
    ..sort();
  return '$url\n${entries.join('\n')}';
}

class _HlsVariant {
  const _HlsVariant(
      this.uri, this.codecs, this.width, this.height, this.bandwidth);
  final String uri;
  final String codecs;
  final int width;
  final int height;
  final int bandwidth;
  bool get isAvc => codecs.contains('avc1') || codecs.contains('avc3');
  bool get isHevc =>
      codecs.contains('hvc1') ||
      codecs.contains('hev1') ||
      codecs.contains('dvh');
}

/// Picks the highest-quality compatible variant from an HLS master playlist.
///
/// Preference: highest-bandwidth AVC variant (the best picture the source
/// actually offers in a widely decodable codec); otherwise the highest
/// non-HEVC variant; otherwise the highest variant overall. If the chosen
/// rendition fails real initialization the player falls back to the master
/// URL and then to the next source, so quality never blocks playback.
/// Returns null when the playlist is not a master playlist or has fewer
/// than two variants, meaning the caller should play the original URL.
String? chooseCompatibleHlsVariant(String playlist, Uri baseUri) {
  if (!playlist.contains('#EXT-X-STREAM-INF')) return null;
  final lines = playlist.split(RegExp(r'\r?\n'));
  final variants = <_HlsVariant>[];
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i].trim();
    if (!line.startsWith('#EXT-X-STREAM-INF')) continue;
    String? uri;
    for (var j = i + 1; j < lines.length; j++) {
      final next = lines[j].trim();
      if (next.isEmpty) continue;
      if (!next.startsWith('#')) uri = next;
      break;
    }
    if (uri == null) continue;
    final codecs =
        RegExp(r'CODECS="([^"]*)"').firstMatch(line)?.group(1)?.toLowerCase() ??
            '';
    final resolution = RegExp(r'RESOLUTION=(\d+)x(\d+)').firstMatch(line);
    final bandwidth = int.tryParse(
            RegExp(r'BANDWIDTH=(\d+)').firstMatch(line)?.group(1) ?? '') ??
        0;
    final resolved = baseUri.resolve(uri).toString();
    variants.add(_HlsVariant(
      resolved,
      codecs,
      int.tryParse(resolution?.group(1) ?? '') ?? 0,
      int.tryParse(resolution?.group(2) ?? '') ?? 0,
      bandwidth,
    ));
  }
  if (variants.length < 2) return null;

  int byBandwidthDesc(_HlsVariant a, _HlsVariant b) =>
      b.bandwidth.compareTo(a.bandwidth);

  final avc = variants.where((v) => v.isAvc).toList()..sort(byBandwidthDesc);
  if (avc.isNotEmpty) return avc.first.uri;
  final nonHevc = variants.where((v) => !v.isHevc).toList()
    ..sort(byBandwidthDesc);
  if (nonHevc.isNotEmpty) return nonHevc.first.uri;
  final all = variants.toList()..sort(byBandwidthDesc);
  return all.first.uri;
}

/// ترتيب مرشحي التشغيل: أعلى جودة معلنة أولاً داخل نفس فئة الترميز،
/// وAVC/غير المعلن قبل HEVC المعلن حتى لا تتعطل أجهزة لا تفك HEVC.
/// الجودة المجهولة تُعامل كمتوسطة حتى لا تتقدم على 1080p/4K معلنة
/// ولا تتأخر عن 360p معلنة.
int cinemaQualityRank(int? quality) => quality ?? 720;

int compareCinemaCandidates(
  ({int? quality, bool hevc, int index}) a,
  ({int? quality, bool hevc, int index}) b,
) {
  final codec = (a.hevc ? 1 : 0).compareTo(b.hevc ? 1 : 0);
  if (codec != 0) return codec;
  final quality =
      cinemaQualityRank(b.quality).compareTo(cinemaQualityRank(a.quality));
  if (quality != 0) return quality;
  return a.index.compareTo(b.index);
}

/// خطوة النقر المزدوج مثل يوتيوب: كل نقرة إضافية بنفس الاتجاه تتراكم
/// 10 ثوانٍ، وتغيير الاتجاه يبدأ من جديد.
int cinemaDoubleTapSeekSeconds({
  required int previousSeconds,
  required bool forward,
}) {
  if (forward) {
    return previousSeconds > 0 ? previousSeconds + 10 : 10;
  }
  return previousSeconds < 0 ? previousSeconds - 10 : -10;
}

String cinemaQualityLabel(int? quality) {
  if (quality == null || quality <= 0) return 'تلقائي';
  if (quality >= 2160) return '4K';
  if (quality >= 1440) return '1440p';
  return '${quality}p';
}
