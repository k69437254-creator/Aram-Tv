/// تحقق هوية غلاف خارجي: لا صورة إلا إذا طابق عنوان المرشح
/// (أو أحد أسمائه البديلة) عنوان العمل، وطابقت السنة عند توفرها
/// من الطرفين. أي شك يعني لا غلاف، بدل صورة عمل آخر.
class CinemaCoverCandidate {
  const CinemaCoverCandidate({
    required this.titles,
    required this.imageUrl,
    this.year,
  });

  /// الاسم الأساسي والأسماء البديلة كما أعلنها مصدر الغلاف.
  final List<String> titles;
  final String imageUrl;
  final int? year;
}

/// تطبيع عنوان للمقارنة: حروف صغيرة، بلا تشكيل/ترقيم، همزات
/// وة/ى موحدة، ومسافات مفردة.
String normalizeCoverTitle(String raw) {
  var value = raw.toLowerCase();
  value = value
      .replaceAll(RegExp(r'[ً-ٰٟ]'), '')
      .replaceAll(RegExp(r'[إأآ]'), 'ا')
      .replaceAll('ة', 'ه')
      .replaceAll('ى', 'ي')
      .replaceAll('ؤ', 'و')
      .replaceAll('ئ', 'ي')
      .replaceAll('&', ' and ')
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ');
  return value.replaceAll(RegExp(r'\s+'), ' ').trim();
}

const Set<String> _allowedExtraTokens = <String>{
  'season',
  'part',
  'cour',
  'الموسم',
  'موسم',
  'الجزء',
  'جزء',
  'الحلقه',
  'حلقه',
  'the',
  'movie',
  'film',
  'فيلم',
  'ii',
  'iii',
  'iv',
  'v',
  'vi',
  '2nd',
  '3rd',
  '4th',
  '5th',
};

bool _isNumberToken(String token) =>
    RegExp(r'^\d+$').hasMatch(token) ||
    RegExp(r'^(19|20)\d{2}$').hasMatch(token);

/// مطابقة عنوانين: تطابق كامل بعد التطبيع، أو اختلاف لا يتجاوز
/// كلمات موسم/جزء/أرقام (مثل «Naruto» و«Naruto Season 2» يطابقان،
/// أما «Naruto» و«Naruto Shippuden» فلا).
bool coverTitlesMatch(String workTitle, String candidateTitle) {
  final work = normalizeCoverTitle(workTitle);
  final candidate = normalizeCoverTitle(candidateTitle);
  if (work.isEmpty || candidate.isEmpty) return false;
  if (work == candidate) return true;
  final workTokens = work.split(' ').toSet();
  final candidateTokens = candidate.split(' ').toSet();
  final extra = workTokens.length <= candidateTokens.length
      ? candidateTokens.difference(workTokens)
      : workTokens.difference(candidateTokens);
  final smaller = workTokens.length <= candidateTokens.length
      ? workTokens
      : candidateTokens;
  final larger = workTokens.length <= candidateTokens.length
      ? candidateTokens
      : workTokens;
  if (!larger.containsAll(smaller)) return false;
  // عنوان من كلمة واحدة قصيرة لا يكفي أساساً للاحتواء.
  if (smaller.length == 1 && smaller.first.length < 5) return false;
  return extra.every(
    (token) => _allowedExtraTokens.contains(token) || _isNumberToken(token),
  );
}

/// يختار أول مرشح تتحقق هويته عنواناً وسنة، مفضّلاً تطابق السنة
/// الكامل على فارق السنة الواحدة (اختلاف سنة العرض بين المصادر).
CinemaCoverCandidate? pickVerifiedCover({
  required String title,
  required int? year,
  required List<CinemaCoverCandidate> candidates,
}) {
  CinemaCoverCandidate? nearYear;
  for (final candidate in candidates) {
    if (!candidate.imageUrl.startsWith('http')) continue;
    final titleOk = candidate.titles.any(
      (name) => coverTitlesMatch(title, name),
    );
    if (!titleOk) continue;
    if (year == null || candidate.year == null) return candidate;
    final diff = (year - candidate.year!).abs();
    if (diff == 0) return candidate;
    if (diff == 1) nearYear ??= candidate;
  }
  return nearYear;
}
