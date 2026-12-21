import 'dart:typed_data';

import '../../data/models/models.dart';
import '../news/football_news_service.dart';
import '../cinema/cinema_catalog_connectors.dart';
import '../cinema/cinema_models.dart';

/// بطاقة فتح قناة فخمة داخل المحادثة: لا تُبنى إلا بعد تحقق فعلي من
/// بث القناة في لحظة الرد، وحالتها المعروضة هي نتيجة ذلك التحقق.
class AssistantChannelCardData {
  const AssistantChannelCardData({
    required this.channel,
    required this.statusLabel,
    required this.verifiedAt,
    this.subtitle,
  });

  final Channel channel;

  /// حالة بث متحقق منها الآن، مثل «البث يعمل — تم التحقق الآن».
  final String statusLabel;
  final DateTime verifiedAt;

  /// سياق النتيجة: مكان القناة في التطبيق أو المباراة التي تنقلها.
  final String? subtitle;
}

enum AssistantImageKind { channel, cinema, match, section, generic }

/// بطاقة صورة داخل المحادثة لمكان/نتيجة حقيقية في التطبيق.
///
/// إما صورة مولّدة بـ Gemini فعلاً ([generatedBytes] غير فارغة، وتسميتها
/// تقول ذلك صراحة)، أو بطاقة مصممة محلياً من بيانات المكان الحقيقية
/// بتسمية صادقة أنها تصميم داخل التطبيق لا صورة مولّدة ولا لقطة شاشة.
class AssistantImageCardData {
  const AssistantImageCardData({
    required this.kind,
    required this.title,
    required this.honestLabel,
    this.subtitle,
    this.detailLines = const <String>[],
    this.logoUrl,
    this.generatedBytes,
  });

  final AssistantImageKind kind;
  final String title;
  final String? subtitle;
  final List<String> detailLines;

  /// شعار حقيقي إن وجد في بيانات التطبيق (قناة/عمل)، لا رابط مخترع.
  final String? logoUrl;

  /// بايتات صورة Gemini إن نجح التوليد فعلاً بالمفاتيح المحقونة.
  final Uint8List? generatedBytes;

  /// تسمية صادقة لمصدر الصورة تظهر على البطاقة نفسها.
  final String honestLabel;

  bool get isGenerated => generatedBytes != null && generatedBytes!.isNotEmpty;
}

/// مصدر نبذة بطاقة العمل، يُعرض على البطاقة بصدق.
enum AssistantSynopsisSource {
  /// من وصف العمل نفسه في مكتبة التطبيق.
  library,

  /// شرح Gemini عن هذا العمل بعينه عند غياب وصف المكتبة.
  gemini,

  /// نبذة جُلبت تلقائياً ببحث الإنترنت عن العمل نفسه؛ لا يُذكر
  /// مصدرها للمستخدم أبداً، تظهر كنبذة فقط.
  researched,

  /// لا نبذة مؤكدة؛ البطاقة تقول ذلك بدل اختلاق واحدة.
  unavailable,
}

/// بطاقة عرض/ترشيح عمل سينمائي فخمة داخل المحادثة: بوستر المكتبة
/// الحقيقي، الاسم، التقييم وسنة الصدور من بيانات العمل (أو «غير
/// متوفر» بصدق عند غيابهما)، نبذة قصيرة دون حرق، وزر فتح مباشر.
/// لا تُبنى إلا لعمل تحقق المساعد من مصدر تشغيله في لحظة الرد.
class AssistantWorkCardData {
  const AssistantWorkCardData({
    required this.work,
    required this.badge,
    this.synopsis = '',
    this.synopsisSource = AssistantSynopsisSource.unavailable,
    this.season,
    this.episode,
    this.isAlternative = false,
    this.researchedRating,
  });

  final CinemaWork work;

  /// شارة سياق: «ترشيح Aram» / «العمل المطلوب» / «بديل قريب»...
  final String badge;

  /// نبذة قصيرة دون حرق النهاية؛ فارغة عند غياب مصدر مؤكد لها.
  final String synopsis;
  final AssistantSynopsisSource synopsisSource;
  final int? season;
  final int? episode;

  /// بديل قريب لا يُقدَّم على أنه العمل المطلوب نفسه أبداً.
  final bool isAlternative;

  /// تقييم جُلب ببحث الإنترنت عند غيابه من المكتبة وثبوته عن
  /// العمل نفسه؛ مصدره لا يُذكر للمستخدم.
  final double? researchedRating;

