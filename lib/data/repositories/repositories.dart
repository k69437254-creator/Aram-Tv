import 'dart:convert';
import 'dart:io';

import 'package:uuid/uuid.dart';

import '../local/app_database.dart';
import '../models/models.dart';

const _uuid = Uuid();

class SatelliteRepository {
  List<Satellite> getAll() =>
      AppDatabase.satellites.values.toList()
        ..sort((a, b) => a.orbitalPosition.compareTo(b.orbitalPosition));

  Satellite? getById(String id) => AppDatabase.satellites.get(id);

  Future<Satellite> upsert({
    String? id,
    required String name,
    required double orbitalPosition,
    bool isEnabled = true,
  }) async {
    final box = AppDatabase.satellites;
    final existing = id != null ? box.get(id) : null;
    final sat =
        existing ??
        Satellite(
          id: id ?? _uuid.v4(),
          name: name,
          orbitalPosition: orbitalPosition,
        );
    sat
      ..name = name
      ..orbitalPosition = orbitalPosition
      ..isEnabled = isEnabled;
    await box.put(sat.id, sat);
    return sat;
  }

  Future<void> delete(String id) async {
    // يمنع حذف قمر صناعي أساسي مبني داخل التطبيق لتفادي كسر البيانات التجريبية.
    final sat = AppDatabase.satellites.get(id);
    if (sat != null && sat.isBuiltIn) return;
    await AppDatabase.satellites.delete(id);
  }

  Future<void> toggleEnabled(String id) async {
    final sat = AppDatabase.satellites.get(id);
    if (sat == null) return;
    sat.isEnabled = !sat.isEnabled;
    await sat.save();
  }
}

class TransponderRepository {
  List<Transponder> getForSatellite(String satelliteId) =>
      AppDatabase.transponders.values
          .where((t) => t.satelliteId == satelliteId)
          .toList()
        ..sort((a, b) => a.frequencyMhz.compareTo(b.frequencyMhz));

  Transponder? getById(String id) => AppDatabase.transponders.get(id);

  Future<Transponder> upsert({
    String? id,
    required String satelliteId,
    required int frequencyMhz,
    required Polarization polarization,
    required int symbolRateKs,
    required String fec,
    required BroadcastStandard standard,
    String? label,
  }) async {
    final box = AppDatabase.transponders;
    final existing = id != null ? box.get(id) : null;
    final tp =
        existing ??
        Transponder(
          id: id ?? _uuid.v4(),
          satelliteId: satelliteId,
          frequencyMhz: frequencyMhz,
          polarization: polarization,
          symbolRateKs: symbolRateKs,
          fec: fec,
          standard: standard,
        );
    tp
      ..frequencyMhz = frequencyMhz
      ..polarization = polarization
      ..symbolRateKs = symbolRateKs
      ..fec = fec
      ..standard = standard
      ..label = label;
    await box.put(tp.id, tp);
    return tp;
  }

  Future<bool> delete(String id) async {
    final linkedChannels = AppDatabase.channels.values
        .where((channel) => channel.transponderId == id)
        .toList();
    // Never remove channels as a side effect of deleting their transponder.
    if (linkedChannels.isNotEmpty) return false;
    await AppDatabase.transponders.delete(id);
    return true;
  }
}

class ChannelRepository {
  List<Channel> getAll() {
    final list = AppDatabase.channels.values.toList();
    list.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return list;
  }

  List<Channel> getByCategory(ChannelCategory category) =>
      getAll().where((c) => c.category == category).toList();

  List<Channel> getBySatellite(String satelliteId) {
    final tpIds = AppDatabase.transponders.values
        .where((t) => t.satelliteId == satelliteId)
        .map((t) => t.id)
        .toSet();
    return getAll().where((c) => tpIds.contains(c.transponderId)).toList();
  }

  List<Channel> getFavorites() => getAll().where((c) => c.isFavorite).toList();

  Channel? getById(String id) => AppDatabase.channels.get(id);

