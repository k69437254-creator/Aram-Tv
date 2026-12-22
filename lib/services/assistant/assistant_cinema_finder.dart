import 'dart:async';
import 'dart:io';

import '../cinema/cinema_catalog_connectors.dart';
import '../cinema/cinema_catalog_loader.dart';
import '../cinema/cinema_models.dart';

/// طلب عمل سينمائي مستخرج من سؤال المستخدم.
class CinemaRequest {
  const CinemaRequest({
    required this.title,
    this.category,
    this.season,
    this.episode,
  });

  final String title;
  final CinemaCategory? category;
  final int? season;
  final int? episode;
}

class CinemaFindResult {
  const CinemaFindResult({
    this.work,
    this.season,
    this.episode,
    this.brokenTitle,
    this.notFound = false,
    this.alternatives = const <CinemaWork>[],
    this.genreUnavailable = false,
  });

  /// عمل تحققنا فعلياً من مصدر تشغيله قبل إرفاق زره.
  final CinemaWork? work;
  final int? season;
  final int? episode;

  /// وُجد العمل المطلوب بعينه لكن مصدره لم يعمل ولم يوجد نسخة عاملة منه.
  final String? brokenTitle;
  final bool notFound;

  /// أعمال قريبة تحققنا من روابطها، تُعرض مسماة كبدائل فقط — لا تُقدَّم
  /// أبداً على أنها العمل الذي طلبه المستخدم.
  final List<CinemaWork> alternatives;

  /// ترشيح بنوع/مزاج محدد لم نجد له عملاً مؤكد النوع برابط عامل.
  final bool genreUnavailable;
}

typedef CinemaSearchFn = Future<List<CinemaWork>> Function(
  String query,
  CinemaCategory category,
);
typedef CinemaVerifyFn = Future<bool> Function(
  CinemaWork work,
  int? season,
  int? episode,
);
typedef CinemaBrowseFn = Future<List<CinemaWork>> Function(
  CinemaCategory category,
);

/// بحث المساعد عن فيلم/مسلسل/أنمي/حلقة داخل كتالوج السينما الحقيقي،
/// بفهم الأخطاء الإملائية عربياً وإنجليزياً، وبالتحقق الفعلي السريع
/// من مصدر التشغيل قبل إرفاق أي زر: لا قناة تالفة ولا عمل تالف.
class AssistantCinemaFinder {
  AssistantCinemaFinder({
    CinemaSearchFn? search,
    CinemaVerifyFn? verify,
    CinemaBrowseFn? browse,
  })  : _search = search ?? _defaultSearch,
        _verify = verify ?? _defaultVerify,
        _browse = browse ?? _defaultBrowse;

  final CinemaSearchFn _search;
  final CinemaVerifyFn _verify;
  final CinemaBrowseFn _browse;

  static const _ordinals = <String, int>{
    'الاول': 1,
    'الأول': 1,
    'الثاني': 2,
    'الثالث': 3,
    'الرابع': 4,
    'الخامس': 5,
    'السادس': 6,
    'السابع': 7,
    'الثامن': 8,
    'التاسع': 9,
    'العاشر': 10,
  };

