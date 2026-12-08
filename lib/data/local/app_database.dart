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
    for (final tp in seed.transponders.where(
      (t) => t.id.startsWith('tp_sport_') || t.id == 'tp_iptv_internet',
    )) {
      await transponderBox.put(tp.id, tp);
    }

    // Restore missing built-in sports channels on every startup.
    // Preserve existing user settings and custom channels.
    const visibilityRepairKey = 'iptv_channel_visibility_repair_v3';

    for (final channel in seed.channels.where(
      (c) => c.category == ChannelCategory.sports,
    )) {
      final existing = channelBox.get(channel.id);

      final restored = Channel(
        id: channel.id,
        name: existing?.name ?? channel.name,
        transponderId: 'tp_iptv_internet',
        category: ChannelCategory.sports,
        streamUrl: (existing?.streamUrl.trim().isNotEmpty ?? false)
            ? existing!.streamUrl
            : channel.streamUrl,
        logoUrl: (existing?.logoUrl?.trim().isNotEmpty ?? false)
            ? existing!.logoUrl
            : channel.logoUrl,
        epgChannelId: existing?.epgChannelId ?? channel.epgChannelId,
        isFavorite: existing?.isFavorite ?? channel.isFavorite,
        parentalPin: existing?.parentalPin ?? channel.parentalPin,
        userAgent: existing?.userAgent ?? channel.userAgent,
        sortOrder: existing?.sortOrder ?? channel.sortOrder,
      );

      await channelBox.put(restored.id, restored);
    }

    await settings.put(visibilityRepairKey, true);
    await settings.put('football_only_migration_v2', true);
  }

  static Future<void> _seedIfEmpty() async {
    final seed = SeedData.build();

    final satelliteBox = Hive.box<Satellite>(HiveBoxes.satellites);
    final transponderBox = Hive.box<Transponder>(HiveBoxes.transponders);
    final channelBox = Hive.box<Channel>(HiveBoxes.channels);
    final epgBox = Hive.box<EpgProgram>(HiveBoxes.epg);

    // Initialize each data box independently.
    if (satelliteBox.isEmpty) {
      for (final item in seed.satellites) {
        await satelliteBox.put(item.id, item);
      }
    }

    if (transponderBox.isEmpty) {
      for (final item in seed.transponders) {
        await transponderBox.put(item.id, item);
      }
    }

    if (channelBox.isEmpty) {
      for (final item in seed.channels) {
        await channelBox.put(item.id, item);
      }
    }

    if (epgBox.isEmpty) {
      for (final item in seed.epg) {
        await epgBox.put(item.id, item);
      }
    }
  }

  static Box<Satellite> get satellites => Hive.box(HiveBoxes.satellites);
  static Box<Transponder> get transponders => Hive.box(HiveBoxes.transponders);
  static Box<Channel> get channels => Hive.box(HiveBoxes.channels);
  static Box<EpgProgram> get epg => Hive.box(HiveBoxes.epg);
  static Box<PairedDevice> get pairedDevices =>
      Hive.box(HiveBoxes.pairedDevices);
}
