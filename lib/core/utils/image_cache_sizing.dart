import 'package:flutter/widgets.dart';

/// Decode-size cap for network images, derived from the logical size the
/// image is actually displayed at.
///
/// Without `cacheWidth`, [Image.network] decodes posters and logos at their
/// full source resolution (often 1000px+ wide) even when shown in a 38–140dp
/// slot, so a scrolling grid keeps many full-size bitmaps alive and janks.
/// Capping the decode to the displayed size (times the device pixel ratio,
/// itself capped so very dense screens do not defeat the saving) keeps the
/// same visual result at a fraction of the memory.
int imageCacheDimension(double logicalSize, double devicePixelRatio) {
  if (logicalSize <= 0) return 1;
  final ratio = devicePixelRatio.clamp(1.0, 3.0);
  return (logicalSize * ratio).ceil().clamp(1, 1440);
}

/// [imageCacheDimension] using the ambient device pixel ratio.
int imageCacheWidthFor(BuildContext context, double logicalWidth) =>
    imageCacheDimension(
      logicalWidth,
      MediaQuery.devicePixelRatioOf(context),
    );