  /// أسماء شائعة عربياً/بنقحرة تقابل اسم العمل الأصلي في الكتالوج.
  static const _aliases = <String, String>{
    'ون بيس': 'one piece',
    'وان بيس': 'one piece',
    'ناروتو': 'naruto',
    'بوروتو': 'boruto',
    'هجوم العمالقه': 'attack on titan',
    'هجوم العمالقة': 'attack on titan',
    'اتاك اون تايتن': 'attack on titan',
    'قاتل الشياطين': 'demon slayer',
    'ديمون سلاير': 'demon slayer',
    'جوجوتسو': 'jujutsu kaisen',
    'دراغون بول': 'dragon ball',
    'دراجون بول': 'dragon ball',
    'المحقق كونان': 'detective conan',
    'كونان': 'detective conan',
    'لعبه الحبار': 'squid game',
    'لعبة الحبار': 'squid game',
    'بريكينغ باد': 'breaking bad',
    'بريكنق باد': 'breaking bad',
    'صراع العروش': 'game of thrones',
    'قيم اوف ثرونز': 'game of thrones',
    'جون ويك': 'john wick',
    'افنجرز': 'avengers',
    'المنتقمون': 'avengers',
    'سبايدر مان': 'spider man',
    'الرجل العنكبوت': 'spider man',
    'باتمان': 'batman',
    'جوكر': 'joker',
    'انترستيلر': 'interstellar',
    'هاري بوتر': 'harry potter',
    'سيد الخواتم': 'lord of the rings',
    'السرعه والغضب': 'fast and furious',
    'فاست اند فيوريوس': 'fast and furious',
    'ون بنش مان': 'one punch man',
    'هنتر': 'hunter x hunter',
    'القناص': 'hunter x hunter',
    'بليتش': 'bleach',
    'فيري تيل': 'fairy tail',
    'طوكيو غول': 'tokyo ghoul',
    'ديث نوت': 'death note',
    'مذكره الموت': 'death note',
    'بلاك كلوفر': 'black clover',
    'ماي هيرو اكاديميا': 'my hero academia',
    'اكاديميه بطلي': 'my hero academia',
    // «افتار» كما يكتبها المستخدم خطأً هي Avatar، لا أي عمل آخر فيه «لي».
    'افتار': 'avatar',
    'افاتار': 'avatar',
    'تيتانيك': 'titanic',
    'انسبشن': 'inception',
    'اوبنهايمر': 'oppenheimer',
    'باربي': 'barbie',
    'سبايدرمان': 'spider man',
    'ايرون مان': 'iron man',
    'الرجل الحديدي': 'iron man',
    'ديدبول': 'deadpool',
    'ثور': 'thor',
    'هالك': 'hulk',
    'ونزداي': 'wednesday',
    'لاكاسا': 'money heist',
    'بيت المال': 'money heist',
    'ذا دارك نايت': 'the dark knight',
    'فارس الظلام': 'the dark knight',
    'غلادييتر': 'gladiator',
    'المصارع': 'gladiator',
    'شيرلوك': 'sherlock',
    'فايكنغ': 'vikings',
    'فايكنغز': 'vikings',
    'ذا ويتشر': 'the witcher',
    'سولو ليفيلينغ': 'solo leveling',
    'فينلاند': 'vinland saga',
    'تشينسو مان': 'chainsaw man',
    'رجل المنشار': 'chainsaw man',
    'كايجو': 'kaiju',
    'دراغون بول سوبر': 'dragon ball super',
    'يويو': 'yu gi oh',
    'يوغي': 'yu gi oh',
    'سلام دانك': 'slam dunk',
    'كابتن ماجد': 'captain tsubasa',
    'عدنان ولينا': 'future boy conan',
    'سالي': 'sally',
    'ريمي': 'remi',
    'هايدي': 'heidi',
    'النمر المقنع': 'tiger mask',
    'غرندايزر': 'grendizer',
    'جريندايزر': 'grendizer',
    // مسلسلات/أفلام عالمية تُطلب بالعربي كثيراً («مسلسل ديكستر»).
    'ديكستر': 'dexter',
    'دكستر': 'dexter',
    'ديكستر نيو بلود': 'dexter new blood',
    'لوست': 'lost',
    'فريندز': 'friends',
    'الاصدقاء': 'friends',
    'اوفيس': 'the office',
    'ذا اوفيس': 'the office',
    'بيكي بلايندرز': 'peaky blinders',
    'فايكنجز': 'vikings',
    'ذا بويز': 'the boys',
    'الاولاد': 'the boys',
    'ويست وورلد': 'westworld',
    'دارك': 'dark',
    'مستر روبوت': 'mr robot',
    'ترو ديتيكتيف': 'true detective',
    'بيتر كول سول': 'better call saul',
    'سوبرانوز': 'the sopranos',
    'ذا سوبرانوز': 'the sopranos',
    'هاوس اوف دراغون': 'house of the dragon',
    'بيت التنين': 'house of the dragon',
    'ذا لاست اوف اس': 'the last of us',
    'فول اوت': 'fallout',
    'شوغون': 'shogun',
    'سيفيرانس': 'severance',
    'تيد لاسو': 'ted lasso',
    'ييلوستون': 'yellowstone',
    'ذا ووكينغ ديد': 'the walking dead',
    'الموتى السائرون': 'the walking dead',
    'سترينجر ثينغز': 'stranger things',
    'اشياء غريبة': 'stranger things',
    'ناركوس': 'narcos',
    'فارغو': 'fargo',
    'هانيبال': 'hannibal',
    'شيرلوك هولمز': 'sherlock',
    'لوثر': 'luther',
    'مايند هانتر': 'mindhunter',
    'ذا كراون': 'the crown',
    'التاج': 'the crown',
    'بريجرتون': 'bridgerton',
    'ايميلي في باريس': 'emily in paris',
    'جون سنو': 'game of thrones',
    'ذا ماندالوريان': 'the mandalorian',
    'اندور': 'andor',
    'لوكي': 'loki',
    'واندا فيجن': 'wandavision',
    'ذا بانشر': 'the punisher',
    'المعاقب': 'the punisher',
    'ديرديفل': 'daredevil',
    'ذا فلاش': 'the flash',
    'ارو': 'arrow',
    'سوبر ناتشورال': 'supernatural',
    'خارق للطبيعة': 'supernatural',
    'ذا بيغ بانغ ثيوري': 'the big bang theory',
    'هاو اي ميت يور مذر': 'how i met your mother',
    'بروجكت': 'the project',
    'غود فاذر': 'the godfather',
    'العراب': 'the godfather',
    'بالب فيكشن': 'pulp fiction',
    'فايت كلوب': 'fight club',
    'نادي القتال': 'fight club',
    'فوريست غامب': 'forrest gump',
    'ذا شاوشانك': 'the shawshank redemption',
    'شاوشانك': 'the shawshank redemption',
    'ذا ماتريكس': 'the matrix',
    'الماتريكس': 'the matrix',
    'جون ويك 4': 'john wick 4',
    'توب غان': 'top gun',
    'دون': 'dune',
    'كثيب': 'dune',
    'كوكو': 'coco',
    'انكانتو': 'encanto',
    'فروزن': 'frozen',
    'ملكة الثلج': 'frozen',
    'موانا': 'moana',
    'زوتوبيا': 'zootopia',
    'توي ستوري': 'toy story',
    'حكاية لعبة': 'toy story',
    'ذا ليون كينغ': 'the lion king',
    'الاسد الملك': 'the lion king',
    'هجوم على العمالقة': 'attack on titan',
    'جوجوتسو كايسن': 'jujutsu kaisen',
    'كيميتسو': 'demon slayer',
    'ماي هيرو': 'my hero academia',
    'اكاديمية بطلي': 'my hero academia',
    'ون بيس لايف اكشن': 'one piece',
    'سولو ليفلينغ': 'solo leveling',
    'فرييرين': 'frieren',
    'كايجو نمبر ايت': 'kaiju no 8',
    'دان دا دان': 'dan da dan',
    'ري زيرو': 're zero',
    'موب سايكو': 'mob psycho 100',
    'سباي فاميلي': 'spy x family',
    'عائلة الجاسوس': 'spy x family',
  };