  String get title => work.displayTitle;

  /// بوستر المكتبة الحقيقي إن وجد؛ لا رابط مخترع أبداً.
  String? get posterUrl {
    final poster = (work.posterUrl ?? '').trim();
    return poster.startsWith('http') ? poster : null;
  }

  String get categoryLabel => switch (work.category) {
        CinemaCategory.movie => 'فيلم',
        CinemaCategory.series => 'مسلسل',
        CinemaCategory.anime => 'أنمي',
        CinemaCategory.cartoon => 'كرتون',
        CinemaCategory.asianDrama => 'دراما آسيوية',
      };

  double? get rating =>
      sanitizeCinemaRating(work.rating) ??
      sanitizeCinemaRating(researchedRating);

  String get ratingLabel => rating == null
      ? 'التقييم: غير متوفر هسه'
      : 'التقييم ${rating!.toStringAsFixed(1)}';

  /// المكتبة تحمل سنة الصدور فقط؛ لا تاريخ يوم/شهر مخترع.
  String get releaseLabel => work.year == null
      ? 'سنة الصدور: غير متوفرة هسه'
      : 'سنة الصدور ${work.year}';

  /// تسمية النبذة دون ذكر أي مصدر للمستخدم أبداً.
  String get synopsisSourceLabel => switch (synopsisSource) {
        AssistantSynopsisSource.library ||
        AssistantSynopsisSource.gemini ||
        AssistantSynopsisSource.researched =>
          'نبذة دون حرق',
        AssistantSynopsisSource.unavailable => 'النبذة دا تُجهَّز لك',
      };

  String get openLabel =>
      isAlternative ? 'فتح البديل «$title»' : 'فتح «$title»';
}

/// عبارات حرق صريحة: أي جملة تحملها تُحذف من النبذة/الشرح.
const List<String> _spoilerMarkers = <String>[
  'في النهاية',
  'بالنهاية',
  'نهاية العمل',
  'نهاية الفيلم',
  'نهاية المسلسل',
  'ينتهي ب',
  'تنتهي ب',
  'يموت',
  'تموت',
  'يُقتل',
  'يقتل في',
  'تُقتل',
  'المفاجأة أن',
  'الحقيقة الصادمة',
  'يكتشف في النهاية',
  'spoiler',
  'ending reveals',
  'dies at the end',
  'killed at the end',
  'plot twist',
];

/// نبذة قصيرة دون حرق من وصف حقيقي: تنظيف HTML/مسافات، حذف جمل
/// الحرق الصريحة، وأخذ أول جمل مكتملة ضمن الحد دون قطع كلمة.
/// تعود فارغة إن لم يبقَ شيء صالح — عندها لا تُختلق نبذة.
String assistantWorkSynopsis(String raw, {int maxChars = 240}) {
  var text = raw
      .replaceAll(RegExp(r'<[^>]*>'), ' ')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (text.isEmpty) return '';
  // بادئات وصف شائعة في المكتبة لا تضيف معنى للنبذة.
  text = text
      .replaceFirst(
        RegExp(
            r'^(?:قصة|ملخص|نبذة عن|تدور أحداث[^:：]*|تدور القصة حول)\s*[:：]?\s*'),
        '',
      )
      .trim();
  if (text.isEmpty) return '';

  final sentences = text
      .split(RegExp(r'(?<=[.!؟?])\s+'))
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .where((s) {
    final lower = s.toLowerCase();
    return !_spoilerMarkers.any(lower.contains);
  }).toList(growable: false);
  if (sentences.isEmpty) return '';

  final buffer = StringBuffer();
  for (final sentence in sentences) {
    final candidate =
        buffer.isEmpty ? sentence : '${buffer.toString()} $sentence';
    if (candidate.length > maxChars) break;
    buffer
      ..clear()
      ..write(candidate);
  }
  var result = buffer.toString().trim();
  if (result.isEmpty) {
    // أول جملة وحدها أطول من الحد: قطع عند حد كلمة لا وسطها.
    final first = sentences.first;
    if (first.length <= maxChars) return first;
    final cut = first.lastIndexOf(' ', maxChars);
    result = first.substring(0, cut > 40 ? cut : maxChars).trim();
    return '$result…';
  }
  if (result.length < text.length &&
      !result.endsWith('…') &&
      sentences.join(' ').length > result.length) {
    result = '$result…';
  }
  return result;
}

