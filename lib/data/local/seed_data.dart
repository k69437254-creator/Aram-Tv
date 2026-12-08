import '../models/models.dart';

/// حزمة بيانات ناتجة عن [SeedData.build].
class SeedBundle {
  SeedBundle({
    required this.satellites,
    required this.transponders,
    required this.channels,
    required this.epg,
  });

  final List<Satellite> satellites;
  final List<Transponder> transponders;
  final List<Channel> channels;
  final List<EpgProgram> epg;
}

/// بيانات تجريبية واقعية تُحمَّل تلقائياً عند أول تشغيل فقط، بحيث يبدو
/// التطبيق مكتملاً ومبهراً من أول لحظة.
///
/// ملاحظة مهمة حول روابط البث: القيم أدناه تستخدم عينات بث HLS عامة
/// ومتاحة للاختبار (Apple HLS sample streams) كعرض توضيحي فقط — وليست
/// بثاً فعلياً للقنوات المذكورة. على المستخدم استبدالها من داخل
/// "استوديو القنوات" بروابط بث حقيقية يملك صلاحية استخدامها (قنوات مفتوحة
/// فعلياً تبث هذا المحتوى، أو مصادر اختبارية). كما أن قيم الترددات والمعدلات
/// أدناه تمثيلية (تقريبية) لأغراض العرض، ويجب التحقق منها وتحديثها دورياً من
/// داخل الاستوديو لأنها تتغير مع الوقت.
class SeedData {
  SeedData._();

  static const String _demoStreamSd =
      'https://devstreaming-cdn.apple.com/videos/streaming/examples/bipbop_4x3/bipbop_4x3_variant.m3u8';
  static const String _demoStreamHd =
      'https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8';