  /// هل السؤال عن عمل سينمائي محدد؟ يعيد الطلب أو null.
  CinemaRequest? parse(String question) {
    final raw = _arabicDigits(question.trim());
    final lower = raw.toLowerCase();
    final hasKeyword = RegExp(
      r'فيلم|فلم|مسلسل|انمي|أنمي|كرتون|دراما|حلقه|حلقة|موسم|اشاهد|أشاهد|اتفرج|movie|film|series|anime|episode|season|cartoon|watch',
    ).hasMatch(lower);
    if (!hasKeyword) return null;

    int? season;
    int? episode;
    final se = RegExp(r's(\d{1,2})\s*e(\d{1,3})').firstMatch(lower);
    if (se != null) {
      season = int.parse(se.group(1)!);
      episode = int.parse(se.group(2)!);
    }
    season ??= _numberAfter(lower, const ['الموسم', 'موسم', 'season']);
    episode ??= _numberAfter(
        lower, const ['الحلقه', 'الحلقة', 'حلقه', 'حلقة', 'episode', 'ep']);

    CinemaCategory? category;
    if (RegExp(r'انمي|أنمي|anime').hasMatch(lower)) {
      category = CinemaCategory.anime;
    } else if (RegExp(r'مسلسل|series|دراما').hasMatch(lower)) {
      category = CinemaCategory.series;
    } else if (RegExp(r'فيلم|فلم|movie|film').hasMatch(lower)) {
      category = CinemaCategory.movie;
    } else if (RegExp(r'كرتون|cartoon').hasMatch(lower)) {
      category = CinemaCategory.cartoon;
    }

    var title = ' $lower ';
    // إزالة عبارات السؤال والكلمات المفتاحية والموسم/الحلقة من الاسم.
    title = title.replaceAll(
      RegExp(r's\d{1,2}\s*e\d{1,3}'),
      ' ',
    );
    for (final word in const [
      'اين اجد',
      'أين أجد',
      'وين الاقي',
      'وين ألاقي',
      'ابحث لي عن',
      'ابحثلي عن',
      'ابحث عن',
      'دور لي عن',
      'ابحثلي',
      'دور لي على',
      'دور على',
      'دوّر على',
      'ارسل لي',
      'ارسللي',
      'ارسل',
      'ابعث لي',
      'ابعثلي',
      'ابعث',
      'جيب لي',
      'جيبلي',
      'جيب',
      'هات لي',
      'هات',
      'ودني على',
      'ودني',
      'رشح لي',
      'رشحلي',
      'رشح',
      'اقترح لي',
      'اقترح',
      'انصحني ب',
      'انصحني',
      'اختر لي',
      'اخترلي',
      'اريد اشوف',
      'اريد اشاهد',
      'أريد أشاهد',
      'اريد اتفرج',
      'بدي اشاهد',
      'عايز اشاهد',
      'هل يوجد',
      'عندكم',
      'في التطبيق',
      'داخل التطبيق',
      'افتح لي',
      'افتح',
      'شغل لي',
      'شغل',
      'شغّل',
      'اعرض لي',
      'اعرض',
      'اشوف',
      'اشاهد',
      'اتفرج على',
      'اتفرج',
      'شاهد',
      'الليله',
      'الليلة',
      'اليوم',
      'هسه',
      'الان',
      'الآن',
      'بسرعه',
      'بسرعة',
      'عندي',
      'عندك',
      'لي',
      'الي',
      'إلي',
      'دلني على',
      'ارشدني الى',
      'الموسم',
      'موسم',
      'الحلقه',
      'الحلقة',
      'حلقه',
      'حلقة',
      'فيلم',
      'فلم',
      'مسلسل',
      'انمي',
      'أنمي',
      'كرتون',
      'دراما',
      'movie',
      'film',
      'series',
      'anime',
      'episode',
      'season',
      'cartoon',
      'watch',
      'find',
      'open',
      'play',
      'please',
      'من فضلك',
      'لو سمحت',
      'اريد',
      'أريد',
      'بدي',
      'عايز',
      'ابغى',
      'أبغى',
      'ممكن',
      'الاول',
      'الأول',
      'الثاني',
      'الثالث',
      'الرابع',
      'الخامس',
      'السادس',
      'السابع',
      'الثامن',
      'التاسع',
      'العاشر',
    ]) {
      title = title.replaceAll(' $word ', ' ');
    }
    title = title.replaceAll(RegExp(r'[؟?!.،,:;«»"()\-]'), ' ');
    // بقايا أمر في المقدمة فقط («ابحث لي عن انمي هجوم العمالقة»
    // كان يترك «ابحث عن» داخل الاسم فيفشل التعرف على العمل).
    title = title.replaceAll(
      RegExp(r'^\s*(ابحث|دور|دوّر|عن|لي|الي|إلي|على)\s+'),
      ' ',
    );
    title = title.replaceAll(
      RegExp(r'^\s*(ابحث|دور|دوّر|عن|لي|الي|إلي|على)\s+'),
      ' ',
    );
    // رقم الموسم/الحلقة المستخرج لا يبقى في العنوان، أما رقم الجزء
    // («افتار 2»، «جون ويك 4») فهو جزء من اسم العمل ويبقى للمطابقة.
    if (season != null || episode != null) {
      title = title.replaceAll(RegExp(r'\b\d{1,3}\b'), ' ');
    }
    title = title.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (title.length < 2) return null;
    return CinemaRequest(
      title: title,
      category: category,
      season: season,
      episode: episode,
    );
  }

  int? _numberAfter(String text, List<String> keys) {
    for (final key in keys) {
      final match = RegExp('$key\\s*(\\d{1,3})').firstMatch(text);
      if (match != null) return int.parse(match.group(1)!);
      for (final entry in _ordinals.entries) {
        if (text.contains('$key ${entry.key}')) return entry.value;
      }
    }
    return null;
  }

  String _arabicDigits(String text) {
    const eastern = '٠١٢٣٤٥٦٧٨٩';
    var out = text;
    for (var i = 0; i < eastern.length; i++) {
      out = out.replaceAll(eastern[i], '$i');
    }
    return out;
  }

