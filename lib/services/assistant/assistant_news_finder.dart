import '../news/football_news_service.dart';
import 'assistant_intent.dart';

/// نتيجة مطابقة خبر واحد لوصف المستخدم داخل أخبار التطبيق.
class AssistantNewsMatch {
  const AssistantNewsMatch({
    required this.item,
    required this.score,
    required this.exact,
    required this.matchedTerms,
    required this.totalTerms,
  });

  final FootballNewsItem item;
  final double score;

  /// كل مصطلحات الوصف وُجدت في العنوان/الملخص: مطابقة دقيقة.
  /// غير ذلك فهي مقاربة للوصف وتُسمّى كذلك صراحة للمستخدم.
  final bool exact;
  final int matchedTerms;
  final int totalTerms;
}

/// بحث محلي حقيقي في أخبار التطبيق عن نادٍ/لاعب/موضوع وصفه المستخدم.
///
/// لا اختراع: المطابقة من عنوان الخبر وملخصه ومتنه العربي المعروض
/// نفسه، بدرجات (عنوان > ملخص > متن، عبارة كاملة > كلمات متفرقة،
/// أخطاء إملائية خفيفة مقبولة)، وحدّ أدنى صارم حتى لا يُقدَّم خبر
/// بعيد على أنه المطلوب. أسماء اللاعبين/الفرق بصيغها العربية
/// واللاتينية تُعامل مصطلحاً واحداً («Mbappe» يطابق «مبابي»).
class AssistantNewsFinder {
  const AssistantNewsFinder();

  /// كلمات أمر/سؤال لا تصنع وصف خبر وحدها.
  static const _stopWords = <String>{
    'خبر',
    'الخبر',
    'اخبار',
    'الاخبار',
    'اخر',
    'احدث',
    'جديد',
    'الجديد',
    'شنو',
    'شكو',
    'ما',
    'ماذا',
    'هل',
    'عن',
    'في',
    'من',
    'الى',
    'الي',
    'على',
    'علي',
    'اريد',
    'ابغى',
    'بدي',
    'عايز',
    'ابحث',
    'دور',
    'دوّر',
    'جيب',
    'اذكر',
    'اذكرلي',
    'قل',
    'گول',
    'اعرض',
    'وريني',
    'ارسل',
    'ابعث',
    'لي',
    'لنا',
    'اليوم',
    'هسه',
    'الان',
    'صار',
    'حدث',
    'ويا',
    'مع',
    'حول',
    'بخصوص',
    'قصة',
    'قصه',
    'تفاصيل',
    'اكو',
    'يوجد',
    'توجد',
    'عندك',
    'عندكم',
    'بالتطبيق',
    'في التطبيق',
    'news',
    'latest',
    'about',
    'the',
    'what',
    'happened',
    'with',
    'any',
  };