  static SeedBundle build() {
    final satellites = <Satellite>[
      Satellite(id: 'sat_nilesat', name: 'نايل سات', orbitalPosition: -7.0, isBuiltIn: true),
      Satellite(id: 'sat_badr', name: 'عرب سات (بدر)', orbitalPosition: 26.0, isBuiltIn: true),
      Satellite(id: 'sat_hotbird', name: 'هوت بيرد', orbitalPosition: 13.0, isBuiltIn: true),
      Satellite(id: 'sat_astra', name: 'أسترا', orbitalPosition: 19.2, isBuiltIn: true),
      Satellite(id: 'sat_turksat', name: 'تركسات', orbitalPosition: 42.0, isBuiltIn: true),
      Satellite(id: 'sat_eutelsat8wb', name: 'يوتلسات 8 غرب B', orbitalPosition: -8.0, isBuiltIn: true),
      Satellite(id: 'sat_express', name: 'إكسبريس سات', orbitalPosition: -11.0, isBuiltIn: true),
    ];

    final transponders = <Transponder>[
      Transponder(id: 'tp_nile_1', satelliteId: 'sat_nilesat', frequencyMhz: 11334, polarization: Polarization.vertical, symbolRateKs: 27500, fec: '3/4', standard: BroadcastStandard.dvbS2, label: 'باقة نايل العامة'),
      Transponder(id: 'tp_nile_2', satelliteId: 'sat_nilesat', frequencyMhz: 11096, polarization: Polarization.horizontal, symbolRateKs: 27500, fec: '5/6', standard: BroadcastStandard.dvbS2, label: 'باقة الأخبار'),
      Transponder(id: 'tp_nile_3', satelliteId: 'sat_nilesat', frequencyMhz: 12207, polarization: Polarization.vertical, symbolRateKs: 27500, fec: '5/6', standard: BroadcastStandard.dvbS2, label: 'الباقة الدينية والأطفال'),
      Transponder(id: 'tp_badr_1', satelliteId: 'sat_badr', frequencyMhz: 12284, polarization: Polarization.vertical, symbolRateKs: 27500, fec: '3/4', standard: BroadcastStandard.dvbS2, label: 'باقة الخليج العامة'),
      Transponder(id: 'tp_badr_2', satelliteId: 'sat_badr', frequencyMhz: 11996, polarization: Polarization.horizontal, symbolRateKs: 27500, fec: '5/6', standard: BroadcastStandard.dvbS2, label: 'باقة الإمارات'),
      Transponder(id: 'tp_hotbird_1', satelliteId: 'sat_hotbird', frequencyMhz: 11766, polarization: Polarization.vertical, symbolRateKs: 27500, fec: '3/4', standard: BroadcastStandard.dvbS2, label: 'القنوات الدولية الناطقة بالعربية'),
      Transponder(id: 'tp_astra_1', satelliteId: 'sat_astra', frequencyMhz: 11494, polarization: Polarization.horizontal, symbolRateKs: 22000, fec: '5/6', standard: BroadcastStandard.dvbS2, label: 'الأخبار الأوروبية'),
      Transponder(id: 'tp_turksat_1', satelliteId: 'sat_turksat', frequencyMhz: 11096, polarization: Polarization.vertical, symbolRateKs: 30000, fec: '3/4', standard: BroadcastStandard.dvbS2, label: 'باقة TRT'),
      Transponder(id: 'tp_eutel8wb_1', satelliteId: 'sat_eutelsat8wb', frequencyMhz: 11641, polarization: Polarization.vertical, symbolRateKs: 27500, fec: '3/4', standard: BroadcastStandard.dvbS2, label: 'باقة المغرب العربي'),
      // وضع رياضي — قنوات رياضية مفتوحة عبر HLS. الترددات القديمة محفوظة
      // للتوافق مع بيانات الوضع السابق، أما التشغيل فيستخدم streamUrl الرسمي.
      Transponder(id: 'tp_sport_dash', satelliteId: 'sat_nilesat', frequencyMhz: 11512, polarization: Polarization.vertical, symbolRateKs: 27500, fec: 'Auto', standard: BroadcastStandard.dvbS2, label: 'مصدر HLS مفتوح — Al Iraqia Sport'),
      Transponder(id: 'tp_sport_kosmos', satelliteId: 'sat_hotbird', frequencyMhz: 12130, polarization: Polarization.horizontal, symbolRateKs: 30000, fec: 'Auto', standard: BroadcastStandard.dvbS2, label: 'مصدر HLS مفتوح — Africa 24 Sport'),
      Transponder(id: 'tp_sport_tvplay', satelliteId: 'sat_nilesat', frequencyMhz: 12645, polarization: Polarization.horizontal, symbolRateKs: 27500, fec: '5/6', standard: BroadcastStandard.dvbS2, label: 'مصدر HLS مفتوح — 30A Golf Kingdom'),
      Transponder(id: 'tp_sport_fastsport', satelliteId: 'sat_nilesat', frequencyMhz: 11636, polarization: Polarization.vertical, symbolRateKs: 27500, fec: '5/6', standard: BroadcastStandard.dvbS2, label: 'مصدر HLS مفتوح — ACCDN'),
      Transponder(id: 'tp_sport_syria2', satelliteId: 'sat_express', frequencyMhz: 10983, polarization: Polarization.horizontal, symbolRateKs: 12110, fec: 'Auto', standard: BroadcastStandard.dvbS, label: 'مصدر HLS مفتوح — ACI Sport TV'),
      Transponder(id: 'tp_sport_alwan', satelliteId: 'sat_nilesat', frequencyMhz: 11095, polarization: Polarization.horizontal, symbolRateKs: 27500, fec: 'Auto', standard: BroadcastStandard.dvbS2, label: 'مصدر HLS مفتوح — A Spor'),
    ];

    final channels = <Channel>[
      // ---- رياضي: روابط HLS مفتوحة تم التحقق من استجابتها ----
      Channel(id: 'ch_dash_sport', name: 'Al Iraqia Sport', transponderId: 'tp_sport_dash', category: ChannelCategory.sports, streamUrl: 'https://imn-live.esite-lab.com/hls/iraqia-sports-1.m3u8', logoUrl: 'https://i.imgur.com/DrrlxTO.png', sortOrder: 100),
      Channel(id: 'ch_kosmos_sport', name: 'Africa 24 Sport', transponderId: 'tp_sport_kosmos', category: ChannelCategory.sports, streamUrl: 'https://africa24.vedge.infomaniak.com/livecast/ik:africa24sport/manifest.m3u8', logoUrl: 'https://i0.wp.com/africa24tv.com/wp-content/uploads/2023/12/LOGO-AFRICASPORT-4-HD-sans-fond.png?fit=512%2C107&ssl=1', sortOrder: 101),
      Channel(id: 'ch_tv_play', name: '30A Golf Kingdom', transponderId: 'tp_sport_tvplay', category: ChannelCategory.sports, streamUrl: 'https://30a-tv.com/feeds/vidaa/golf.m3u8', logoUrl: 'https://i.imgur.com/Lv53nh4.png', sortOrder: 102),
      Channel(id: 'ch_fast_sport', name: 'ACCDN', transponderId: 'tp_sport_fastsport', category: ChannelCategory.sports, streamUrl: 'https://raycom-accdn-firetv.amagi.tv/playlist.m3u8', logoUrl: 'https://i.imgur.com/V6Kaqha.png', sortOrder: 103),
      Channel(id: 'ch_syria_sport_two', name: 'ACI Sport TV', transponderId: 'tp_sport_syria2', category: ChannelCategory.sports, streamUrl: 'https://webstream.multistream.it/memfs/e2cb3629-c1a2-495b-b43a-9eb386f04ed8.m3u8', logoUrl: 'https://i.imgur.com/U8cHMOt.png', sortOrder: 104),
      Channel(id: 'ch_alwan_sports', name: 'A Spor', transponderId: 'tp_sport_alwan', category: ChannelCategory.sports, streamUrl: 'https://rnttwmjcin.turknet.ercdn.net/lcpmvefbyo/aspor/aspor.m3u8', logoUrl: 'https://i.imgur.com/ZhkZzLf.png', sortOrder: 105),

      // ---- أخبار ----
      Channel(id: 'ch_aljazeera', name: 'الجزيرة', transponderId: 'tp_nile_2', category: ChannelCategory.news, streamUrl: _demoStreamHd),
      Channel(id: 'ch_france24ar', name: 'فرانس 24 عربي', transponderId: 'tp_hotbird_1', category: ChannelCategory.news, streamUrl: _demoStreamSd),
      Channel(id: 'ch_bbcarabic', name: 'بي بي سي عربي', transponderId: 'tp_hotbird_1', category: ChannelCategory.news, streamUrl: _demoStreamSd),
      Channel(id: 'ch_dwarabic', name: 'دويتشه فيله عربي', transponderId: 'tp_astra_1', category: ChannelCategory.news, streamUrl: _demoStreamSd),
      Channel(id: 'ch_nilenews', name: 'النيل للأخبار', transponderId: 'tp_nile_2', category: ChannelCategory.news, streamUrl: _demoStreamSd),
      Channel(id: 'ch_palestinetv', name: 'فلسطين اليوم', transponderId: 'tp_nile_2', category: ChannelCategory.news, streamUrl: _demoStreamSd),
      Channel(id: 'ch_trtworld', name: 'TRT وورلد', transponderId: 'tp_turksat_1', category: ChannelCategory.news, streamUrl: _demoStreamSd),

      // ---- عامة / منوعات ----
      Channel(id: 'ch_qatartv', name: 'قطر العامة', transponderId: 'tp_badr_1', category: ChannelCategory.general, streamUrl: _demoStreamSd),
      Channel(id: 'ch_dubaitv', name: 'دبي', transponderId: 'tp_badr_1', category: ChannelCategory.entertainment, streamUrl: _demoStreamHd),
      Channel(id: 'ch_abudhabitv', name: 'أبوظبي', transponderId: 'tp_badr_2', category: ChannelCategory.general, streamUrl: _demoStreamSd),
      Channel(id: 'ch_sharjahtv', name: 'الشارقة', transponderId: 'tp_badr_2', category: ChannelCategory.general, streamUrl: _demoStreamSd),
      Channel(id: 'ch_jordantv', name: 'الأردنية', transponderId: 'tp_nile_1', category: ChannelCategory.general, streamUrl: _demoStreamSd),
      Channel(id: 'ch_wataniya1', name: 'الوطنية 1 (تونس)', transponderId: 'tp_eutel8wb_1', category: ChannelCategory.general, streamUrl: _demoStreamSd),
      Channel(id: 'ch_sbc1', name: 'القناة السعودية', transponderId: 'tp_badr_1', category: ChannelCategory.general, streamUrl: _demoStreamSd),
      Channel(id: 'ch_trtarabi', name: 'TRT عربي', transponderId: 'tp_turksat_1', category: ChannelCategory.general, streamUrl: _demoStreamSd),

      // ---- أفلام ومسلسلات ----
      Channel(id: 'ch_niledrama', name: 'النيل دراما', transponderId: 'tp_nile_1', category: ChannelCategory.movies, streamUrl: _demoStreamHd),
      Channel(id: 'ch_syriadrama', name: 'سوريا دراما', transponderId: 'tp_nile_1', category: ChannelCategory.movies, streamUrl: _demoStreamSd),
      Channel(id: 'ch_cbc', name: 'CBC', transponderId: 'tp_nile_1', category: ChannelCategory.entertainment, streamUrl: _demoStreamSd),
      Channel(id: 'ch_one', name: 'ON E', transponderId: 'tp_nile_1', category: ChannelCategory.entertainment, streamUrl: _demoStreamSd),
      Channel(id: 'ch_dmc', name: 'DMC', transponderId: 'tp_nile_1', category: ChannelCategory.entertainment, streamUrl: _demoStreamSd),

      // ---- وثائقيات ----
      Channel(id: 'ch_nileculture', name: 'النيل للثقافة', transponderId: 'tp_nile_1', category: ChannelCategory.documentary, streamUrl: _demoStreamSd),

      // ---- دينية ----
      Channel(id: 'ch_quran', name: 'قناة القرآن الكريم', transponderId: 'tp_nile_3', category: ChannelCategory.religious, streamUrl: _demoStreamSd),
      Channel(id: 'ch_iqraa', name: 'اقرأ', transponderId: 'tp_nile_3', category: ChannelCategory.religious, streamUrl: _demoStreamSd),

      // ---- أطفال ----
      Channel(id: 'ch_toyor', name: 'طيور الجنة', transponderId: 'tp_nile_3', category: ChannelCategory.kids, streamUrl: _demoStreamSd),

      // ---- موسيقى ----
      Channel(id: 'ch_mazzika', name: 'مزيكا', transponderId: 'tp_nile_1', category: ChannelCategory.music, streamUrl: _demoStreamSd),

      // ---- عرض 4K توضيحي ----
      Channel(id: 'ch_demo4k', name: 'عرض تجريبي 4K', transponderId: 'tp_nile_1', category: ChannelCategory.uhd4k, streamUrl: _demoStreamHd),
    ];

    final now = DateTime.now();
    DateTime hourStart(int offsetHours) {
      final base = DateTime(now.year, now.month, now.day, now.hour);
      return base.add(Duration(hours: offsetHours));
    }

    final epg = <EpgProgram>[
      EpgProgram(id: 'epg_aj_1', channelId: 'ch_aljazeera', title: 'نشرة الأخبار الرئيسية', start: hourStart(-1), end: hourStart(0), description: 'أبرز الأحداث السياسية والاقتصادية خلال الساعة الماضية.'),
      EpgProgram(id: 'epg_aj_2', channelId: 'ch_aljazeera', title: 'تحت المجهر', start: hourStart(0), end: hourStart(1), description: 'برنامج تحليلي أسبوعي.'),
      EpgProgram(id: 'epg_aj_3', channelId: 'ch_aljazeera', title: 'ملفات', start: hourStart(1), end: hourStart(2)),
      EpgProgram(id: 'epg_dubai_1', channelId: 'ch_dubaitv', title: 'صباح الإمارات', start: hourStart(-1), end: hourStart(0)),
      EpgProgram(id: 'epg_dubai_2', channelId: 'ch_dubaitv', title: 'مسلسل اليوم', start: hourStart(0), end: hourStart(1)),
      EpgProgram(id: 'epg_dubai_3', channelId: 'ch_dubaitv', title: 'منوعات المساء', start: hourStart(1), end: hourStart(2)),
      EpgProgram(id: 'epg_drama_1', channelId: 'ch_niledrama', title: 'فيلم العرض الأول', start: hourStart(-1), end: hourStart(1)),
      EpgProgram(id: 'epg_drama_2', channelId: 'ch_niledrama', title: 'حلقة من مسلسل', start: hourStart(1), end: hourStart(2)),
      EpgProgram(id: 'epg_quran_1', channelId: 'ch_quran', title: 'تلاوات من الحرم المكي', start: hourStart(-1), end: hourStart(2)),
      EpgProgram(id: 'epg_toyor_1', channelId: 'ch_toyor', title: 'أناشيد الأطفال', start: hourStart(-1), end: hourStart(0)),
      EpgProgram(id: 'epg_toyor_2', channelId: 'ch_toyor', title: 'قصص قبل النوم', start: hourStart(0), end: hourStart(1)),
    ];

    return SeedBundle(
      satellites: satellites,
      transponders: transponders,
      channels: channels,
      epg: epg,
    );
  }
}