  /// تطبيع للمقارنة الضبابية: همزات/تاء/تشكيل/علامات.
  static String normalizeTitle(String text) => text
      .toLowerCase()
      .replaceAll(RegExp(r'[\u064B-\u0652\u0640]'), '')
      .replaceAll(RegExp(r'[إأآ]'), 'ا')
      .replaceAll('ة', 'ه')
      .replaceAll('ى', 'ي')
      .replaceAll('ؤ', 'و')
      .replaceAll('ئ', 'ي')
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// نقحرة عربية تقريبية لمطابقة اسم عربي مكتوب خطأ مع اسم لاتيني.
  static String transliterate(String text) {
    const map = <String, String>{
      'ا': 'a',
      'ب': 'b',
      'ت': 't',
      'ث': 'th',
      'ج': 'j',
      'ح': 'h',
      'خ': 'kh',
      'د': 'd',
      'ذ': 'z',
      'ر': 'r',
      'ز': 'z',
      'س': 's',
      'ش': 'sh',
      'ص': 's',
      'ض': 'd',
      'ط': 't',
      'ظ': 'z',
      'ع': 'a',
      'غ': 'gh',
      'ف': 'f',
      'ق': 'q',
      'ك': 'k',
      'ل': 'l',
      'م': 'm',
      'ن': 'n',
      'ه': 'h',
      'و': 'w',
      'ي': 'y',
      'ة': 'a',
      'ى': 'a',
      'ؤ': 'w',
      'ئ': 'y',
      'ء': '',
    };
    final buffer = StringBuffer();
    for (final ch in normalizeTitle(text).split('')) {
      buffer.write(map[ch] ?? ch);
    }
    return buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// صيغ صوتية من النقحرة العربية: «ديكستر» ← dykstr ثم dexter
  /// (y→e وks→x)، و«لوست» ← lwst ثم lost (w→o). تُجرَّب في البحث
  /// والمطابقة معاً حتى يُفهم الاسم العربي أياً كانت كتابته.
  static Set<String> phoneticForms(String text) {
    final base = transliterate(text);
    if (base.isEmpty) return const <String>{};
    final forms = <String>{base};
    void add(String value) {
      final clean = value.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (clean.isNotEmpty) forms.add(clean);
    }

    for (final seed in List<String>.of(forms)) {
      add(seed.replaceAll('ks', 'x'));
      add(seed.replaceAll('y', 'e'));
      add(seed.replaceAll('y', 'i'));
      add(seed.replaceAll('w', 'o'));
      add(seed.replaceAll('w', 'u'));
      add(seed.replaceAll('ks', 'x').replaceAll('y', 'e').replaceAll('w', 'o'));
      add(seed.replaceAll('ks', 'x').replaceAll('y', 'i').replaceAll('w', 'u'));
      // حروف مكررة/هاء أخيرة من الكتابة العربية لا تقابل شيئاً لاتينياً.
      add(seed.replaceAll(RegExp(r'(.)\1+'), r'$1'));
      if (seed.endsWith('h')) add(seed.substring(0, seed.length - 1));
      add(seed.replaceAll('ph', 'f').replaceAll('kh', 'k'));
      // العربية لا تكتب كل الحركات: «ديكستر» dextr والمقصود dexter.
      for (final form in List<String>.of(forms)) {
        if (form.length > 3) {
          add('${form.substring(0, form.length - 1)}e'
              '${form.substring(form.length - 1)}');
          add('${form}e');
        }
      }
      add(seed.replaceAll('gh', 'g').replaceAll('sh', 'ch'));
    }
    return forms;
  }

  static int _levenshtein(String a, String b) {
    if (a == b) return 0;
    if (a.isEmpty) return b.length;
    if (b.isEmpty) return a.length;
    var prev = List<int>.generate(b.length + 1, (i) => i);
    for (var i = 1; i <= a.length; i++) {
      final cur = List<int>.filled(b.length + 1, 0)..[0] = i;
      for (var j = 1; j <= b.length; j++) {
        final cost = a[i - 1] == b[j - 1] ? 0 : 1;
        cur[j] = [
          cur[j - 1] + 1,
          prev[j] + 1,
          prev[j - 1] + cost,
        ].reduce((x, y) => x < y ? x : y);
      }
      prev = cur;
    }
    return prev[b.length];
  }

  /// كلمات لا تميّز عملاً عن آخر؛ بقاؤها في المطابقة كان أصل خطأ
  /// «ارسل لي فلم افتار» ← «إهمسي لي إن نسيت» (تطابقت «لي» وحدها).
  static const _titleStopWords = <String>{
    'لي',
    'ان',
    'في',
    'من',
    'على',
    'الى',
    'عن',
    'ما',
    'لا',
    'هو',
    'هي',
    'هذا',
    'هذه',
    'ذلك',
    'مع',
    'او',
    'ثم',
    'قد',
    'لقد',
    'كل',
    'اي',
    'the',
    'a',
    'an',
    'of',
    'and',
    'or',
    'to',
    'in',
    'on',
    'for',
    'with',
  };

  static List<String> _significantTokens(String normalized) => normalized
      .split(' ')
      .where((t) =>
          t.isNotEmpty &&
          !_titleStopWords.contains(t) &&
          (t.length >= 2 || RegExp(r'^\d+$').hasMatch(t)))
      .toList();

  static double _tokenSim(String a, String b) {
    if (a == b) return 1;
    if (RegExp(r'^\d+$').hasMatch(a) || RegExp(r'^\d+$').hasMatch(b)) {
      return 0;
    }
    final dist = _levenshtein(a, b);
    var sim = 1 - dist / (a.length > b.length ? a.length : b.length);
    // بادئة كاملة («spider» داخل «spiderman») أقوى من مجرد تشابه حروف.
    final shorter = a.length < b.length ? a : b;
    final longer = a.length < b.length ? b : a;
    if (shorter.length >= 4 && longer.startsWith(shorter) && sim < 0.85) {
      sim = 0.85;
    }
    return sim;
  }

  /// تفاصيل مطابقة صيغة واحدة: تغطية كلمات الطلب، ودقة العنوان
  /// (كم من كلماته تخص الطلب فعلاً)، وأضعف كلمة في الطلب.
  static ({double score, double coverage, double precision, double weakest})
      _pairScore(String q, String c) {
    const zero = (score: 0.0, coverage: 0.0, precision: 0.0, weakest: 0.0);
    final qt = _significantTokens(q);
    final ct = _significantTokens(c);
    if (qt.isEmpty || ct.isEmpty) return zero;
    if (q == c) {
      return (score: 1.0, coverage: 1.0, precision: 1.0, weakest: 1.0);
    }
    // رقم جزء مختلف ليس خطأ إملائياً: «افتار 2» لا يطابق «Avatar» الأول.
    final qNumbers = qt.where((t) => RegExp(r'^\d+$').hasMatch(t)).toSet();
    final cNumbers = ct.where((t) => RegExp(r'^\d+$').hasMatch(t)).toSet();
    if (qNumbers.isNotEmpty && !qNumbers.every(cNumbers.contains)) {
      return (score: 0.2, coverage: 0.2, precision: 0.0, weakest: 0.0);
    }
    var weighted = 0.0;
    var weights = 0.0;
    var weakest = 1.0;
    for (final token in qt) {
      var best = 0.0;
      for (final other in ct) {
        final sim = _tokenSim(token, other);
        if (sim > best) best = sim;
      }
      final weight = token.length.toDouble();
      weighted += best * weight;
      weights += weight;
      if (best < weakest) weakest = best;
    }
    var coverage = weights == 0 ? 0.0 : weighted / weights;
    // «spiderman» كلمة واحدة مقابل «spider man» كلمتين.
    final joinedQ = qt.join();
    final joinedC = ct.join();
    final joinedSim = 1 -
        _levenshtein(joinedQ, joinedC) /
            (joinedQ.length > joinedC.length ? joinedQ.length : joinedC.length);
    if (joinedSim >= 0.9 && joinedSim > coverage) coverage = joinedSim;
    var matched = 0;
    for (final token in ct) {
      var best = 0.0;
      for (final other in qt) {
        final sim = _tokenSim(token, other);
        if (sim > best) best = sim;
      }
      if (best >= 0.75) matched++;
    }
    var precision = matched / ct.length;
    // جزء مرقّم لم يطلبه المستخدم («Avatar 2» لمن طلب «افتار»):
    // عمل آخر من السلسلة، يُعرض بديلاً مسمى لا على أنه المطلوب.
    if (qNumbers.isEmpty && cNumbers.isNotEmpty) precision *= 0.7;
    var score = coverage * (0.65 + 0.35 * precision);
    // كلمة جوهرية في الطلب لا تقابل شيئاً في العنوان: ليس العمل نفسه
    // مهما تطابقت بقية الكلمات الصغيرة.
    if (weakest < 0.55) score = score > 0.5 ? 0.5 : score;
    return (
      score: score,
      coverage: coverage,
      precision: precision,
      weakest: weakest,
    );
  }

  /// صيغ الاسم الأصلي من الأسماء الشائعة، مع إبقاء رقم الجزء:
  /// «افتار 2» ← «avatar 2»، و«افتر» بخطأ إملائي ← «avatar».
  static Set<String> _aliasForms(String normalized) {
    final forms = <String>{};
    final numberMatch = RegExp(r'^(.*?)\s+(\d+)$').firstMatch(normalized);
    final base = numberMatch?.group(1) ?? normalized;
    final suffix = numberMatch == null ? '' : ' ${numberMatch.group(2)}';
    final exact = _aliases[base];
    if (exact != null) forms.add('$exact$suffix');
    for (final entry in _aliases.entries) {
      final key = normalizeTitle(entry.key);
      // المعنى داخل جملة أطول: «انمي هجوم العمالقة الموسم الرابع»
      // يحتوي الاسم الشائع فيُعرف باسمه الأصلي.
      if (key.length >= 4 && (base.contains(key) || key.contains(base))) {
        forms.add('${entry.value}$suffix');
        continue;
      }
      final sim = 1 -
          _levenshtein(base, key) /
              (base.length > key.length ? base.length : key.length);
      if (sim >= 0.75) forms.add('${entry.value}$suffix');
    }
    return forms;
  }

  static ({double score, double coverage, double precision, double weakest})
      _matchDetails(String query, String candidate) {
    final q = normalizeTitle(query);
    final c = normalizeTitle(cleanCinemaTitle(candidate));
    var best = (score: 0.0, coverage: 0.0, precision: 0.0, weakest: 0.0);
    if (q.isEmpty || c.isEmpty) return best;
    final qForms = <String>{q, ...phoneticForms(q), ..._aliasForms(q)};
    final cForms = <String>{c, transliterate(c)};
    for (final qForm in qForms) {
      for (final cForm in cForms) {
        final details = _pairScore(qForm, cForm);
        if (details.score > best.score) best = details;
      }
    }
    return best;
  }

  /// تشابه 0..1 صارم يتحمل أخطاء إملائية عربية وإنجليزية ونقحرة،
  /// ولا يقبل عملاً مختلفاً لمجرد كلمة مشتركة صغيرة.
  static double titleSimilarity(String query, String candidate) =>
      _matchDetails(query, candidate).score;

  /// هل هذا هو العمل المطلوب بعينه بثقة تكفي لتقديمه على أنه هو؟
  /// ما دون ذلك بديل يُسمى بديلاً صراحة أو لا يُعرض أصلاً.
  static bool isStrictTitleMatch(String query, String candidate) {
    final details = _matchDetails(query, candidate);
    return details.score >= 0.72 &&
        details.weakest >= 0.6 &&
        details.precision >= 0.5;
  }

  /// صيغ بحث شاشة السينما: الاسم كما كتبه المستخدم، واسم العمل
  /// الأصلي إن كتبه بالعربية («هجوم العمالقة» ← attack on titan،
  /// وحتى أثناء الكتابة «هجوم العما» تلمّح للاسم الكامل)، وصيغة
  /// نقحرة صوتية («ديكستر» ← dexter). حدّها ثلاث صيغ حتى لا
  /// يتضخم بحث كل الموصلات.
  static List<String> searchQueryVariants(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const <String>[];
    final normalized = normalizeTitle(trimmed);
    final variants = <String>[trimmed];
    void add(String? variant) {
      final value = variant?.trim() ?? '';
      if (value.isNotEmpty &&
          variants.length < 3 &&
          !variants.contains(value)) {
        variants.add(value);
      }
    }

    for (final form in _aliasForms(normalized)) {
      add(form);
    }
    // تلميح أثناء الكتابة: بداية اسم شائع بالعربية تكفي لبحث اسمه
    // الأصلي قبل أن يكمل المستخدم كتابته.
    if (normalized.length >= 3) {
      for (final entry in _aliases.entries) {
        final key = normalizeTitle(entry.key);
        if (key.startsWith(normalized) || normalized.startsWith(key)) {
          add(entry.value);
        }
      }
    }
    if (RegExp(r'[\u0600-\u06FF]').hasMatch(trimmed)) {
      final forms = phoneticForms(trimmed).toList()
        ..sort((a, b) => a.length.compareTo(b.length));
      // أقصر صيغة صوتية معقولة عادة أقرب للاسم الأصلي.
      for (final form in forms) {
        if (form.length >= 3) {
          add(form);
          break;
        }
      }
    }
    return variants;
  }

  List<String> _queryVariants(String title) {
    final normalized = normalizeTitle(title);
    final variants = <String>[title];
    void add(String? variant) {
      if (variant != null &&
          variant.isNotEmpty &&
          !variants.contains(variant)) {
        variants.add(variant);
      }
    }

    // اسم شائع (أو بخطأ إملائي، أو برقم جزء): جرّب اسمه الأصلي في
    // البحث أيضاً، والمطابقة الصارمة بعدها هي الحكم لا صيغة البحث.
    for (final form in _aliasForms(normalized)) {
      add(form);
    }
    for (final form in phoneticForms(title)) {
      add(form);
    }
    return variants;
  }

  List<CinemaCategory> _categories(CinemaRequest request) =>
      switch (request.category) {
        CinemaCategory.anime => const [
            CinemaCategory.anime,
            CinemaCategory.series,
          ],
        CinemaCategory.series => const [
            CinemaCategory.series,
            CinemaCategory.anime,
          ],
        CinemaCategory.movie => const [CinemaCategory.movie],
        CinemaCategory.cartoon => const [
            CinemaCategory.cartoon,
            CinemaCategory.anime,
          ],
        _ => const [
            CinemaCategory.movie,
            CinemaCategory.series,
            CinemaCategory.anime,
          ],
      };

  Future<bool> _verified(CinemaWork work, int? season, int? episode) async {
    try {
      final ok = await _verify(work, season, episode)
          .timeout(const Duration(seconds: 20), onTimeout: () => false);
      CinemaHealthRegistry.recordWork(work, success: ok);
      return ok;
    } catch (_) {
      return false;
    }
  }

  /// بحث صارم عن العمل المطلوب بعينه: لا يُقدَّم عمل مختلف على أنه هو
  /// أبداً. النسخ الأخرى من نفس العنوان بدائل تشغيل مشروعة؛ أما عمل
  /// قريب مختلف فيعود في [CinemaFindResult.alternatives] مسمى كبديل
  /// بعد التحقق من رابطه، أو لا يعود أصلاً.
  Future<CinemaFindResult> find(CinemaRequest request) async {
    final categories = _categories(request);
    final scored = <String, (CinemaWork, double)>{};

    Future<void> runVariant(String variant) async {
      final jobs = <Future<List<CinemaWork>>>[
        for (final category in categories)
          _search(variant, category)
              .timeout(const Duration(seconds: 16),
                  onTimeout: () => const <CinemaWork>[])
              .catchError((_) => const <CinemaWork>[]),
      ];
      final results = await Future.wait(jobs);
      for (final work in cleanCinemaWorks(results.expand((e) => e))) {
        if (isBlockedCinemaTitle(work.title)) continue;
        final score = titleSimilarity(request.title, work.title);
        final previous = scored[work.url];
        if (previous == null || score > previous.$2) {
          scored[work.url] = (work, score);
        }
      }
    }

    final variants = _queryVariants(request.title);
    await runVariant(variants.first);
    double bestScore() =>
        scored.values.fold(0.0, (best, e) => e.$2 > best ? e.$2 : best);
    // إن لم نصل لمطابقة شبه مؤكدة جرّب الاسم الأصلي/النقحرة أيضاً.
    for (final variant in variants.skip(1)) {
      if (bestScore() >= 0.95) break;
      await runVariant(variant);
    }

    // العمل المطلوب بعينه أولاً بالمطابقة، وبين نسخ العنوان نفسه
    // نسخة شبكتي قبل غيرها؛ إن تعطلت نسختها تُجرَّب النسخ الأخرى.
    final ranked = scored.values.toList()
      ..sort((a, b) {
        final score = b.$2.compareTo(a.$2);
        // نسخة شبكتي من العمل المطلوب بعينه تُرسل أولاً دائماً،
        // وإن تعطلت نسختها بعد التحقق تُجرَّب النسخ الأخرى.
        final bothStrict = isStrictTitleMatch(request.title, a.$1.title) &&
            isStrictTitleMatch(request.title, b.$1.title);
        if (!bothStrict && score != 0 && (a.$2 - b.$2).abs() > 0.02) {
          return score;
        }
        final shabakaty = (isShabakatyWork(b.$1) ? 1 : 0)
            .compareTo(isShabakatyWork(a.$1) ? 1 : 0);
        if (shabakaty != 0) return shabakaty;
        // أنمي سلاير آخر نسخة تُجرَّب بين نسخ العنوان نفسه.
        final slayer = (isAnimeSlayerWork(a.$1) ? 1 : 0)
            .compareTo(isAnimeSlayerWork(b.$1) ? 1 : 0);
        if (slayer != 0) return slayer;
        return score;
      });
    final strict = ranked
        .where((e) => isStrictTitleMatch(request.title, e.$1.title))
        .toList();
    // قريبون لكنهم ليسوا المطلوب بعينه (جزء آخر/عنوان أطول/تشابه جزئي)،
    // ومنهم مطابقة صارمة بعنوان مختلف عن أفضل مطابقة إن تعطلت نسختها.
    final topTitle =
        strict.isEmpty ? null : normalizeTitle(strict.first.$1.displayTitle);
    final near = ranked
        .where((e) =>
            e.$2 >= 0.55 && normalizeTitle(e.$1.displayTitle) != topTitle)
        .toList();

    Future<List<CinemaWork>> verifiedAlternatives() async {
      final alternatives = <CinemaWork>[];
      final seenTitles = <String>{};
      for (final candidate in near) {
        if (alternatives.length >= 2) break;
        final key = normalizeTitle(candidate.$1.displayTitle);
        if (!seenTitles.add(key)) continue;
        if (await _verified(candidate.$1, null, null)) {
          alternatives.add(candidate.$1);
        }
      }
      return alternatives;
    }

    if (strict.isEmpty) {
      final alternatives = await verifiedAlternatives();
      return CinemaFindResult(
        notFound: true,
        alternatives: alternatives,
      );
    }

    // تحقق فعلي قبل الزر؛ التالف يُستبدل بنسخة عاملة من نفس العنوان
    // فقط، لا بعمل آخر يُقدَّم كأنه المطلوب.
    String? broken;
    for (final candidate in strict.take(10)) {
      final work = candidate.$1;
      final sameTitle = normalizeTitle(work.displayTitle) == topTitle;
      if (!sameTitle && broken != null) break;
      if (await _verified(work, request.season, request.episode)) {
        return CinemaFindResult(
          work: work,
          season: request.season,
          episode: request.episode,
        );
      }
      broken ??= work.displayTitle;
      if (!sameTitle) break;
    }
    return CinemaFindResult(
      brokenTitle: broken,
      alternatives: await verifiedAlternatives(),
    );
  }

  /// ترشيح من مكتبة التطبيق نفسها: تصفح كتالوج القسم المطلوب،
  /// ترتيب بالنوع/المزاج المطلوب والتقييم، ثم تحقق فعلي من رابط
  /// المرشح قبل إرفاقه. لا ترشيح من خارج المكتبة ولا رابط ميت،
  /// وإن طُلب نوع بعينه فلا يُرشَّح عمل لا يؤكد تصنيفه ذلك النوع.
  Future<CinemaFindResult> recommend({
    required CinemaCategory category,
    List<String> genreTerms = const <String>[],
    Set<String> excludeTitles = const <String>{},
  }) async {
    List<CinemaWork> pool;
    try {
      pool = await _browse(category)
          .timeout(const Duration(seconds: 12),
              onTimeout: () => const <CinemaWork>[])
          .catchError((_) => const <CinemaWork>[]);
    } catch (_) {
      pool = const <CinemaWork>[];
    }
    final excluded = excludeTitles.map(normalizeTitle).toSet();
    final works = cleanCinemaWorks(pool)
        .where((w) =>
            !isBlockedCinemaTitle(w.title) &&
            w.category == category &&
            !excluded.contains(normalizeTitle(w.displayTitle)))
        .toList();
    if (works.isEmpty) return const CinemaFindResult(notFound: true);

    bool genreMatches(CinemaWork work) {
      if (genreTerms.isEmpty) return true;
      final haystack =
          normalizeTitle('${work.genres.join(' ')} ${work.description}');
      return genreTerms.any((term) => haystack.contains(normalizeTitle(term)));
    }

    final matching = works.where(genreMatches).toList();
    if (genreTerms.isNotEmpty && matching.isEmpty) {
      return const CinemaFindResult(genreUnavailable: true);
    }
    // ترشيح شبكتي أولاً 100% بشرط عمل رابطه، ثم بقية المصادر
    // بطبقات الصحة؛ وداخل كل مجموعة التقييم ثم البوستر ثم السنة.
    // أنمي سلاير أخيراً في ترشيح الأنمي.
    final ranked = (genreTerms.isEmpty ? works : matching)
      ..sort((a, b) {
        final slayer = (isAnimeSlayerWork(a) ? 1 : 0)
            .compareTo(isAnimeSlayerWork(b) ? 1 : 0);
        if (slayer != 0) return slayer;
        final shabakaty =
            (isShabakatyWork(b) ? 1 : 0).compareTo(isShabakatyWork(a) ? 1 : 0);
        if (shabakaty != 0) return shabakaty;
        final tier = CinemaHealthRegistry.tierOf(a)
            .compareTo(CinemaHealthRegistry.tierOf(b));
        if (tier != 0) return tier;
        final rating = (b.rating ?? 0).compareTo(a.rating ?? 0);
        if (rating != 0) return rating;
        final poster = ((b.posterUrl ?? '').isNotEmpty ? 1 : 0)
            .compareTo((a.posterUrl ?? '').isNotEmpty ? 1 : 0);
        if (poster != 0) return poster;
        return (b.year ?? 0).compareTo(a.year ?? 0);
      });

    // تحقق فعلي متتابع حتى أول رابط يعمل؛ الميت يُتخطى لا يُرشَّح.
    final seenTitles = <String>{};
    var checkedShabakaty = 0;
    var checkedOthers = 0;
    for (final work in ranked) {
      if (isShabakatyWork(work)) {
        if (checkedShabakaty >= 10) continue;
      } else if (checkedOthers >= 6) {
        continue;
      }
      if (!seenTitles.add(normalizeTitle(work.displayTitle))) continue;
      if (isShabakatyWork(work)) {
        checkedShabakaty++;
      } else {
        checkedOthers++;
      }
      if (await _verified(work, null, null)) {
        return CinemaFindResult(work: work);
      }
    }
    return const CinemaFindResult(notFound: true);
  }

  static Future<List<CinemaWork>> _defaultBrowse(
      CinemaCategory category) async {
    // نفس كاش/محمّل شاشة السينما: إن كان القسم مجلوباً أو
    // مجلوباً مسبقاً فالترشيح فوري، وإلا نتائج تدريجية تُلتقط
    // عند المهلة بدل انتظار أبطأ موصّل.
    var partial = const <CinemaWork>[];
    try {
      final first = await CinemaCatalogLoader.shared.load(category,
          onProgress: (progress) {
        if (progress.works.isNotEmpty) partial = progress.works;
      }).timeout(const Duration(seconds: 12));
      if (first.length >= 24) return first;
      partial = first;
    } on TimeoutException {
      if (partial.length >= 24) return partial;
    } catch (_) {
      if (partial.isNotEmpty) return partial;
    }
    if (partial.length >= 24) return partial;
    var secondPartial = const <CinemaWork>[];
    try {
      final second = await CinemaCatalogLoader.shared.load(category, page: 2,
          onProgress: (progress) {
        if (progress.works.isNotEmpty) secondPartial = progress.works;
      }).timeout(const Duration(seconds: 8));
      return <CinemaWork>[...partial, ...second];
    } catch (_) {
      return <CinemaWork>[...partial, ...secondPartial];
    }
  }

  static Future<List<CinemaWork>> _defaultSearch(
    String query,
    CinemaCategory category,
  ) async {
    // حد تزامن: عشرات البحوث دفعة واحدة تخنق اتصالاً بطيئاً
    // وتؤخر النتائج السريعة نفسها؛ دفعات من 8 بمهلة لكل موصّل.
    final connectors = CinemaCatalogConnectors.forCategory(
      category,
      providerIds: cinemaStandardProviderIds.toSet(),
    );
    final output = <CinemaWork>[];
    for (var start = 0; start < connectors.length; start += 8) {
      final batch = connectors.skip(start).take(8);
      final responses = await Future.wait(<Future<List<CinemaWork>>>[
        for (final connector in batch)
          connector
              .search(query, category)
              .timeout(
                  connector.id == shabakatyProviderId
                      ? const Duration(seconds: 14)
                      : const Duration(seconds: 8),
                  onTimeout: () => const <CinemaWork>[])
              .catchError((_) => const <CinemaWork>[]),
      ]);
      output.addAll(responses.expand((e) => e));
    }
    return output;
  }

  /// تحقق فعلي سريع: تفاصيل العمل، وجود الموسم/الحلقة المطلوبة،
  /// استخراج مصدر تشغيل، ثم فحص استجابة المصدر نفسه.
  static Future<bool> _defaultVerify(
    CinemaWork work,
    int? season,
    int? episode,
  ) async {
    final connector = CinemaCatalogConnectors.forWork(work);
    if (connector == null) return false;
    final details = await connector.details(work).timeout(
          const Duration(seconds: 14),
        );
    CinemaLearnedTitles.record(work, details.title);
    String pageUrl = work.url;
    if (episode != null || season != null) {
      CinemaEpisode? found;
      for (final s in details.seasons) {
        if (season != null && s.number != season) continue;
        for (final e in s.episodes) {
          if (episode == null || e.number == episode) {
            found = e;
            break;
          }
        }
        if (found != null) break;
      }
      if (found == null) return false;
      pageUrl = found.url;
    }
    final sources = await connector.resolve(pageUrl).timeout(
          const Duration(seconds: 18),
        );
    if (sources.isEmpty) return false;
    for (final source in sources.take(3)) {
      if (await probeStreamUrl(source.url, headers: source.headers)) {
        return true;
      }
      for (final fallback in source.fallbackUrls.take(2)) {
        if (await probeStreamUrl(fallback, headers: source.headers)) {
          return true;
        }
      }
    }
    return false;
  }
}

/// فحص سريع فعلي لرابط تشغيل/بث: طلب جزئي ومهلة قصيرة.
/// يقبل 200/206 فقط؛ أي فشل يعني لا يُرفق الزر.
Future<bool> probeStreamUrl(
  String url, {
  Map<String, String> headers = const <String, String>{},
  Duration timeout = const Duration(seconds: 6),
}) async {
  final uri = Uri.tryParse(url);
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
    return false;
  }
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final request = await client.getUrl(uri).timeout(timeout);
    request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-1023');
    request.headers.set(
        HttpHeaders.userAgentHeader, 'Mozilla/5.0 (Linux; Android 13) AramTV');
    headers.forEach((key, value) {
      try {
        request.headers.set(key, value);
      } catch (_) {}
    });
    final response = await request.close().timeout(timeout);
    await response.drain<void>().timeout(timeout).catchError((_) {});
    return response.statusCode == 200 || response.statusCode == 206;
  } catch (_) {
    return false;
  } finally {
    client.close(force: true);
  }
}
