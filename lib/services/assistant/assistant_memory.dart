import 'dart:convert';

import 'package:hive/hive.dart';

/// ذاكرة مساعد Aram المحلية الدائمة (البند 5).
///
/// تربط الحديث بالرسائل السابقة عبر جلسات التطبيق: تحفظ آخر أدوار
/// (مستخدم/مساعد) بحد معقول، وآخر موضوع/فريق/عمل/قناة/خبر،
/// والتفضيلات الصريحة فقط («فريقي المفضل...»، «أشجع...»)، وتسترجع
/// سياقاً مضغوطاً جاهزاً للحقن في موجّه Gemini.
///
/// التخزين: صندوق Hive `app_settings` المفتوح أصلاً في
/// `AppDatabase.init` (المشروع لا يستعمل SharedPreferences)، تحت
/// مفتاح واحد بصيغة JSON. إن لم يكن الصندوق مفتوحاً (اختبار/بداية
/// مبكرة) تعمل الذاكرة في الذاكرة فقط دون أن ترمي استثناء.
///
/// الخصوصية: كل نص يمر بـ [sanitizeForMemory] قبل الحفظ، فتُحذف
/// الروابط والمفاتيح وكلمات السر والرموز الطويلة. الأدوار تنتهي بعد
/// [turnTtl] والمواضيع بعد [subjectTtl]؛ التفضيلات الصريحة لا تنتهي
/// إلا بمسح صريح ([clear] أو [setPreference] بقيمة null).
///
/// الاستعمال المتوقَّع من خدمة المساعد:
/// ```dart
/// final memory = AssistantMemory();
/// await memory.load();
/// final context = memory.promptContext(); // يُحقن في موجّه Gemini
/// await memory.rememberUser(question);
/// await memory.rememberAssistant(reply.text);
/// await memory.rememberSubject(
///   AssistantMemorySubjectKind.team, team.arabicName, key: team.key);
/// ```

/// دور رسالة محفوظة في الذاكرة.
enum AssistantMemoryRole { user, assistant }

/// نوع آخر موضوع تحدّثنا عنه، لحل الضمائر والمتابعات القصيرة.
enum AssistantMemorySubjectKind { topic, team, work, channel, news }

/// رسالة واحدة محفوظة (بعد التنقية والقص).
class AssistantMemoryTurn {
  const AssistantMemoryTurn({
    required this.role,
    required this.text,
    required this.at,
  });

  final AssistantMemoryRole role;
  final String text;
  final DateTime at;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'r': role.name,
        't': text,
        'at': at.millisecondsSinceEpoch,
      };

  static AssistantMemoryTurn? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final text = raw['t'];
    final at = raw['at'];
    if (text is! String || text.isEmpty || at is! int) return null;
    return AssistantMemoryTurn(
      role: raw['r'] == 'assistant'
          ? AssistantMemoryRole.assistant
          : AssistantMemoryRole.user,
      text: text,
      at: DateTime.fromMillisecondsSinceEpoch(at),
    );
  }
}

/// آخر موضوع من نوعه: اسم للعرض/السياق ومفتاح اختياري للمطابقة
/// (مفتاح الفريق الإنجليزي مثلاً) ووقت آخر ذكر.
class AssistantMemorySubject {
  const AssistantMemorySubject({
    required this.kind,
    required this.label,
    this.key,
    required this.at,
    this.seq = 0,
  });

  final AssistantMemorySubjectKind kind;
  final String label;
  final String? key;
  final DateTime at;

  /// تسلسل داخلي يكسر تعادل الوقت عند تحديد أحدث موضوع.
  final int seq;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'label': label,
        if (key != null) 'key': key,
        'at': at.millisecondsSinceEpoch,
        'seq': seq,
      };

  static AssistantMemorySubject? fromJson(
    AssistantMemorySubjectKind kind,
    Object? raw,
  ) {
    if (raw is! Map) return null;
    final label = raw['label'];
    final at = raw['at'];
    if (label is! String || label.isEmpty || at is! int) return null;
    final key = raw['key'];
    return AssistantMemorySubject(
      kind: kind,
      label: label,
      key: key is String && key.isNotEmpty ? key : null,
      at: DateTime.fromMillisecondsSinceEpoch(at),
      seq: raw['seq'] is int ? raw['seq'] as int : 0,
    );
  }
}

