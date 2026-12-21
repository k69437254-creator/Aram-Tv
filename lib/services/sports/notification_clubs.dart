/// كتالوج الأندية القابلة لاختيار إشعاراتها (مباريات وأخبار معاً).
///
/// مفتاح كل نادٍ ثابت ويطابق مفاتيح فرق التطبيق القائمة أينما وُجدت،
/// حتى تبقى اختيارات المستخدم المحفوظة سابقاً صالحة كما هي. المطابقة
/// بالإنجليزية لأسماء الفرق في مباريات النتائج الحية، وبالعربية
/// والإنجليزية معاً لنصوص الأخبار العربية.
class NotificationClub {
  const NotificationClub({
    required this.key,
    required this.arabicName,
    required this.leagueKey,
    required this.englishNeedles,
    required this.arabicNeedles,
    this.excludeNeedles = const <String>[],
  });

  final String key;
  final String arabicName;

  /// دوري النادي الأساسي بمفتاح دوريات إشعارات المباريات؛ يُفعَّل
  /// تلقائياً عند إضافة النادي حتى لا يُحجب إشعاره بفلتر البطولات.
  final String leagueKey;

  /// أجزاء من الاسم الإنجليزي كما يظهر في نتائج المباريات (صغيرة).
  final List<String> englishNeedles;

  /// صيغ عربية تدل على النادي في عناوين الأخبار وملخصاتها.
  final List<String> arabicNeedles;

  /// عبارات تُحذف من النص قبل المطابقة حتى لا تُنسب لنادٍ آخر
  /// (مثل «إنتر ميلان» لا تعني نادي ميلان).
  final List<String> excludeNeedles;

  bool matchesEnglishName(String name) {
    final lower = name.toLowerCase().trim();
    if (lower.isEmpty) return false;
    return englishNeedles.any(lower.contains);
  }

  /// هل يذكر نص خبر (عنوان + ملخص + رابط) هذا النادي؟ الإنجليزية
  /// بحدود كلمات حتى لا تطابق «inter» داخل «international» في رابط.
  bool mentionsInText(String text) {
    var lower = text.toLowerCase();
    for (final excluded in excludeNeedles) {
      lower = lower.replaceAll(excluded.toLowerCase(), ' ');
    }
    if (arabicNeedles.any(lower.contains)) return true;
    for (final needle in englishNeedles) {
      final pattern = RegExp(
        '(?<![a-z0-9])${RegExp.escape(needle)}(?![a-z0-9])',
      );
      if (pattern.hasMatch(lower)) return true;
    }
    return false;
  }
}

/// الناديان الافتراضيان لإشعارات المباريات: ريال مدريد وبرشلونة
/// فقط. المستخدم يضيف أندية أخرى أو يحذف منهما من الإعدادات،
/// واختياره المحفوظ الصريح لا يُقلب عند تغيّر الافتراضي.
const Set<String> defaultMatchNotificationClubKeys = <String>{
  'real madrid',
  'barcelona',
};

/// الناديان الافتراضيان لإشعارات الأخبار.
const Set<String> defaultNewsNotificationClubKeys = <String>{
  'real madrid',
  'barcelona',
};

