import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../services/vip/vip_stream_headers.dart';
import 'live_stream_playback_hints.dart';
import '../../presentation/phone/player/phone_player_screen.dart';
import '../../presentation/tv/player/tv_player_screen.dart';

/// Reuses Aram TV's existing phone/TV player and channel repository for
/// additional public live-stream sources. No stream is started automatically.
Future<void> playLiveSourceStream({
  required BuildContext context,
  required WidgetRef ref,
  required bool isTv,
  required String sourceKey,
  required String sourceName,
  required String channelName,
  required String streamUrl,
  String? logoUrl,
  Map<String, String> headers = const <String, String>{},
  bool? forceHls,
}) async {
  final uri = Uri.tryParse(streamUrl.trim());
  if (uri == null ||
      !uri.hasAuthority ||
      !(uri.isScheme('http') || uri.isScheme('https'))) {
    throw const FormatException('رابط البث غير صالح.');
  }

  final safeKey = sourceKey.toLowerCase().replaceAll(
    RegExp(r'[^a-z0-9_]+'),
    '_',
  );
  final satelliteId = 'sat_live_$safeKey';
  final transponderId = 'tp_live_$safeKey';
  final channelHash = md5
      .convert(
        utf8.encode('$sourceKey|${channelName.trim()}|${uri.toString()}'),
      )
      .toString();
  final channelId = 'live_${safeKey}_$channelHash';

  final satellite = await ref
      .read(satelliteRepoProvider)
      .upsert(
        id: satelliteId,
        name: sourceName,
        orbitalPosition: 0,
        isEnabled: true,
      );
  final transponder = await ref
      .read(transponderRepoProvider)
      .upsert(
        id: transponderId,
        satelliteId: satellite.id,
        frequencyMhz: 0,
        polarization: Polarization.horizontal,
        symbolRateKs: 0,
        fec: 'Auto',
        standard: BroadcastStandard.dvbS2,
        label: sourceName,
      );

  final safeName = channelName.trim().isEmpty ? sourceName : channelName.trim();
  await ref
      .read(channelRepoProvider)
      .upsert(
        id: channelId,
        name: safeName,
        transponderId: transponder.id,
        category: ChannelCategory.sports,
        streamUrl: uri.toString(),
        logoUrl: logoUrl,
        userAgent: _headerValue(headers, 'user-agent'),
      );
  await VipStreamHeaders.saveForChannel(channelId, headers);
  if (forceHls != null) {
    await LiveStreamPlaybackHints.saveForceHlsForChannel(
      channelId,
      forceHls: forceHls,
    );
  }
  ref.read(dataRevisionProvider.notifier).state++;

  if (!context.mounted) return;
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => isTv
          ? TvPlayerScreen(initialChannelId: channelId)
          : PhonePlayerScreen(initialChannelId: channelId),
    ),
  );
}

String? _headerValue(Map<String, String> headers, String wanted) {
  for (final entry in headers.entries) {
    if (entry.key.toLowerCase() == wanted) return entry.value;
  }
  return null;
}