/// بطاقة خبر داخل المحادثة على طراز تيليغرام: صورة الخبر الحقيقية
/// وعنوانه ونصه واسم صحيفته ووقته، وزر يفتح قارئ الخبر داخل
/// التطبيق نفسه. لا تُبنى إلا لخبر موجود فعلاً في أخبار التطبيق
/// وطابق وصف المستخدم مطابقة دقيقة أو مقاربة مُسمّاة صراحة.
class AssistantNewsCardData {
  const AssistantNewsCardData({
    required this.item,
    required this.exactMatch,
    this.matchNote,
  });

  /// الخبر الحقيقي من قسم أخبار التطبيق؛ الزر يقرأه داخلياً.
  final FootballNewsItem item;

  /// true: كل وصف المستخدم وُجد بالخبر. false: مقاربة للوصف.
  final bool exactMatch;

  /// شرح صدق قصير يظهر على البطاقة عند المقاربة («أقرب خبر لوصفك»).
  final String? matchNote;
}

/// نوع بطاقة المقارنة: لاعبان أو ناديان.
enum AssistantComparisonKind { player, club }

/// الطرف المتفوق في صف مقارنة واحد؛ [none] لصف وصفي لا تفوق فيه.
enum AssistantComparisonWinner { first, second, tie, none }

/// صف واحد في جدول المقارنة: خانة للطرف الأول وخانة للثاني
/// وبينهما اسم المؤشر، وكل قيمة من بيانات مجلوبة فعلاً.
class AssistantComparisonRow {
  const AssistantComparisonRow({
    required this.label,
    required this.firstValue,
    required this.secondValue,
    this.winner = AssistantComparisonWinner.none,
  });

  final String label;
  final String firstValue;
  final String secondValue;
  final AssistantComparisonWinner winner;
}

/// بطاقة مقارنة احترافية فخمة داخل المحادثة: جدول مقسم خانة
/// لكل لاعب/نادٍ، وخلاصة تحليل أسفل الجدول. لا تُبنى إلا من
/// أرقام مجلوبة فعلاً من مصادر إحصائيات مفتوحة/بيانات التطبيق
/// الحية، ولا تذكر أي مصدر داخلي للمستخدم.
class AssistantComparisonCardData {
  const AssistantComparisonCardData({
    required this.kind,
    required this.title,
    required this.firstName,
    required this.secondName,
    required this.rows,
    required this.conclusion,
    this.subtitle,
    this.firstSubtitle,
    this.secondSubtitle,
    this.firstImageUrl,
    this.secondImageUrl,
    this.footnote,
  });

  final AssistantComparisonKind kind;
  final String title;
  final String? subtitle;
  final String firstName;
  final String secondName;

  /// سياق كل طرف (ناديه/مركزه للاعب، دوريه للنادي) إن ثبت.
  final String? firstSubtitle;
  final String? secondSubtitle;

  /// صورة مصغرة حقيقية لكل طرف: صورة اللاعب أو شعار النادي من
  /// مصدر مفتوح بلا مفاتيح/بيانات التطبيق الحية. null عند التعذر،
  /// فتعرض البطاقة بديلاً أنيقاً ثابت الحجم بدل صورة مختلقة.
  final String? firstImageUrl;
  final String? secondImageUrl;
  final List<AssistantComparisonRow> rows;

  /// خلاصة التحليل بالعراقية أسفل الجدول.
  final String conclusion;

  /// ملحوظة نطاق صادقة («أرقام هذا الموسم حتى آخر تحديث») بلا مصدر.
  final String? footnote;
}

/// نوع بطاقة الرابط الفخمة المدمجة بالرسالة.
enum AssistantLinkCardKind { developer, download }

/// بطاقة رابط احترافية فخمة داخل رسالة المساعد: تواصل المطوّر أو
/// تحميل التطبيق. الرابط نفسه لا يُكتب نصياً في المحادثة أبداً؛
/// الزر وحده يفتحه فعلياً.
class AssistantLinkCardData {
  const AssistantLinkCardData({
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.buttonLabel,
    required this.url,
    this.steps = const <String>[],
  });

  final AssistantLinkCardKind kind;
  final String title;
  final String subtitle;
  final String buttonLabel;

  /// وجهة الزر فقط؛ لا تُعرض على البطاقة ولا في نص الرسالة.
  final String url;

  /// خطوات قصيرة (تحميل هاتف/تلفاز) تظهر داخل البطاقة.
  final List<String> steps;
}