/// كل الأندية المتاحة للإضافة من الإعدادات: ريال مدريد وبرشلونة
/// أولاً ثم بقية الأندية الكبرى التي يغطيها التطبيق، مرتبة داخل
/// دورياتها عند العرض.
const List<NotificationClub> notificationClubs = <NotificationClub>[
  NotificationClub(
    key: 'real madrid',
    arabicName: 'ريال مدريد',
    leagueKey: 'laliga',
    englishNeedles: ['real madrid'],
    arabicNeedles: [
      'ريال مدريد',
      'الفريق الملكي',
      'النادي الملكي',
      'الميرينغي'
    ],
  ),
  NotificationClub(
    key: 'barcelona',
    arabicName: 'برشلونة',
    leagueKey: 'laliga',
    englishNeedles: ['barcelona'],
    arabicNeedles: ['برشلونة', 'برشلونه', 'البلوغرانا', 'البارسا', 'البرشا'],
  ),
  NotificationClub(
    key: 'manchester city',
    arabicName: 'مانشستر سيتي',
    leagueKey: 'premierleague',
    englishNeedles: ['manchester city'],
    arabicNeedles: ['مانشستر سيتي'],
  ),
  NotificationClub(
    key: 'arsenal',
    arabicName: 'أرسنال',
    leagueKey: 'premierleague',
    englishNeedles: ['arsenal'],
    arabicNeedles: ['أرسنال', 'ارسنال', 'الغانرز'],
  ),
  NotificationClub(
    key: 'manchester united',
    arabicName: 'مانشستر يونايتد',
    leagueKey: 'premierleague',
    englishNeedles: ['manchester united'],
    arabicNeedles: ['مانشستر يونايتد', 'الشياطين الحمر'],
  ),
  NotificationClub(
    key: 'newcastle',
    arabicName: 'نيوكاسل يونايتد',
    leagueKey: 'premierleague',
    englishNeedles: ['newcastle'],
    arabicNeedles: ['نيوكاسل'],
  ),
  NotificationClub(
    key: 'chelsea',
    arabicName: 'تشيلسي',
    leagueKey: 'premierleague',
    englishNeedles: ['chelsea'],
    arabicNeedles: ['تشيلسي', 'البلوز'],
  ),
  NotificationClub(
    key: 'bayern',
    arabicName: 'بايرن ميونخ',
    leagueKey: 'bundesliga',
    englishNeedles: ['bayern'],
    arabicNeedles: ['بايرن ميونخ', 'بايرن', 'البافاري'],
  ),
  NotificationClub(
    key: 'paris saint',
    arabicName: 'باريس سان جيرمان',
    leagueKey: 'ligue1',
    englishNeedles: ['paris saint', 'psg'],
    arabicNeedles: ['باريس سان جيرمان'],
  ),
  NotificationClub(
    key: 'atlético madrid',
    arabicName: 'أتلتيكو مدريد',
    leagueKey: 'laliga',
    englishNeedles: [
      'atlético madrid',
      'atletico madrid',
      'atlético de madrid'
    ],
    arabicNeedles: ['أتلتيكو مدريد', 'اتلتيكو مدريد', 'أتلتيكو', 'اتلتيكو'],
  ),
  NotificationClub(
    key: 'liverpool',
    arabicName: 'ليفربول',
    leagueKey: 'premierleague',
    englishNeedles: ['liverpool'],
    arabicNeedles: ['ليفربول', 'الريدز'],
  ),
  NotificationClub(
    key: 'tottenham',
    arabicName: 'توتنهام',
    leagueKey: 'premierleague',
    englishNeedles: ['tottenham'],
    arabicNeedles: ['توتنهام'],
  ),
  NotificationClub(
    key: 'aston villa',
    arabicName: 'أستون فيلا',
    leagueKey: 'premierleague',
    englishNeedles: ['aston villa'],
    arabicNeedles: ['أستون فيلا', 'استون فيلا'],
  ),
  NotificationClub(
    key: 'west ham',
    arabicName: 'وست هام يونايتد',
    leagueKey: 'premierleague',
    englishNeedles: ['west ham'],
    arabicNeedles: ['وست هام'],
  ),
  NotificationClub(
    key: 'sevilla',
    arabicName: 'إشبيلية',
    leagueKey: 'laliga',
    englishNeedles: ['sevilla'],
    arabicNeedles: ['إشبيلية', 'اشبيلية'],
  ),
  NotificationClub(
    key: 'inter',
    arabicName: 'إنتر ميلان',
    leagueKey: 'seriea',
    englishNeedles: ['inter'],
    arabicNeedles: ['إنتر ميلان', 'انتر ميلان', 'النيراتزوري'],
  ),
  NotificationClub(
    key: 'milan',
    arabicName: 'ميلان',
    leagueKey: 'seriea',
    englishNeedles: ['milan'],
    arabicNeedles: ['إيه سي ميلان', 'ايه سي ميلان', 'الروسونيري', 'ميلان'],
    excludeNeedles: [
      'إنتر ميلان',
      'انتر ميلان',
      'inter milan',
      'internazionale',
    ],
  ),
  NotificationClub(
    key: 'juventus',
    arabicName: 'يوفنتوس',
    leagueKey: 'seriea',
    englishNeedles: ['juventus'],
    arabicNeedles: ['يوفنتوس', 'اليوفي'],
  ),
  NotificationClub(
    key: 'napoli',
    arabicName: 'نابولي',
    leagueKey: 'seriea',
    englishNeedles: ['napoli'],
    arabicNeedles: ['نابولي'],
  ),
  NotificationClub(
    key: 'roma',
    arabicName: 'روما',
    leagueKey: 'seriea',
    englishNeedles: ['as roma'],
    arabicNeedles: ['نادي روما', 'روما الإيطالي'],
  ),
  NotificationClub(
    key: 'dortmund',
    arabicName: 'بوروسيا دورتموند',
    leagueKey: 'bundesliga',
    englishNeedles: ['dortmund'],
    arabicNeedles: ['دورتموند'],
  ),
  NotificationClub(
    key: 'leverkusen',
    arabicName: 'باير ليفركوزن',
    leagueKey: 'bundesliga',
    englishNeedles: ['leverkusen'],
    arabicNeedles: ['ليفركوزن'],
  ),
  NotificationClub(
    key: 'marseille',
    arabicName: 'مارسيليا',
    leagueKey: 'ligue1',
    englishNeedles: ['marseille'],
    arabicNeedles: ['مارسيليا', 'مرسيليا'],
  ),
  NotificationClub(
    key: 'monaco',
    arabicName: 'موناكو',
    leagueKey: 'ligue1',
    englishNeedles: ['monaco'],
    arabicNeedles: ['موناكو'],
  ),
  NotificationClub(
    key: 'porto',
    arabicName: 'بورتو',
    leagueKey: 'primeiraliga',
    englishNeedles: ['porto'],
    arabicNeedles: ['بورتو'],
  ),
  NotificationClub(
    key: 'benfica',
    arabicName: 'بنفيكا',
    leagueKey: 'primeiraliga',
    englishNeedles: ['benfica'],
    arabicNeedles: ['بنفيكا'],
  ),
  NotificationClub(
    key: 'ajax',
    arabicName: 'أياكس',
    leagueKey: 'eredivisie',
    englishNeedles: ['ajax'],
    arabicNeedles: ['أياكس', 'اياكس'],
  ),
  NotificationClub(
    key: 'al-hilal',
    arabicName: 'الهلال',
    leagueKey: 'roshnleague',
    englishNeedles: ['al-hilal', 'al hilal'],
    arabicNeedles: ['الهلال'],
  ),
  NotificationClub(
    key: 'al-nassr',
    arabicName: 'النصر',
    leagueKey: 'roshnleague',
    englishNeedles: ['al-nassr', 'al nassr'],
    arabicNeedles: ['النصر السعودي', 'نادي النصر'],
  ),
  NotificationClub(
    key: 'al-ittihad',
    arabicName: 'الاتحاد',
    leagueKey: 'roshnleague',
    englishNeedles: ['al-ittihad', 'al ittihad'],
    arabicNeedles: ['اتحاد جدة', 'الاتحاد السعودي'],
  ),
  NotificationClub(
    key: 'al-ahli',
    arabicName: 'الأهلي',
    leagueKey: 'roshnleague',
    englishNeedles: ['al-ahli', 'al ahli'],
    arabicNeedles: ['الأهلي السعودي', 'أهلي جدة', 'الاهلي السعودي'],
  ),
];