  /// تطبيع عربي موحد للمطابقة (نفس قواعد خدمة المساعد).
  static String normalize(String text) {
    const arabicDigits = '٠١٢٣٤٥٦٧٨٩';
    var result = text.toLowerCase();
    for (var i = 0; i < arabicDigits.length; i++) {
      result = result.replaceAll(arabicDigits[i], '$i');
    }
    return result
        .replaceAll(RegExp(r'[\u064B-\u0652\u0640]'), '')
        .replaceAll(RegExp(r'[إأآ]'), 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي')
        .replaceAll('ؤ', 'و')
        .replaceAll('ئ', 'ي')
        .replaceAll(RegExp(r'[؟?!.،,:;«»"()\[\]{}|/\\-]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// مصطلحات وصف الخبر من رسالة مطبَّعة: بلا كلمات الأمر والسؤال،
  /// وبلا اسم الفريق/اللاعب (يُمرَّر منفصلاً بإشاراته المستعارة).
  static List<String> subjectTerms(
    String norm, {
    AssistantTeam? team,
    AssistantPlayer? player,
  }) {
    var text = ' $norm ';
    final removePhrases = <String>[
      if (team != null) ...team.aliases,
      if (player != null) ...player.aliases,
    ]..sort((a, b) => b.length.compareTo(a.length));
    for (final phrase in removePhrases) {
      text = text.replaceAll(' $phrase ', ' ');
    }
    final terms = <String>[];
    for (final token in text.split(' ')) {
      final word = token.trim();
      if (word.isEmpty || _stopWords.contains(word)) continue;
      // سوابق ملتصقة شائعة: «للهلال/بالانتقال» تبقى كلمة وصف.
      if (word.length < 3 && !RegExp(r'^[a-z0-9]+$').hasMatch(word)) {
        continue;
      }
      if (!terms.contains(word)) terms.add(word);
    }
    return terms;
  }

  /// مجموعات أسماء مستعارة مع استبعاداتها: أي صيغة في السؤال
  /// تطابق أي صيغة في الخبر، بعد حذف أسماء فرق قريبة ليست
  /// المطلوب («انتر ميلان» لا يطابق بحث «ميلان»).
  static List<(List<String>, List<String>)> _aliasGroups({
    AssistantTeam? team,
    AssistantPlayer? player,
  }) =>
      <(List<String>, List<String>)>[
        if (team != null)
          (
            <String>[
              normalize(team.arabicName),
              ...team.aliases.map(normalize),
              team.key,
              ...team.espnNames.map((n) => n.toLowerCase()),
            ],
            team.excludeNames.map(normalize).toList(),
          ),
        if (player != null)
          (
            <String>[
              normalize(player.arabicName),
              ...player.aliases.map(normalize),
            ],
            const <String>[],
          ),
      ];

  /// بحث مرتب بالدرجة ثم الأحدث. [limit] نتائج كحد أقصى.
  /// يعيد فارغاً إن لم يبلغ أي خبر حدّ المطابقة الصادق.
  List<AssistantNewsMatch> search(
    Iterable<FootballNewsItem> items, {
    required String norm,
    AssistantTeam? team,
    AssistantPlayer? player,
    int limit = 4,
  }) {
    final terms = subjectTerms(norm, team: team, player: player);
    final groups = _aliasGroups(team: team, player: player);
    // بلا وصف ولا فريق/لاعب لا بحث: «آخر الأخبار» قائمة لا بطاقة.
    if (terms.isEmpty && groups.isEmpty) return const <AssistantNewsMatch>[];

    final totalTerms = terms.length + groups.length;
    final phrase = terms.join(' ');
    final matches = <AssistantNewsMatch>[];

    for (final item in items) {
      if (!item.isTranslated) continue;
      final title = normalize(item.displayTitle);
      final summary = normalize(item.displaySummary);
      final body = normalize(item.displayReaderBody);
      if (title.isEmpty) continue;

      var score = 0.0;
      var matched = 0;
      var matchedInHeadline = 0;

      for (final group in groups) {
        final hit = _groupHit(group, title, summary, body);
        if (hit > 0) {
          matched++;
          if (hit >= 2) matchedInHeadline++;
          score += hit * 1.6; // اسم النادي/اللاعب هو قلب الوصف.
        }
      }
      for (final term in terms) {
        final hit = _termHit(term, title, summary, body);
        if (hit > 0) {
          matched++;
          if (hit >= 2) matchedInHeadline++;
          score += hit;
        }
      }
      if (matched == 0) continue;
      // عبارة الوصف كاملة في العنوان/الملخص: دقة أعلى بوضوح.
      if (phrase.split(' ').length > 1 &&
          (title.contains(phrase) || summary.contains(phrase))) {
        score += 4;
      }
      // حدّ صدق: مصطلح واحد ضعيف في متن خبر طويل لا يصنع مطابقة،
      // ووصف متعدد بلا أي مصطلح في العنوان/الملخص ليس مقاربة كافية.
      final coverage = matched / totalTerms;
      if (score < 3) continue;
      if (totalTerms > 1 && coverage < 0.34) continue;
      if (matchedInHeadline == 0 && coverage < 1) continue;

      matches.add(AssistantNewsMatch(
        item: item,
        score: score,
        exact: matched == totalTerms && matchedInHeadline == totalTerms,
        matchedTerms: matched,
        totalTerms: totalTerms,
      ));
    }

    matches.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      return b.item.publishedAt.compareTo(a.item.publishedAt);
    });
    return matches.take(limit).toList(growable: false);
  }

  /// أقرب عنوان موجود ولو دون حدّ المطابقة، لتسميته بصدق «لا يطابق
  /// وصفك» بدل تقديمه نتيجة. null إن لم يشارك الوصف بأي مصطلح.
  FootballNewsItem? nearestHeadline(
    Iterable<FootballNewsItem> items, {
    required String norm,
    AssistantTeam? team,
    AssistantPlayer? player,
  }) {
    final terms = subjectTerms(norm, team: team, player: player);
    final groups = _aliasGroups(team: team, player: player);
    FootballNewsItem? best;
    var bestScore = 0.0;
    for (final item in items) {
      if (!item.isTranslated) continue;
      final title = normalize(item.displayTitle);
      final summary = normalize(item.displaySummary);
      var score = 0.0;
      for (final group in groups) {
        score += _groupHit(group, title, summary, '');
      }
      for (final term in terms) {
        score += _termHit(term, title, summary, '');
      }
      if (score > bestScore) {
        bestScore = score;
        best = item;
      }
    }
    return bestScore > 0 ? best : null;
  }

  double _groupHit((List<String>, List<String>) group, String title,
      String summary, String body) {
    for (final excluded in group.$2) {
      if (excluded.isEmpty) continue;
      title = title.replaceAll(excluded, ' ');
      summary = summary.replaceAll(excluded, ' ');
      body = body.replaceAll(excluded, ' ');
    }
    var best = 0.0;
    for (final alias in group.$1) {
      if (alias.isEmpty) continue;
      final hit = _phraseHit(alias, title, summary, body);
      if (hit > best) best = hit;
      if (best >= 3) break;
    }
    return best;
  }

  double _phraseHit(String phrase, String title, String summary, String body) {
    if (_containsPhrase(title, phrase)) return 3;
    if (_containsPhrase(summary, phrase)) return 2;
    if (body.isNotEmpty && _containsPhrase(body, phrase)) return 1;
    // صيغة واحدة قصيرة قد تختلف إملائياً عن العنوان.
    if (!phrase.contains(' ')) {
      return _termHit(phrase, title, summary, body);
    }
    return 0;
  }

  bool _containsPhrase(String text, String phrase) =>
      ' $text '.contains(' $phrase ') ||
      text.startsWith('$phrase ') ||
      text.endsWith(' $phrase') ||
      text == phrase;

  /// درجة مصطلح واحد: عنوان 3، ملخص 2، متن 1، وضبابي أقل منهما.
  static const _topicSynonyms = <String, List<String>>{
    'انتقال': <String>['تعاقد', 'صفقه', 'انضم', 'وقع', 'انتقل', 'ضم'],
    'انتقل': <String>['تعاقد', 'صفقه', 'انضم', 'وقع', 'انتقال'],
    'صفقه': <String>['تعاقد', 'انتقال', 'انضم', 'وقع'],
    'تعاقد': <String>['صفقه', 'انتقال', 'انضم', 'وقع'],
    'اصابه': <String>['مصاب', 'اصيب', 'غياب', 'يغيب'],
    'رحيل': <String>['غادر', 'يغادر', 'فسخ', 'رحل'],
    'تجديد': <String>['جدد', 'تمديد', 'مدد'],
    'جديد': <String>['جديده', 'جديدا'],
    'هداف': <String>['الهدافين', 'سجل', 'اهداف'],
    'فوز': <String>['فاز', 'انتصر', 'حسم'],
    'خساره': <String>['خسر', 'هزيمه', 'انهزم'],
  };

  double _termHit(String term, String title, String summary, String body) {
    final synonyms = _topicSynonyms[term];
    if (synonyms != null) {
      var best = 0.0;
      for (final synonym in synonyms) {
        final hit = _directTermHit(synonym, title, summary, body);
        // مرادف أضعف قليلاً من اللفظ نفسه حتى تبقى الدقة أولاً.
        if (hit * 0.9 > best) best = hit * 0.9;
      }
      final direct = _directTermHit(term, title, summary, body);
      return direct > best ? direct : best;
    }
    return _directTermHit(term, title, summary, body);
  }

  double _directTermHit(
      String term, String title, String summary, String body) {
    if (_containsPhrase(title, term)) return 3;
    if (_containsPhrase(summary, term)) return 2;
    if (_fuzzyIn(term, title)) return 2.2;
    if (_fuzzyIn(term, summary)) return 1.4;
    if (body.isNotEmpty && _containsPhrase(body, term)) return 1;
    // جذع الكلمة العربية: «انتقال» داخل «انتقاله/الانتقالات».
    if (term.length >= 4 && (title.contains(term) || summary.contains(term))) {
      return 1.8;
    }
    return 0;
  }

  bool _fuzzyIn(String term, String text) {
    if (term.length < 4) return false;
    for (final token in text.split(' ')) {
      if (token.length < 4) continue;
      if ((token.length - term.length).abs() > 2) continue;
      if (_similarity(term, token) >= 0.82) return true;
    }
    return false;
  }

  double _similarity(String a, String b) {
    if (a == b) return 1;
    var previous = List<int>.generate(b.length + 1, (i) => i);
    for (var i = 1; i <= a.length; i++) {
      final current = <int>[i];
      for (var j = 1; j <= b.length; j++) {
        final cost = a[i - 1] == b[j - 1] ? 0 : 1;
        var best = previous[j] + 1;
        if (current[j - 1] + 1 < best) best = current[j - 1] + 1;
        if (previous[j - 1] + cost < best) best = previous[j - 1] + cost;
        current.add(best);
      }
      previous = current;
    }
    final distance = previous[b.length];
    final longest = a.length > b.length ? a.length : b.length;
    return 1 - distance / longest;
  }
}