/// مفاتيح التفضيلات الصريحة المعروفة؛ [AssistantMemory.setPreference]
/// تقبل أي مفتاح آخر أيضاً.
abstract final class AssistantPreferenceKeys {
  static const String favoriteTeam = 'favoriteTeam';
  static const String favoritePlayer = 'favoritePlayer';
  static const String favoriteChannel = 'favoriteChannel';
  static const String favoriteGenre = 'favoriteGenre';
  static const String userName = 'userName';
}

class AssistantMemory {
  AssistantMemory({
    Box<dynamic>? box,
    DateTime Function()? now,
    this.maxTurns = 24,
    this.maxTurnChars = 500,
    this.turnTtl = const Duration(days: 7),
    this.subjectTtl = const Duration(days: 3),
  })  : _box = box,
        _now = now ?? DateTime.now;

  /// مفتاح الذاكرة داخل صندوق `app_settings`.
  static const String storageKey = 'aram_assistant_memory_v1';

  /// أقصى عدد أدوار محفوظة (الأقدم يُحذف أولاً).
  final int maxTurns;

  /// أقصى طول لنص الدور الواحد بعد التنقية.
  final int maxTurnChars;

  /// انتهاء الأدوار المحفوظة.
  final Duration turnTtl;

  /// انتهاء «آخر موضوع» من كل نوع.
  final Duration subjectTtl;

  final Box<dynamic>? _box;
  final DateTime Function() _now;

  bool _loaded = false;
  int _subjectSeq = 0;
  final List<AssistantMemoryTurn> _turns = <AssistantMemoryTurn>[];
  final Map<AssistantMemorySubjectKind, AssistantMemorySubject> _subjects =
      <AssistantMemorySubjectKind, AssistantMemorySubject>{};
  final Map<String, String> _preferences = <String, String>{};

  Box<dynamic>? get _store {
    if (_box != null) return _box;
    try {
      return Hive.box<dynamic>('app_settings');
    } catch (_) {
      return null; // الصندوق غير مفتوح بعد: ذاكرة مؤقتة فقط.
    }
  }

  // ---------------------------------------------------------------- قراءة

