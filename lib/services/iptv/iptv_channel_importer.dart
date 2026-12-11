import '../../data/models/models.dart';
import '../../data/repositories/repositories.dart';
import 'iptv_playlist_service.dart';

class IptvImportSummary {
  const IptvImportSummary({required this.added, required this.updated});

  final int added;
  final int updated;
}

/// Shared, idempotent save path for both the startup refresh and manual source
/// refreshes. It never overwrites a channel that belongs to another group.
class IptvChannelLibraryImporter {
  final ChannelRepository _channelRepo = ChannelRepository();
  final SatelliteRepository _satelliteRepo = SatelliteRepository();
  final TransponderRepository _transponderRepo = TransponderRepository();

  Future<IptvImportSummary> saveEntries(List<IptvChannelEntry> entries) async {
    final satellite = await _satelliteRepo.upsert(
      id: 'sat_iptv_internet',
      name: 'قنوات الإنترنت (IPTV)',
      orbitalPosition: 0,
      isEnabled: true,
    );
    final transponder = await _transponderRepo.upsert(
      id: 'tp_iptv_internet',
      satelliteId: satellite.id,
      frequencyMhz: 0,
      polarization: Polarization.horizontal,
      symbolRateKs: 0,
      fec: 'IPTV',
      standard: BroadcastStandard.dvbS2,
      label: 'بث عبر الإنترنت — ليس تردداً فضائياً',
    );

    final existingInternetByUrl = <String, Channel>{};
    for (final channel in _channelRepo.getAll()) {
      if (channel.transponderId == transponder.id) {
        existingInternetByUrl[_urlKey(channel.streamUrl)] = channel;
      }
    }

    var added = 0;
    var updated = 0;
    for (final entry in entries) {
      final key = _urlKey(entry.streamUrl);
      final existing = existingInternetByUrl[key];
      var id = existing?.id ?? IptvPlaylistService.stableChannelId(entry.streamUrl);

      if (existing == null) {
        var conflict = _channelRepo.getById(id);
        var suffix = 2;
        while (conflict != null) {
          id = '${IptvPlaylistService.stableChannelId(entry.streamUrl)}_$suffix';
          conflict = _channelRepo.getById(id);
          suffix++;
        }
      }

      await _channelRepo.upsert(
        id: id,
        name: entry.name,
        transponderId: transponder.id,
        category: ChannelCategory.sports,
        streamUrl: entry.streamUrl,
        logoUrl: entry.logoUrl ?? existing?.logoUrl,
        epgChannelId: entry.tvgId ?? existing?.epgChannelId,
        parentalPin: existing?.parentalPin,
        userAgent: entry.userAgent ?? existing?.userAgent,
      );
      if (existing == null) {
        added++;
      } else {
        updated++;
      }
      final saved = _channelRepo.getById(id);
      if (saved != null) existingInternetByUrl[key] = saved;
    }

    return IptvImportSummary(added: added, updated: updated);
  }

  String _urlKey(String url) =>
      Uri.tryParse(url.trim())?.toString() ?? url.trim();
}