NotificationClub? notificationClubByKey(String key) {
  for (final club in notificationClubs) {
    if (club.key == key) return club;
  }
  return null;
}

/// أندية مختارة بترتيب الكتالوج، للعرض في الإعدادات.
List<NotificationClub> selectedNotificationClubs(Set<String> keys) =>
    notificationClubs.where((club) => keys.contains(club.key)).toList();

/// أندية غير مختارة بعد، لعرضها تحت «إضافة نادٍ آخر».
List<NotificationClub> unselectedNotificationClubs(Set<String> keys) =>
    notificationClubs.where((club) => !keys.contains(club.key)).toList();

/// تطبيع نص بحث الإعدادات: حروف صغيرة، بلا تشكيل، وتوحيد صور
/// الهمزة والتاء المربوطة والألف المقصورة حتى يجد المستخدم النادي
/// كيفما كتب اسمه (مثل «ارسنال» و«أرسنال» و«برشلونه»).
String normalizeNotificationSearch(String value) {
  var text = value.toLowerCase().trim();
  text = text.replaceAll(RegExp(r'[\u064B-\u0652\u0640]'), '');
  const replacements = <String, String>{
    'إ': 'ا',
    'أ': 'ا',
    'آ': 'ا',
    'ة': 'ه',
    'ى': 'ي',
    'ؤ': 'و',
    'ئ': 'ي',
  };
  replacements.forEach((from, to) => text = text.replaceAll(from, to));
  return text.replaceAll(RegExp(r'\s+'), ' ');
}

/// هل يطابق النادي بحث الإعدادات؟ يبحث بالاسم العربي والإنجليزي
/// وأسمائه الشائعة واسم دوريه. بحث فارغ يطابق الكل.
bool notificationClubMatchesSearch(
  NotificationClub club,
  String query, {
  String leagueName = '',
}) {
  final needle = normalizeNotificationSearch(query);
  if (needle.isEmpty) return true;
  final haystacks = <String>[
    club.arabicName,
    club.key,
    leagueName,
    ...club.englishNeedles,
    ...club.arabicNeedles,
  ];
  return haystacks
      .any((text) => normalizeNotificationSearch(text).contains(needle));
}

/// هل يطابق اسم دوري/بطولة بحث الإعدادات؟
bool notificationLeagueMatchesSearch(String arabicName, String query) {
  final needle = normalizeNotificationSearch(query);
  if (needle.isEmpty) return true;
  return normalizeNotificationSearch(arabicName).contains(needle);
}
