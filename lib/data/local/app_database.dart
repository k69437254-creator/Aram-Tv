import 'package:hive_flutter/hive_flutter.dart';
import '../models/models.dart';
import 'hive_adapters.dart';
import 'seed_data.dart';

class HiveBoxes {
  HiveBoxes._();

  static const String satellites = 'satellites';
  static const String transponders = 'transponders';
  static const String channels = 'channels';
  static const String epg = 'epg';
  static const String pairedDevices = 'paired_devices';
}

/// تهيئة التخزين المحلي: تُستدعى مرة واحدة قبل `runApp`.
/// تضمن أيضاً وجود بيانات تجريبية غنية عند أول تشغيل فقط.
class AppDatabase {
  AppDatabase._();

  static bool _initialized = false;

  static Future<void> initialize() async {
    if (_initialized) return;
    await Hive.initFlutter();
    registerHiveAdapters();

    await Future.wait([
      Hive.openBox<Satellite>(HiveBoxes.satellites),
      Hive.openBox<Transponder>(HiveBoxes.transponders),
      Hive.openBox<Channel>(HiveBoxes.channels),
      Hive.openBox<EpgProgram>(HiveBoxes.epg),
      Hive.openBox<PairedDevice>(HiveBoxes.pairedDevices),
    ]);

    await _seedIfEmpty();
    await _ensureSportsMode();
    _initialized = true;
  }

  /// يضيف الوضع الرياضي إلى قواعد البيانات القديمة دون تكرار البيانات.
  static Future<void> _ensureSportsMode() async {
    final satelliteBox = Hive.box<Satellite>(HiveBoxes.satellites);
    final transponderBox = Hive.box<Transponder>(HiveBoxes.transponders);
    final channelBox = Hive.box<Channel>(HiveBoxes.channels);

    final express = Satellite(
      id: 'sat_express', name: 'إكسبريس سات', orbitalPosition: -11.0, isBuiltIn: true);
    if (!satelliteBox.containsKey(express.id)) {
      await satelliteBox.put(express.id, express);
    }

    final sports = <Transponder>[
      Transponder(id: 'tp_sport_dash', satelliteId: 'sat_nilesat', frequencyMhz: 11512, polarization: Polarization.vertical, symbolRateKs: 27500, fec: 'Auto', standard: BroadcastStandard.dvbS2, label: 'مصدر HLS مفتوح — Al Iraqia Sport'),
      Transponder(id: 'tp_sport_kosmos', satelliteId: 'sat_hotbird', frequencyMhz: 12130, polarization: Polarization.horizontal, symbolRateKs: 30000, fec: 'Auto', standard: BroadcastStandard.dvbS2, label: 'مصدر HLS مفتوح — Africa 24 Sport'),
      Transponder(id: 'tp_sport_tvplay', satelliteId: 'sat_nilesat', frequencyMhz: 12645, polarization: Polarization.horizontal, symbolRateKs: 27500, fec: '5/6', standard: BroadcastStandard.dvbS2, label: 'مصدر HLS مفتوح — 30A Golf Kingdom'),
      Transponder(id: 'tp_sport_fastsport', satelliteId: 'sat_nilesat', frequencyMhz: 11636, polarization: Polarization.vertical, symbolRateKs: 27500, fec: '5/6', standard: BroadcastStandard.dvbS2, label: 'مصدر HLS مفتوح — ACCDN'),
      Transponder(id: 'tp_sport_syria2', satelliteId: 'sat_express', frequencyMhz: 10983, polarization: Polarization.horizontal, symbolRateKs: 12110, fec: 'Auto', standard: BroadcastStandard.dvbS, label: 'مصدر HLS مفتوح — ACI Sport TV'),
      Transponder(id: 'tp_sport_alwan', satelliteId: 'sat_nilesat', frequencyMhz: 11095, polarization: Polarization.horizontal, symbolRateKs: 27500, fec: 'Auto', standard: BroadcastStandard.dvbS2, label: 'مصدر HLS مفتوح — A Spor'),
    ];
    for (final t in sports) await transponderBox.put(t.id, t);

    final channels = <Channel>[
      Channel(id: 'ch_dash_sport', name: 'Al Iraqia Sport', transponderId: 'tp_sport_dash', category: ChannelCategory.sports, streamUrl: 'https://imn-live.esite-lab.com/hls/iraqia-sports-1.m3u8', logoUrl: 'https://i.imgur.com/DrrlxTO.png', sortOrder: 100),
      Channel(id: 'ch_kosmos_sport', name: 'Africa 24 Sport', transponderId: 'tp_sport_kosmos', category: ChannelCategory.sports, streamUrl: 'https://africa24.vedge.infomaniak.com/livecast/ik:africa24sport/manifest.m3u8', logoUrl: 'https://i0.wp.com/africa24tv.com/wp-content/uploads/2023/12/LOGO-AFRICASPORT-4-HD-sans-fond.png?fit=512%2C107&ssl=1', sortOrder: 101),
      Channel(id: 'ch_tv_play', name: '30A Golf Kingdom', transponderId: 'tp_sport_tvplay', category: ChannelCategory.sports, streamUrl: 'https://30a-tv.com/feeds/vidaa/golf.m3u8', logoUrl: 'https://i.imgur.com/Lv53nh4.png', sortOrder: 102),
      Channel(id: 'ch_fast_sport', name: 'ACCDN', transponderId: 'tp_sport_fastsport', category: ChannelCategory.sports, streamUrl: 'https://raycom-accdn-firetv.amagi.tv/playlist.m3u8', logoUrl: 'https://i.imgur.com/V6Kaqha.png', sortOrder: 103),
      Channel(id: 'ch_syria_sport_two', name: 'ACI Sport TV', transponderId: 'tp_sport_syria2', category: ChannelCategory.sports, streamUrl: 'https://webstream.multistream.it/memfs/e2cb3629-c1a2-495b-b43a-9eb386f04ed8.m3u8', logoUrl: 'https://i.imgur.com/U8cHMOt.png', sortOrder: 104),
      Channel(id: 'ch_alwan_sports', name: 'A Spor', transponderId: 'tp_sport_alwan', category: ChannelCategory.sports, streamUrl: 'https://rnttwmjcin.turknet.ercdn.net/lcpmvefbyo/aspor/aspor.m3u8', logoUrl: 'https://i.imgur.com/ZhkZzLf.png', sortOrder: 105),
    ];
    for (final c in channels) await channelBox.put(c.id, c);
  }

