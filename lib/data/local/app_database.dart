import 'package:hive_flutter/hive_flutter.dart';

import '../models/models.dart';
import 'hive_adapters.dart';
import 'seed_data.dart';
import 'bein_sports_channels.dart';
import 'bein_playlist_importer.dart';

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
    await BeinPlaylistImporter.importAll();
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
      if (!transponderBox.containsKey(tp.id)) {
        await transponderBox.put(tp.id, tp);
      }
    }

    // Clean up the retired Aram-server records already present in old installations.
    for (final key in channelBox.keys.toList()) {
      final channel = channelBox.get(key);
      if (key.toString().startsWith('aram_server_') ||
          channel?.transponderId == 'tp_aram_servers') {
        await channelBox.delete(key);
      }
    }
    await transponderBox.delete('tp_aram_servers');

    // Install the dedicated 29-entry beIN catalogue on new and existing installs.
    if (!satelliteBox.containsKey(BeinSportsChannels.satelliteId)) {
      await satelliteBox.put(
        BeinSportsChannels.satelliteId,
        Satellite(
          id: BeinSportsChannels.satelliteId,
          name: 'beIN SPORTS',
          orbitalPosition: 0,
          isEnabled: true,
        ),
      );
    }
    if (!transponderBox.containsKey(BeinSportsChannels.transponderId)) {
      await transponderBox.put(
        BeinSportsChannels.transponderId,
        Transponder(
          id: BeinSportsChannels.transponderId,
          satelliteId: BeinSportsChannels.satelliteId,
          frequencyMhz: 0,
          polarization: Polarization.horizontal,
          symbolRateKs: 0,
          fec: 'Auto',
          standard: BroadcastStandard.dvbS2,
          label: 'beIN SPORTS',
        ),
      );
    }
    for (final channel in BeinSportsChannels.build()) {
      if (!channelBox.containsKey(channel.id)) {
        await channelBox.put(channel.id, channel);
      }
    }

    // Restore missing built-in sports channels on every startup.
    // Preserve existing user settings and custom channels.
    const visibilityRepairKey = 'iptv_channel_visibility_repair_v3';

    for (final channel in seed.channels.where(
      (c) => c.category == ChannelCategory.sports,
    )) {
      if (!channelBox.containsKey(channel.id)) {
        await channelBox.put(channel.id, channel);
      }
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