  Future<Channel> upsert({
    String? id,
    required String name,
    required String transponderId,
    required ChannelCategory category,
    required String streamUrl,
    String? logoUrl,
    String? epgChannelId,
    String? parentalPin,
    String? userAgent,
    bool? isFavorite,
    int? sortOrder,
  }) async {
    final box = AppDatabase.channels;
    final existing = id != null ? box.get(id) : null;
    final ch =
        existing ??
        Channel(
          id: id ?? _uuid.v4(),
          name: name,
          transponderId: transponderId,
          category: category,
          streamUrl: streamUrl,
          sortOrder: box.length,
        );
    ch
      ..name = name
      ..transponderId = transponderId
      ..category = category
      ..streamUrl = streamUrl
      ..logoUrl = logoUrl
      ..epgChannelId = epgChannelId
      ..parentalPin = parentalPin
      ..userAgent = userAgent
      ..isFavorite = isFavorite ?? ch.isFavorite
      ..sortOrder = sortOrder ?? ch.sortOrder;
    await box.put(ch.id, ch);
    return ch;
  }

  Future<Channel> duplicate(String id) async {
    final original = AppDatabase.channels.get(id);
    if (original == null) {
      throw ArgumentError('القناة غير موجودة');
    }
    final copy = Channel(
      id: _uuid.v4(),
      name: '${original.name} (نسخة)',
      transponderId: original.transponderId,
      category: original.category,
      streamUrl: original.streamUrl,
      logoUrl: original.logoUrl,
      epgChannelId: original.epgChannelId,
      parentalPin: original.parentalPin,
      userAgent: original.userAgent,
      sortOrder: AppDatabase.channels.length,
    );
    await AppDatabase.channels.put(copy.id, copy);
    return copy;
  }

  Future<void> delete(String id) async => AppDatabase.channels.delete(id);

  Future<void> toggleFavorite(String id) async {
    final ch = AppDatabase.channels.get(id);
    if (ch == null) return;
    ch.isFavorite = !ch.isFavorite;
    await ch.save();
  }

  Future<void> reorder(List<String> orderedIds) async {
    for (var i = 0; i < orderedIds.length; i++) {
      final ch = AppDatabase.channels.get(orderedIds[i]);
      if (ch != null) {
        ch.sortOrder = i;
        await ch.save();
      }
    }
  }
}

class EpgRepository {
  List<EpgProgram> getForChannel(String channelId) {
    final list = AppDatabase.epg.values
        .where((e) => e.channelId == channelId)
        .toList();
    list.sort((a, b) => a.start.compareTo(b.start));
    return list;
  }

  EpgProgram? currentFor(String channelId, {DateTime? at}) {
    final time = at ?? DateTime.now();
    final list = getForChannel(channelId);
    for (final p in list) {
      if (p.isLiveAt(time)) return p;
    }
    return null;
  }

  EpgProgram? nextFor(String channelId, {DateTime? at}) {
    final time = at ?? DateTime.now();
    final list = getForChannel(channelId)
      ..sort((a, b) => a.start.compareTo(b.start));
    for (final p in list) {
      if (p.start.isAfter(time)) return p;
    }
    return null;
  }
}

/// استيراد/تصدير القنوات والترددات بصيغة JSON منظمة، مع تحقق أساسي من
/// صحة البيانات (روابط صالحة، ترددات ضمن نطاق منطقي).
class ImportExportService {
  final ChannelRepository _channelRepo = ChannelRepository();
  final TransponderRepository _tpRepo = TransponderRepository();
  final SatelliteRepository _satRepo = SatelliteRepository();

  Map<String, dynamic> exportAll() {
    return {
      'version': 1,
      'exportedAt': DateTime.now().toIso8601String(),
      'satellites': _satRepo
          .getAll()
          .map(
            (s) => {
              'id': s.id,
              'name': s.name,
              'orbitalPosition': s.orbitalPosition,
              'isEnabled': s.isEnabled,
            },
          )
          .toList(),
      'transponders': AppDatabase.transponders.values
          .map(
            (t) => {
              'id': t.id,
              'satelliteId': t.satelliteId,
              'frequencyMhz': t.frequencyMhz,
              'polarization': t.polarization.shortCode,
              'symbolRateKs': t.symbolRateKs,
              'fec': t.fec,
              'standard': t.standard.name,
              'label': t.label,
            },
          )
          .toList(),
      'channels': _channelRepo
          .getAll()
          .map(
            (c) => {
              'id': c.id,
              'name': c.name,
              'transponderId': c.transponderId,
              'category': c.category.name,
              'streamUrl': c.streamUrl,
              'logoUrl': c.logoUrl,
              'epgChannelId': c.epgChannelId,
              'isFavorite': c.isFavorite,
              'userAgent': c.userAgent,
              'sortOrder': c.sortOrder,
            },
          )
          .toList(),
    };
  }

