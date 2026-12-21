import 'assistant_intent.dart';

/// فهم الجمل غير المفهومة/الناقصة/المخطئة (البند 7).
///
/// طبقة محلية حتمية فوق [AssistantIntentClassifier] الحالي دون تعديله:
/// تطبيع عراقي (چ/گ/پ/ڤ، أرقام مشرقية، همزات/ة/ى، حروف مكررة)،
/// تصحيح أخطاء شائعة وتوسيع اختصارات («الريال»، «البرشا»، «شوكت»،
/// «وين»، «فلم») وتصحيح إملائي قريب لكلمات الإشارة، ثم استنتاج قصد
/// مرجّح مع درجة ثقة وبدائل. السؤال التوضيحي العراقي الواحد يظهر
/// فقط عند استحالة الحسم: كلام فارغ/مبعثر، ضمير بلا سياق («ترتيبه؟»
/// دون حديث سابق)، أو جملة ناقصة تنتهي بحرف جر/عطف. الكلام العادي
/// والدردشة والتحية لا تُقابل بسؤال توضيحي أبداً.
///
/// الاستعمال المتوقَّع من خدمة المساعد:
/// ```dart
/// final understanding = const AssistantUnderstandingEngine().understand(
///   question,
///   contextTeam: memoryTeam,       // من AssistantMemory إن وُجد
///   contextIntent: lastIntent,
///   lastSubjectLabel: memory.lastSubject?.label,
/// );
/// if (understanding.needsClarification) {
///   return AssistantReply(text: understanding.clarificationQuestion!);
/// }
/// final norm = understanding.corrected; // يُغذّى للمصنّف/الخدمة
/// ```

/// بديل قصد محتمل مع ثقته وسبب ترجيحه.
class AssistantIntentAlternative {
  const AssistantIntentAlternative({
    required this.intent,
    required this.confidence,
    required this.reason,
  });

  final AssistantIntent intent;

  /// 0..1، دائماً أقل من ثقة القصد المرجّح عند وجوده.
  final double confidence;

  /// سبب عربي قصير («وردت كلمة قناة»).
  final String reason;
}

/// نتيجة فهم رسالة واحدة.
class AssistantUnderstanding {
  const AssistantUnderstanding({
    required this.original,
    required this.normalized,
    required this.corrected,
    required this.intent,
    required this.intentResult,
    required this.confidence,
    required this.alternatives,
    required this.corrections,
    required this.isFollowUp,
    required this.needsClarification,
    this.clarificationQuestion,
  });

  /// نص المستخدم كما وصل.
  final String original;

  /// بعد التطبيع العراقي فقط.
  final String normalized;

  /// بعد التصحيح وتوسيع الاختصارات؛ هذا ما يُغذّى للمصنّف والخدمة.
  final String corrected;

  /// القصد المرجّح، أو null إن استحال الحسم (كلام مبعثر/فارغ).
  final AssistantIntent? intent;

  /// نتيجة المصنّف الحالي على [corrected] إن أمكن تصنيفها.
  final AssistantIntentResult? intentResult;

  /// درجة ثقة القصد المرجّح 0..1.
  final double confidence;

  /// بدائل مرتبة تنازلياً بالثقة (حتى ٣)، بلا القصد المرجّح.
  final List<AssistantIntentAlternative> alternatives;

  /// وصف عربي لكل تصحيح طُبّق («الريال ← ريال مدريد»).
  final List<String> corrections;

  /// متابعة لحديث سابق (ضمير/سؤال قصير) حُلّت بالسياق الممرَّر.
  final bool isFollowUp;

  /// true فقط عند استحالة الحسم؛ عندها [clarificationQuestion] موجود.
  final bool needsClarification;

  /// سؤال توضيحي عراقي واحد ذكي، أو null إن حُسم القصد.
  final String? clarificationQuestion;

  AssistantTeam? get team => intentResult?.team;
}

class AssistantUnderstandingEngine {
  const AssistantUnderstandingEngine({
    AssistantIntentClassifier classifier = const AssistantIntentClassifier(),
  }) : _classifier = classifier;

