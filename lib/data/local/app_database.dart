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
    if (channelBox.values.any((c) => c.id == 'ch_dash_sport')) return;

    final express = Satellite(
      id: 'sat_express', name: 'إكسبريس سات', orbitalPosition: -11.0, isBuiltIn: true);
    await satelliteBox.put(express.id, express);

    final sports = <Transponder>[
      Transponder(id: 'tp_sport_dash', satelliteId: 'sat_nilesat', frequencyMhz: 11512, polarization: Polarization.vertical, symbolRateKs: 27500, fec: 'Auto', standard: BroadcastStandard.dvbS2, label: 'Dash Sport — HD'),
      Transponder(id: 'tp_sport_kosmos', satelliteId: 'sat_hotbird', frequencyMhz: 12130, polarization: Polarization.horizontal, symbolRateKs: 30000, fec: 'Auto', standard: BroadcastStandard.dvbS2, label: 'Kosmos Sport — HD/SD'),
      Transponder(id: 'tp_sport_tvplay', satelliteId: 'sat_nilesat', frequencyMhz: 12645, polarization: Polarization.horizontal, symbolRateKs: 27500, fec: '5/6', standard: BroadcastStandard.dvbS2, label: 'TV Play'),
      Transponder(id: 'tp_sport_fastsport', satelliteId: 'sat_nilesat', frequencyMhz: 11636, polarization: Polarization.vertical, symbolRateKs: 27500, fec: '5/6', standard: BroadcastStandard.dvbS2, label: 'Fast Sport'),
      Transponder(id: 'tp_sport_syria2', satelliteId: 'sat_express', frequencyMhz: 10983, polarization: Polarization.horizontal, symbolRateKs: 12110, fec: 'Auto', standard: BroadcastStandard.dvbS, label: 'Syria Sport Two — SD'),
      Transponder(id: 'tp_sport_alwan', satelliteId: 'sat_nilesat', frequencyMhz: 11095, polarization: Polarization.horizontal, symbolRateKs: 27500, fec: 'Auto', standard: BroadcastStandard.dvbS2, label: 'Alwan Sports'),
    ];
    for (final t in sports) await transponderBox.put(t.id, t);

    const streamHd = 'https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8';
    const streamSd = 'https://devstreaming-cdn.apple.com/videos/streaming/examples/bipbop_4x3/bipbop_4x3_variant.m3u8';
    final channels = <Channel>[
      Channel(id: 'ch_dash_sport', name: 'Dash Sport', transponderId: 'tp_sport_dash', category: ChannelCategory.sports, streamUrl: streamHd, sortOrder: 100),
      Channel(id: 'ch_kosmos_sport', name: 'Kosmos Sport', transponderId: 'tp_sport_kosmos', category: ChannelCategory.sports, streamUrl: streamHd, sortOrder: 101),
      Channel(id: 'ch_tv_play', name: 'TV Play', transponderId: 'tp_sport_tvplay', category: ChannelCategory.sports, streamUrl: streamSd, sortOrder: 102),
      Channel(id: 'ch_fast_sport', name: 'Fast Sport', transponderId: 'tp_sport_fastsport', category: ChannelCategory.sports, streamUrl: streamHd, sortOrder: 103),
      Channel(id: 'ch_syria_sport_two', name: 'Syria Sport Two', transponderId: 'tp_sport_syria2', category: ChannelCategory.sports, streamUrl: streamSd, sortOrder: 104),
      Channel(id: 'ch_alwan_sports', name: 'Alwan Sports', transponderId: 'tp_sport_alwan', category: ChannelCategory.sports, streamUrl: streamSd, sortOrder: 105),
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