  /// تحميل الذاكرة من التخزين (مرة واحدة؛ الاستدعاءات التالية بلا أثر)
  /// مع إسقاط ما انتهت صلاحيته. كل دوال الكتابة تناديها ضمنياً.
  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = _store?.get(storageKey);
      if (raw is! String || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final turns = decoded['turns'];
      if (turns is List) {
        for (final entry in turns) {
          final turn = AssistantMemoryTurn.fromJson(entry);
          if (turn != null) _turns.add(turn);
        }
      }
      final subjects = decoded['subjects'];
      if (subjects is Map) {
        for (final kind in AssistantMemorySubjectKind.values) {
          final subject =
              AssistantMemorySubject.fromJson(kind, subjects[kind.name]);
          if (subject != null) _subjects[kind] = subject;
        }
      }
      final preferences = decoded['preferences'];
      if (preferences is Map) {
        for (final entry in preferences.entries) {
          if (entry.key is String && entry.value is String) {
            _preferences[entry.key as String] = entry.value as String;
          }
        }
      }
    } catch (_) {
      // ذاكرة تالفة لا تكسر المساعد: نبدأ فارغين.
      _turns.clear();
      _subjects.clear();
      _preferences.clear();
    }
    for (final value in _subjects.values) {
      if (value.seq > _subjectSeq) _subjectSeq = value.seq;
    }
    _prune();
  }

  /// آخر الأدوار المحفوظة، من الأقدم إلى الأحدث.
  List<AssistantMemoryTurn> get turns =>
      List<AssistantMemoryTurn>.unmodifiable(_turns);

  /// آخر موضوع من نوع معين، أو null إن لم يوجد/انتهى.
  AssistantMemorySubject? subject(AssistantMemorySubjectKind kind) {
    final value = _subjects[kind];
    if (value == null) return null;
    if (_now().difference(value.at) > subjectTtl) return null;
    return value;
  }

  AssistantMemorySubject? get lastTopic =>
      subject(AssistantMemorySubjectKind.topic);
  AssistantMemorySubject? get lastTeam =>
      subject(AssistantMemorySubjectKind.team);
  AssistantMemorySubject? get lastWork =>
      subject(AssistantMemorySubjectKind.work);
  AssistantMemorySubject? get lastChannel =>
      subject(AssistantMemorySubjectKind.channel);
  AssistantMemorySubject? get lastNews =>
      subject(AssistantMemorySubjectKind.news);

  /// أحدث موضوع من أي نوع (لحل «هذا/هاي» دون نوع محدد).
  AssistantMemorySubject? get lastSubject {
    AssistantMemorySubject? best;
    for (final kind in AssistantMemorySubjectKind.values) {
      final value = subject(kind);
      if (value != null &&
          (best == null ||
              value.at.isAfter(best.at) ||
              (value.at.isAtSameMomentAs(best.at) && value.seq > best.seq))) {
        best = value;
      }
    }
    return best;
  }

  /// التفضيلات الصريحة المحفوظة (مفتاح ← قيمة).
  Map<String, String> get preferences =>
      Map<String, String>.unmodifiable(_preferences);

  String? preference(String key) => _preferences[key];
  String? get favoriteTeam =>
      _preferences[AssistantPreferenceKeys.favoriteTeam];

  // ---------------------------------------------------------------- كتابة

  /// حفظ رسالة المستخدم: تنقية، قص، استخراج تفضيل صريح إن وُجد،
  /// وتحديث آخر موضوع إن مرّرته الخدمة بعد تصنيف القصد.
  Future<void> rememberUser(
    String text, {
    AssistantMemorySubjectKind? subjectKind,
    String? subjectLabel,
    String? subjectKey,
  }) async {
    await load();
    _extractPreferences(text);
    _appendTurn(AssistantMemoryRole.user, text);
    if (subjectKind != null && subjectLabel != null) {
      _setSubject(subjectKind, subjectLabel, subjectKey);
    }
    await _persist();
  }

  /// حفظ رد المساعد (منقّى ومقصوصاً كرسالة المستخدم).
  Future<void> rememberAssistant(String text) async {
    await load();
    _appendTurn(AssistantMemoryRole.assistant, text);
    await _persist();
  }

  /// تحديث آخر موضوع من نوعه دون إضافة دور («آخر فريق: ريال مدريد»).
  Future<void> rememberSubject(
    AssistantMemorySubjectKind kind,
    String label, {
    String? key,
  }) async {
    await load();
    _setSubject(kind, label, key);
    await _persist();
  }

  /// تعيين تفضيل صريح أو حذفه بقيمة null/فارغة.
  Future<void> setPreference(String key, String? value) async {
    await load();
    final clean = value == null ? '' : sanitizeForMemory(value).trim();
    if (clean.isEmpty) {
      _preferences.remove(key);
    } else {
      _preferences[key] =
          clean.length > 80 ? clean.substring(0, 80).trim() : clean;
    }
    await _persist();
  }

  /// مسح الذاكرة كلها؛ [keepPreferences] يبقي التفضيلات الصريحة فقط.
  Future<void> clear({bool keepPreferences = false}) async {
    await load();
    _turns.clear();
    _subjects.clear();
    if (!keepPreferences) _preferences.clear();
    await _persist();
  }

  // ------------------------------------------------------- سياق الموجّه

  /// سياق مضغوط جاهز للحقن في موجّه Gemini: التفضيلات، آخر
  /// المواضيع، ثم آخر [maxTurns] دوراً مقصوصاً، ضمن [maxChars] حرفاً.
  /// فارغ إن لا ذاكرة بعد، فلا يُحقن شيء.
  String promptContext({int maxTurns = 8, int maxChars = 1400}) {
    final lines = <String>[];
    if (_preferences.isNotEmpty) {
      const labels = <String, String>{
        AssistantPreferenceKeys.favoriteTeam: 'فريقه المفضل',
        AssistantPreferenceKeys.favoritePlayer: 'لاعبه المفضل',
        AssistantPreferenceKeys.favoriteChannel: 'قناته المفضلة',
        AssistantPreferenceKeys.favoriteGenre: 'نوعه المفضل',
        AssistantPreferenceKeys.userName: 'اسمه',
      };
      final parts = _preferences.entries
          .map((e) => '${labels[e.key] ?? e.key}: ${e.value}')
          .join('، ');
      lines.add('تفضيلات صريحة قالها المستخدم: $parts.');
    }
    const kindLabels = <AssistantMemorySubjectKind, String>{
      AssistantMemorySubjectKind.topic: 'آخر موضوع',
      AssistantMemorySubjectKind.team: 'آخر فريق',
      AssistantMemorySubjectKind.work: 'آخر عمل سينمائي',
      AssistantMemorySubjectKind.channel: 'آخر قناة',
      AssistantMemorySubjectKind.news: 'آخر خبر',
    };
    final subjectParts = <String>[];
    for (final kind in AssistantMemorySubjectKind.values) {
      final value = subject(kind);
      if (value != null) {
        subjectParts.add('${kindLabels[kind]}: ${value.label}');
      }
    }
    if (subjectParts.isNotEmpty) {
      lines.add('${subjectParts.join('، ')}.');
    }
    final recent = _turns.length > maxTurns
        ? _turns.sublist(_turns.length - maxTurns)
        : _turns;
    if (recent.isNotEmpty) {
      lines.add('آخر كلامنا (الأقدم أولاً، والضمائر ترجع لآخر موضوع):');
      for (final turn in recent) {
        final who = turn.role == AssistantMemoryRole.user ? 'المستخدم' : 'Aram';
        final text = turn.text.length > 220
            ? '${turn.text.substring(0, 220)}…'
            : turn.text;
        lines.add('$who: $text');
      }
    }
    // عند تجاوز الحد نحذف أقدم الأدوار أولاً، فتبقى التفضيلات
    // والمواضيع وأحدث كلامنا دائماً.
    final turnStart = lines.indexWhere((line) => line.startsWith('آخر كلامنا'));
    while (lines.join('\n').length > maxChars &&
        turnStart >= 0 &&
        lines.length > turnStart + 2) {
      lines.removeAt(turnStart + 1);
    }
    var result = lines.join('\n');
    if (result.length > maxChars) {
      result = '${result.substring(0, maxChars).trim()}…';
    }
    return result;
  }

  // ---------------------------------------------------------------- تنقية

  /// تنقية نص قبل حفظه أو حقنه: حذف الروابط والبريد والمفاتيح
  /// والرموز الطويلة وقيم «كلمة السر/المفتاح: ...» الصريحة.
  static String sanitizeForMemory(String text) {
    var clean = text
        .replaceAll(RegExp(r'https?://\S+'), ' ')
        .replaceAll(RegExp(r'\bwww\.\S+'), ' ')
        .replaceAll(RegExp(r'\S+@\S+\.\S+'), ' ')
        .replaceAll(RegExp(r'\S+\.(?:m3u8?|ts|mpd)\b'), ' ')
        // مفاتيح معروفة الصيغة: Gemini وOpenAI وغيرها.
        .replaceAll(RegExp(r'AIza[0-9A-Za-z_\-]{10,}'), ' ')
        .replaceAll(RegExp(r'\bsk-[0-9A-Za-z_\-]{10,}'), ' ')
        .replaceAll(RegExp(r'\bgh[pousr]_[0-9A-Za-z]{10,}'), ' ')
        // قيمة صريحة بعد تسمية سرية.
        .replaceAll(
          RegExp(
            r'(كلمة\s*(?:السر|المرور)|الباسورد|المفتاح|مفتاحي|api\s*key|password|token|secret)\s*[:：=]?\s*\S+',
            caseSensitive: false,
          ),
          ' ',
        )
        // أي رمز طويل مختلط أرقاماً وحروفاً يشبه مفتاحاً/رمز دخول.
        .replaceAllMapped(
          RegExp(r'\b[0-9A-Za-z_\-]{24,}\b'),
          (match) {
            final token = match.group(0)!;
            final hasDigit = token.contains(RegExp(r'[0-9]'));
            final hasLetter = token.contains(RegExp(r'[A-Za-z]'));
            return hasDigit && hasLetter ? ' ' : token;
          },
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return clean;
  }

  // ---------------------------------------------------------------- داخلي

  void _appendTurn(AssistantMemoryRole role, String text) {
    var clean = sanitizeForMemory(text);
    if (clean.isEmpty) return;
    if (clean.length > maxTurnChars) {
      clean = '${clean.substring(0, maxTurnChars).trim()}…';
    }
    // لا نكرر نفس الدور مرتين متتاليتين (إعادة إرسال/إعادة بناء واجهة).
    if (_turns.isNotEmpty &&
        _turns.last.role == role &&
        _turns.last.text == clean) {
      return;
    }
    _turns.add(AssistantMemoryTurn(role: role, text: clean, at: _now()));
    _prune();
  }

  void _setSubject(
    AssistantMemorySubjectKind kind,
    String label,
    String? key,
  ) {
    final clean = sanitizeForMemory(label);
    if (clean.isEmpty) return;
    _subjects[kind] = AssistantMemorySubject(
      kind: kind,
      label: clean.length > 120 ? clean.substring(0, 120).trim() : clean,
      key: key,
      at: _now(),
      seq: ++_subjectSeq,
    );
  }

  void _prune() {
    final cutoff = _now().subtract(turnTtl);
    _turns.removeWhere((turn) => turn.at.isBefore(cutoff));
    while (_turns.length > maxTurns) {
      _turns.removeAt(0);
    }
    final subjectCutoff = _now().subtract(subjectTtl);
    _subjects.removeWhere((_, value) => value.at.isBefore(subjectCutoff));
  }

  Future<void> _persist() async {
    _prune();
    try {
      await _store?.put(
        storageKey,
        jsonEncode(<String, dynamic>{
          'turns': _turns.map((turn) => turn.toJson()).toList(),
          'subjects': <String, dynamic>{
            for (final entry in _subjects.entries)
              entry.key.name: entry.value.toJson(),
          },
          'preferences': _preferences,
        }),
      );
    } catch (_) {
      // فشل الحفظ لا يكسر المحادثة؛ الذاكرة المؤقتة تبقى عاملة.
    }
  }

  /// استخراج تفضيلات صريحة فقط من كلام المستخدم، لا استنتاجات.
  /// القيمة تُقص عند أول فاصلة/نقطة أو كلمة ربط، وبحد ٤ كلمات.
  void _extractPreferences(String rawText) {
    final text = sanitizeForMemory(rawText);
    if (text.isEmpty) return;
    const patterns = <String, List<String>>{
      AssistantPreferenceKeys.favoriteTeam: <String>[
        r'فريقي المفضل(?: هو| هي)?\s+(.+)',
        r'انا (?:اشجع|مشجع|من مشجعين)\s+(.+)',
        r'أشجع\s+(.+)',
        r'اشجع\s+(.+)',
      ],
      AssistantPreferenceKeys.favoritePlayer: <String>[
        r'لاعبي المفضل(?: هو)?\s+(.+)',
      ],
      AssistantPreferenceKeys.favoriteChannel: <String>[
        r'قناتي المفضلة(?: هي)?\s+(.+)',
        r'قناتي المفضله(?: هي)?\s+(.+)',
      ],
      AssistantPreferenceKeys.favoriteGenre: <String>[
        r'احب افلام\s+(.+)',
        r'أحب أفلام\s+(.+)',
        r'نوعي المفضل(?: هو)?\s+(.+)',
      ],
      AssistantPreferenceKeys.userName: <String>[
        r'اسمي\s+(.+)',
        r'ناديني\s+(.+)',
      ],
    };
    for (final entry in patterns.entries) {
      for (final pattern in entry.value) {
        final match = RegExp(pattern).firstMatch(text);
        if (match == null) continue;
        final value = _preferenceValue(match.group(1)!);
        if (value != null) _preferences[entry.key] = value;
        break;
      }
    }
  }

  String? _preferenceValue(String raw) {
    var value = raw.split(RegExp(r'[،,.!؟?؛;]')).first.trim();
    // قص عند كلمات ربط/استدراك تبدأ جملة جديدة.
    for (final stop in const <String>[
      ' و',
      ' بس ',
      ' لكن ',
      ' لان ',
      ' لأن '
    ]) {
      final index = value.indexOf(stop);
      if (index > 0) value = value.substring(0, index).trim();
    }
    final words = value.split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    value = words.take(4).join(' ');
    if (value.isEmpty || value.length > 60) return null;
    // «أشجع» وحدها أو ضمير لا قيمة له.
    if (const <String>{'هو', 'هي', 'هذا', 'هاي', 'نفسه', 'شنو', 'ماذا', 'ما'}
        .contains(value)) {
      return null;
    }
    return value;
  }
}