  final AssistantIntentClassifier _classifier;

  /// فهم رسالة [raw] مع سياق اختياري من الذاكرة/الخدمة.
  AssistantUnderstanding understand(
    String raw, {
    AssistantTeam? contextTeam,
    AssistantIntent? contextIntent,
    String? lastSubjectLabel,
  }) {
    final normalized = normalizeIraqi(raw);
    final (corrected, corrections) = correct(normalized);

    AssistantUnderstanding clarify(
      String question, {
      AssistantIntent? intent,
      AssistantIntentResult? result,
      double confidence = 0.2,
      List<AssistantIntentAlternative> alternatives =
          const <AssistantIntentAlternative>[],
    }) =>
        AssistantUnderstanding(
          original: raw,
          normalized: normalized,
          corrected: corrected,
          intent: intent,
          intentResult: result,
          confidence: confidence,
          alternatives: alternatives,
          corrections: corrections,
          isFollowUp: false,
          needsClarification: true,
          clarificationQuestion: question,
        );

    // فارغ/مبعثر: لا حروف ذات معنى، أو حرف واحد مكرر، أو رموز فقط.
    if (_isGibberish(normalized)) {
      return clarify(
        'حبيبي، ما وصلتني رسالتك واضحة؛ تقصد قناة لو مباراة لو فيلم؟',
        confidence: 0,
      );
    }

    final words = corrected.split(' ').where((w) => w.isNotEmpty).toList();
    final hasContext = contextTeam != null ||
        contextIntent != null ||
        (lastSubjectLabel != null && lastSubjectLabel.isNotEmpty);
    final pronounFollowUp = _hasFollowUpPronoun(corrected);
    final isFollowUp = pronounFollowUp && hasContext;

    // تحية/دردشة اجتماعية قصيرة: قصد واضح لا يحتاج توضيحاً.
    if (_isGreeting(corrected)) {
      return AssistantUnderstanding(
        original: raw,
        normalized: normalized,
        corrected: corrected,
        intent: AssistantIntent.chat,
        intentResult: _classifier.classify(
          corrected,
          contextTeam: contextTeam,
          contextIntent: contextIntent,
        ),
        confidence: 0.95,
        alternatives: const <AssistantIntentAlternative>[],
        corrections: corrections,
        isFollowUp: false,
        needsClarification: false,
      );
    }

    final result = _classifier.classify(
      corrected,
      contextTeam: contextTeam,
      contextIntent: contextIntent,
    );
    final alternatives = _alternatives(corrected, result.intent);

    // جملة ناقصة تنتهي بحرف جر/عطف ولا موضوع بعدها، بلا سياق يحلّها.
    const dangling = <String>{'عن', 'على', 'في', 'الى', 'و', 'لو', 'مع', 'من'};
    final incomplete =
        words.length <= 4 && dangling.contains(words.last) && !hasContext;

    // ضمير متابعة بلا أي سياق ولا فريق/موضوع مذكور: يستحيل الحسم.
    final namedSubject = result.team != null ||
        result.player != null ||
        _classifier.subjectWords(corrected).isNotEmpty;
    final orphanPronoun =
        pronounFollowUp && !hasContext && !namedSubject && words.length <= 4;

    if (incomplete || orphanPronoun) {
      final subject = lastSubjectLabel;
      return clarify(
        subject != null && subject.isNotEmpty
            ? 'تقصد «$subject» لو شي ثاني؟ گولي اسمه وأكملّك.'
            : 'حبيبي، تقصد منو بالضبط؟ گولي اسم الفريق أو القناة أو العمل وأجاوبك فوراً.',
        intent: result.intent == AssistantIntent.chat ? null : result.intent,
        result: result,
        confidence: 0.3,
        alternatives: alternatives,
      );
    }

    // درجة الثقة من إشارات المصنّف واكتمال الجملة.
    var confidence = switch ((result.confident, result.ambiguous)) {
      (true, false) => 0.92,
      (true, true) => 0.68,
      (false, true) => 0.45,
      (false, false) => 0.58,
    };
    if (result.team != null && !result.fromContext) confidence += 0.04;
    if (isFollowUp && result.intent != AssistantIntent.chat) {
      confidence = confidence < 0.8 ? 0.8 : confidence;
    }
    if (corrections.isNotEmpty) confidence -= 0.03;
    confidence = confidence.clamp(0.05, 0.98);

    // غموض حقيقي بلا موضوع مذكور وبديل قريب: سؤال واحد يحسمه.
    if (result.ambiguous &&
        !result.confident &&
        !namedSubject &&
        alternatives.isNotEmpty &&
        alternatives.first.confidence >= confidence - 0.15) {
      return clarify(
        'حبيبي، تقصد ${intentLabel(result.intent)} لو '
        '${intentLabel(alternatives.first.intent)}؟',
        intent: result.intent,
        result: result,
        confidence: confidence,
        alternatives: alternatives,
      );
    }

    return AssistantUnderstanding(
      original: raw,
      normalized: normalized,
      corrected: corrected,
      intent: result.intent,
      intentResult: result,
      confidence: confidence,
      alternatives: alternatives,
      corrections: corrections,
      isFollowUp: isFollowUp,
      needsClarification: false,
    );
  }