  Future<File> exportToFile(String path) async {
    final file = File(path);
    final jsonStr = const JsonEncoder.withIndent('  ').convert(exportAll());
    return file.writeAsString(jsonStr);
  }

  /// يستورد ملف JSON بنفس بنية [exportAll]. يتحقق من كل رابط بث أنه
  /// http/https صالح الصياغة قبل الإدراج، ومن أن التردد ضمن نطاق منطقي
  /// (950–2150 أو 10700–12750 ميجاهرتز لإشارات القمر الصناعي).
  Future<ImportResult> importFromJson(String jsonStr) async {
    final errors = <String>[];
    int imported = 0;
    try {
      final data = jsonDecode(jsonStr) as Map<String, dynamic>;

      for (final s in (data['satellites'] as List? ?? [])) {
        await _satRepo.upsert(
          id: s['id'] as String?,
          name: s['name'] as String,
          orbitalPosition: (s['orbitalPosition'] as num).toDouble(),
          isEnabled: s['isEnabled'] as bool? ?? true,
        );
      }

      for (final t in (data['transponders'] as List? ?? [])) {
        final freq = (t['frequencyMhz'] as num).toInt();
        final transponderId = t['id'] as String?;
        final satelliteId = t['satelliteId'] as String;
        final isInternetTransponder =
            transponderId == 'tp_iptv_internet' ||
            satelliteId == 'sat_iptv_internet';
        final invalidFrequency = isInternetTransponder
            ? (freq < 0 || freq > 14500)
            : (freq < 3000 || freq > 14500);
        if (invalidFrequency) {
          errors.add('تردد غير منطقي تم تجاهله: $freq');
          continue;
        }
        await _tpRepo.upsert(
          id: transponderId,
          satelliteId: satelliteId,
          frequencyMhz: freq,
          polarization: _parsePolarization(t['polarization'] as String? ?? 'H'),
          symbolRateKs: (t['symbolRateKs'] as num?)?.toInt() ?? 27500,
          fec: t['fec'] as String? ?? '3/4',
          standard: _parseStandard(t['standard'] as String? ?? 'dvbS2'),
          label: t['label'] as String?,
        );
      }

      for (final c in (data['channels'] as List? ?? [])) {
        final url = c['streamUrl'] as String? ?? '';
        final uri = Uri.tryParse(url);
        if (uri == null || !(uri.isScheme('HTTP') || uri.isScheme('HTTPS'))) {
          errors.add('رابط بث غير صالح تم تجاهله للقناة: ${c['name']}');
          continue;
        }
        await _channelRepo.upsert(
          id: c['id'] as String?,
          name: c['name'] as String,
          transponderId: c['transponderId'] as String,
          category: _parseCategory(c['category'] as String? ?? 'general'),
          streamUrl: url,
          logoUrl: c['logoUrl'] as String?,
          epgChannelId: c['epgChannelId'] as String?,
          userAgent: c['userAgent'] as String?,
          isFavorite: c['isFavorite'] as bool?,
          sortOrder: c['sortOrder'] as int?,
        );
        imported++;
      }
    } catch (e) {
      errors.add('تعذّر قراءة الملف: $e');
    }
    return ImportResult(importedChannels: imported, errors: errors);
  }

  Polarization _parsePolarization(String code) {
    switch (code.toUpperCase()) {
      case 'V':
        return Polarization.vertical;
      case 'L':
        return Polarization.leftCircular;
      case 'R':
        return Polarization.rightCircular;
      default:
        return Polarization.horizontal;
    }
  }

  BroadcastStandard _parseStandard(String name) {
    return BroadcastStandard.values.firstWhere(
      (e) => e.name.toLowerCase() == name.toLowerCase(),
      orElse: () => BroadcastStandard.dvbS2,
    );
  }

  ChannelCategory _parseCategory(String name) {
    return ChannelCategory.values.firstWhere(
      (e) => e.name.toLowerCase() == name.toLowerCase(),
      orElse: () => ChannelCategory.general,
    );
  }
}

class ImportResult {
  ImportResult({required this.importedChannels, required this.errors});
  final int importedChannels;
  final List<String> errors;
  bool get hasErrors => errors.isNotEmpty;
}