  static Future<void> _seedIfEmpty() async {
    final satBox = Hive.box<Satellite>(HiveBoxes.satellites);
    if (satBox.isNotEmpty) return; // بيانات موجودة فعلاً — لا تكرار.

    final seed = SeedData.build();

    final satelliteBox = Hive.box<Satellite>(HiveBoxes.satellites);
    final transponderBox = Hive.box<Transponder>(HiveBoxes.transponders);
    final channelBox = Hive.box<Channel>(HiveBoxes.channels);
    final epgBox = Hive.box<EpgProgram>(HiveBoxes.epg);

    for (final s in seed.satellites) {
      await satelliteBox.put(s.id, s);
    }
    for (final t in seed.transponders) {
      await transponderBox.put(t.id, t);
    }
    for (final c in seed.channels) {
      await channelBox.put(c.id, c);
    }
    for (final e in seed.epg) {
      await epgBox.put(e.id, e);
    }
  }

  static Box<Satellite> get satellites => Hive.box(HiveBoxes.satellites);
  static Box<Transponder> get transponders => Hive.box(HiveBoxes.transponders);
  static Box<Channel> get channels => Hive.box(HiveBoxes.channels);
  static Box<EpgProgram> get epg => Hive.box(HiveBoxes.epg);
  static Box<PairedDevice> get pairedDevices =>
      Hive.box(HiveBoxes.pairedDevices);
}