  /// تسمية عربية قصيرة لقصد، للسؤال التوضيحي والعرض.
  static String intentLabel(AssistantIntent intent) => switch (intent) {
        AssistantIntent.nextMatch => 'مباراة قادمة وقناتها',
        AssistantIntent.matchResult => 'نتيجة مباراة',
        AssistantIntent.statistics => 'ترتيب وإحصائيات',
        AssistantIntent.channel => 'قناة',
        AssistantIntent.cinema => 'فيلم أو مسلسل',
        AssistantIntent.recommend => 'ترشيح تشاهده',
        AssistantIntent.news => 'أخبار',
        AssistantIntent.teamInfo => 'معلومات فريق',
        AssistantIntent.image => 'صورة',
        AssistantIntent.section => 'قسم بالتطبيق',
        AssistantIntent.workStory => 'قصة العمل',
        AssistantIntent.appQuestion => 'سؤال عن التطبيق',
        AssistantIntent.chat => 'دردشة',
      };

  /// تطبيع عراقي/عربي موحّد يطابق صيغة المصنّف الحالي: أحرف صغيرة،
  /// أرقام مشرقية ← غربية، بلا تشكيل/ترقيم، همزات وة/ى موحدة،
  /// وحروف عراقية (چ گ پ ڤ) ← مقابلها الفصيح، وحروف مكررة ٣+ ← واحد.
  static String normalizeIraqi(String text) {
    const arabicDigits = '٠١٢٣٤٥٦٧٨٩';
    var result = text.toLowerCase();
    for (var i = 0; i < arabicDigits.length; i++) {
      result = result.replaceAll(arabicDigits[i], '$i');
    }
    result = result
        .replaceAll(RegExp(r'[\u064B-\u0652\u0640]'), '')
        .replaceAll(RegExp(r'[إأآ]'), 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي')
        .replaceAll('ؤ', 'و')
        .replaceAll('ئ', 'ي')
        .replaceAll('چ', 'ج')
        .replaceAll('گ', 'ك')
        .replaceAll('پ', 'ب')
        .replaceAll('ڤ', 'ف')
        .replaceAllMapped(
          RegExp(r'(.)\1{2,}'),
          (match) => match.group(1)!,
        )
        .replaceAll(RegExp(r'[؟?!.،,:;«»"()\[\]{}]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return result;
  }

  /// تصحيح نص مطبَّع: أخطاء شائعة، اختصارات فرق/دوريات، كلمات عراقية
  /// ← مقابلها الذي تعرفه إشارات المصنّف، وتصحيح إملائي قريب لكلمات
  /// الإشارة. يرجع (النص المصحح، وصف التصحيحات).
  (String, List<String>) correct(String normalized) {
    final corrections = <String>[];
    // عبارات متعددة الكلمات أولاً («في اي بي 2»، «ما تشتغل»).
    var text = normalized;
    const phrases = <String, String>{
      'في اي بي 2': 'vip2',
      'في اي بي': 'vip',
      'فيب 2': 'vip2',
      'بي ان سبورت': 'beIN SPORTS',
      'بين سبورت': 'beIN SPORTS',
      'ما تشتغل': 'لا تعمل',
      'ما يشتغل': 'لا يعمل',
      'بدون صوره': 'بلا غلاف',
      'ماكو صوره': 'بلا غلاف',
      'حلقات مبعثره': 'حلقات منفصله',
    };
    phrases.forEach((from, to) {
      if (text.contains(from)) {
        text = text.replaceAll(from, to);
        corrections.add('$from ← $to');
      }
    });
    final out = <String>[];
    for (final word in text.split(' ')) {
      if (word.isEmpty) continue;
      final replacement = _wordFixes[word];
      if (replacement != null) {
        if (replacement != word) corrections.add('$word ← $replacement');
        out.add(replacement);
        continue;
      }
      final fuzzy = _fuzzyFix(word);
      if (fuzzy != null) {
        corrections.add('$word ← $fuzzy');
        out.add(fuzzy);
        continue;
      }
      out.add(word);
    }
    return (out.join(' '), corrections);
  }

  // ------------------------------------------------------------ داخلي

  /// أخطاء/اختصارات/عراقيات معروفة بصيغتها المطبَّعة.
  static const Map<String, String> _wordFixes = <String, String>{
    // عراقي ← ما تعرفه إشارات المصنّف.
    'شوكت': 'متى',
    'وين': 'اين',
    'شلون': 'كيف',
    'ليش': 'لماذا',
    'هسه': 'الان',
    'باجر': 'غدا',
    'بكره': 'غدا',
    'اريدن': 'اريد',
    'ابي': 'اريد',
    'ابغي': 'اريد',
    'عايز': 'اريد',
    'بدي': 'اريد',
    'جيبلي': 'اعطني',
    'هات': 'اعطني',
    'شوفلي': 'ابحث لي',
    'دورلي': 'ابحث لي',
    'لكالي': 'ابحث لي',
    'رشحلي': 'رشح لي',
    'وريني': 'اعرض',
    'فرجيني': 'اعرض',
    'شكد': 'كم',
    // أخطاء إملائية شائعة.
    'قنات': 'قناه',
    'مباره': 'مباراه',
    'مبارات': 'مباراه',
    'نتيجت': 'نتيجه',
    'احبار': 'اخبار',
    'حلقت': 'حلقه',
    'قصت': 'قصه',
    'فلم': 'فيلم',
    'افلم': 'فيلم',
    'مسلسلات': 'مسلسل',
    // مفردات مجال رياضة/سينما بأخطاء وعراقيات شائعة.
    'اوفسايد': 'تسلل',
    'اوف سايد': 'تسلل',
    'بلنتي': 'ركله جزاء',
    'بنلتي': 'ركله جزاء',
    'تشكليله': 'تشكيله',
    'تشكيليه': 'تشكيله',
    'هدافين': 'هداف',
    'انميات': 'انمي',
    'مخرجج': 'مخرج',
    'الفلاش': 'فلاش',
    'فلاشش': 'فلاش',
    'flach': 'flash',
    'فيب': 'vip',
    'فيب2': 'vip2',
    'فيب 2': 'vip2',
    'في اي بي': 'vip',
    'vip2': 'vip2',
    'بين سبورت': 'beIN SPORTS',
    'بي ان سبورت': 'beIN SPORTS',
    'بين': 'beIN',
    'ما تشتغل': 'لا تعمل',
    'ماتشتغل': 'لا تعمل',
    'ما يشتغل': 'لا يعمل',
    'مايشتغل': 'لا يعمل',
    'عطلانه': 'لا تعمل',
    'خربانه': 'لا تعمل',
    'بدون صوره': 'بلا غلاف',
    'ماكو صوره': 'بلا غلاف',
    'حلقات مبعثره': 'حلقات منفصله',
    'falsh': 'flash',
    'كارايتين': 'كراتين',
    'انيميركو': 'انمي',
    'chanel': 'channel',
    'movi': 'movie',
    'mach': 'match',
    'scroe': 'score',
    'nesw': 'news',
    // اختصارات فرق ودوريات.
    'الريال': 'ريال مدريد',
    'البرشا': 'برشلونه',
    'البارسا': 'برشلونه',
    'برشا': 'برشلونه',
    'اليونايتد': 'مانشستر يونايتد',
    'السيتي': 'مانشستر سيتي',
    'الليفر': 'ليفربول',
    'البايرن': 'بايرن ميونخ',
    'الانتر': 'انتر ميلان',
    'الاتلتي': 'اتلتيكو مدريد',
    'الاتليتي': 'اتلتيكو مدريد',
    'الباريسي': 'باريس سان جيرمان',
    'الشامبيونز': 'دوري ابطال اوروبا',
    'البريميرليغ': 'الدوري الانجليزي',
    'الليغا': 'الدوري الاسباني',
    'الكالتشيو': 'الدوري الايطالي',
    'البوندسليغا': 'الدوري الالماني',
  };

  /// كلمات إشارة يُصحَّح قربها الإملائي (مسافة تحرير ١، أو ٢ للطويلة)،
  /// بشرط نفس الحرف الأول وتفرّد الأقرب، فلا تُمس أسماء الفرق/الأعمال.
  static const Set<String> _signalVocab = <String>{
    'قناه',
    'مباراه',
    'نتيجه',
    'ترتيب',
    'اخبار',
    'خبر',
    'فيلم',
    'مسلسل',
    'انمي',
    'حلقه',
    'قصه',
    'موعد',
    'القادمه',
    'نقاط',
    'مركز',
    'احصائيات',
    'احصاييات',
    'صوره',
    'رشح',
    'اشاهد',
    'اتفرج',
    'معلومات',
    'المطور',
    'الاعدادات',
    'السينما',
    'البث',
    'الجدول',
    'الاخبار',
    'الاعلانات',
    'التنزيلات',
    'الاشعارات',
    'المفضله',
    'التفعيل',
    'مصادر',
    // إشارات مجال تُصحَّح إملائياً قربها («تشكيلة/هداف/مخرج»).
    'تشكيله',
    'هداف',
    'مخرج',
    'تسلل',
    'مدرب',
    'تقييم',
    'موسم',
    'بطوله',
    'دوري',
    'ملعب',
    'ممثل',
  };

  String? _fuzzyFix(String word) {
    if (word.length < 4 || _signalVocab.contains(word)) return null;
    // ضمير ملحق بكلمة إشارة («ترتيبه/قناتها») ليس خطأ إملائياً.
    if (word.endsWith('ها') &&
        _signalVocab.contains(word.substring(0, word.length - 2))) {
      return null;
    }
    if (word.endsWith('ه')) {
      final stem = word.substring(0, word.length - 1);
      if (_signalVocab.contains(stem) || _wordFixes.containsKey(stem)) {
        return null;
      }
    }
    if (RegExp(r'[0-9]').hasMatch(word)) return null;
    // اسم فريق معروف وحده لا يُصحَّح أبداً.
    if (_classifier.findTeam(word) != null) return null;
    final limit = word.length >= 7 ? 2 : 1;
    String? best;
    var bestDistance = limit + 1;
    var tied = false;
    for (final candidate in _signalVocab) {
      if (candidate[0] != word[0]) continue;
      final distance = _editDistance(word, candidate, limit);
      if (distance < bestDistance) {
        best = candidate;
        bestDistance = distance;
        tied = false;
      } else if (distance == bestDistance && distance <= limit) {
        tied = true;
      }
    }
    return (!tied && bestDistance <= limit) ? best : null;
  }

  static int _editDistance(String a, String b, int limit) {
    if ((a.length - b.length).abs() > limit) return limit + 1;
    var previous = List<int>.generate(b.length + 1, (i) => i);
    for (var i = 1; i <= a.length; i++) {
      final current = <int>[i];
      var rowMin = i;
      for (var j = 1; j <= b.length; j++) {
        final cost = a[i - 1] == b[j - 1] ? 0 : 1;
        var value = previous[j] + 1;
        if (current[j - 1] + 1 < value) value = current[j - 1] + 1;
        if (previous[j - 1] + cost < value) value = previous[j - 1] + cost;
        current.add(value);
        if (value < rowMin) rowMin = value;
      }
      if (rowMin > limit) return limit + 1;
      previous = current;
    }
    return previous[b.length];
  }

  bool _isGibberish(String normalized) {
    if (normalized.isEmpty) return true;
    final letters = normalized.replaceAll(RegExp(r'[^a-z\u0600-\u06FF]'), '');
    if (letters.length < 2) return true;
    // حرف واحد مكرر بصيغ مختلفة («اااا»، «هههه» ضحكاً لا طلباً).
    if (letters.split('').toSet().length == 1) return true;
    return false;
  }

  bool _isGreeting(String corrected) {
    const greetings = <String>{
      'هلا',
      'اهلا',
      'مرحبا',
      'السلام عليكم',
      'سلام',
      'شلونك',
      'كيف حالك',
      'شخبارك',
      'اخبارك',
      'صباح الخير',
      'مساء الخير',
      'هاي',
      'hello',
      'hi',
    };
    if (greetings.contains(corrected)) return true;
    final words = corrected.split(' ');
    return words.length <= 3 &&
        greetings.any((g) => corrected.startsWith('$g '));
  }

  bool _hasFollowUpPronoun(String corrected) {
    const pronouns = <String>{
      'هذا',
      'هاي',
      'هذه',
      'هو',
      'هي',
      'نفسه',
      'نفسها',
      'ترتيبه',
      'ترتيبها',
      'قناته',
      'قناتها',
      'نتيجته',
      'نتيجتها',
      'اخباره',
      'اخبارها',
      'قصته',
      'قصتها',
      'مباراته',
      'مباراتها',
      'مركزه',
      'مركزها',
      'نقاطه',
      'نقاطها',
      'مخرجه',
      'مخرجها',
      'بطله',
      'بطلها',
      'مدربهم',
      'تشكيلتهم',
      'هدافه',
      'عمره',
    };
    return corrected.split(' ').any(pronouns.contains);
  }

  /// بدائل من كلمات إشارة وردت فعلاً، عدا القصد المرجّح.
  List<AssistantIntentAlternative> _alternatives(
    String corrected,
    AssistantIntent primary,
  ) {
    const signals = <AssistantIntent, List<String>>{
      AssistantIntent.nextMatch: <String>['مباراه', 'القادمه', 'موعد', 'متى'],
      AssistantIntent.matchResult: <String>['نتيجه', 'فاز', 'انتهت', 'خسر'],
      AssistantIntent.statistics: <String>[
        'ترتيب',
        'نقاط',
        'مركز',
        'احصائيات',
        'احصاييات'
      ],
      AssistantIntent.channel: <String>['قناه'],
      AssistantIntent.cinema: <String>['فيلم', 'مسلسل', 'انمي', 'حلقه'],
      AssistantIntent.recommend: <String>['رشح', 'اشاهد', 'اتفرج'],
      AssistantIntent.news: <String>['اخبار', 'خبر'],
      AssistantIntent.teamInfo: <String>['معلومات', 'وضع'],
      AssistantIntent.image: <String>['صوره'],
      AssistantIntent.workStory: <String>['قصه', 'قصته', 'قصتها'],
    };
    final scored = <(AssistantIntent, int, String)>[];
    for (final entry in signals.entries) {
      if (entry.key == primary) continue;
      final hits = entry.value.where(corrected.contains).toList();
      if (hits.isNotEmpty) {
        scored.add((entry.key, hits.length, 'وردت كلمة «${hits.first}»'));
      }
    }
    scored.sort((a, b) => b.$2.compareTo(a.$2));
    return <AssistantIntentAlternative>[
      for (var i = 0; i < scored.length && i < 3; i++)
        AssistantIntentAlternative(
          intent: scored[i].$1,
          confidence: 0.45 - i * 0.08,
          reason: scored[i].$3,
        ),
    ];
  }
}
