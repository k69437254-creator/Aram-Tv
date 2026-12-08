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

    await Hive.openBox<dynamic>('app_settings');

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

  /// يرحّل النسخ السابقة إلى مكتبة قنوات كرة قدم/رياضة مجانية فقط.
  /// روابط HLS هي بث عبر الإنترنت؛ بيانات الأقمار والترددات ليست بديلاً عن جهاز استقبال.
  static Future<void> _ensureSportsMode() async {
    final settings = Hive.box<dynamic>('app_settings');
    final satelliteBox = Hive.box<Satellite>(HiveBoxes.satellites);
    final transponderBox = Hive.box<Transponder>(HiveBoxes.transponders);
    final channelBox = Hive.box<Channel>(HiveBoxes.channels);
    final seed = SeedData.build();

    // Keep the built-in satellite catalogue available for the existing UI.
    for (final satellite in seed.satellites) {
      if (!satelliteBox.containsKey(satellite.id)) {
        await satelliteBox.put(satellite.id, satellite);
      }
    }
    for (final tp in seed.transponders.where((t) => t.id.startsWith('tp_sport_'))) {
      await transponderBox.put(tp.id, tp);
    }

    if (settings.get('football_only_migration_v2') != true) {
      // One-time migration: remove demo/general channels and obsolete sports entries.
      await channelBox.clear();
      await Hive.box<EpgProgram>(HiveBoxes.epg).clear();
      for (final channel in seed.channels.where((c) => c.category == ChannelCategory.sports)) {
        await channelBox.put(channel.id, channel);
      }
      await settings.put('football_only_migration_v2', true);
    } else {
      // Enforce a sports-only catalogue without erasing user-added sports channels.
      final nonSports = channelBox.values
          .where((channel) => channel.category != ChannelCategory.sports)
          .map((channel) => channel.id)
          .toList();
      if (nonSports.isNotEmpty) await channelBox.deleteAll(nonSports);
    }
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
