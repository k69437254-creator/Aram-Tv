import 'package:flutter/services.dart';
import 'package:hive/hive.dart';

import '../models/models.dart';

class BeinPlaylistImporter {
  BeinPlaylistImporter._();

  static const playlists = [
    ('2_5262754415701438627.m3u', 'قائمة رياضية 1', 'list_1'),
    ('2_5262754415701438629.m3u', 'قائمة رياضية 2', 'list_2'),
    ('2_5271932352791096157.m3u', 'قائمة رياضية 3', 'list_3'),
    ('2_5271932352791096158.m3u', 'قائمة رياضية 4', 'list_4'),
    ('2_5271932352791096159.m3u', 'قائمة رياضية 5', 'list_5'),
    ('2_5271932352791096160.m3u', 'قائمة رياضية 6', 'list_6'),
    ('2_5271932352791096485.m3u', 'قائمة رياضية 7', 'list_7'),
    ('FC SPORTS.m3u', 'FC SPORTS', 'fc_sports'),
    ('FLAT SPORT.m3u', 'FLAT SPORT', 'flat_sport'),
  ];

  static Future<int> importAll() async {
    final box = Hive.box<Channel>('channels');
    var added = 0;

    for (var p = 0; p < playlists.length; p++) {
      final item = playlists[p];
      final text = await rootBundle.loadString(
        'assets/playlists/bein/${item.$1}',
      );
      final entries = _parse(text);

      for (var i = 0; i < entries.length; i++) {
        final id = 'beinpl_${item.$3}_$i';
        if (box.containsKey(id)) continue;

        await box.put(
          id,
          Channel(
            id: id,
            name: entries[i].$1,
            transponderId: 'tp_bein_playlist_${item.$3}',
            category: ChannelCategory.sports,
            streamUrl: entries[i].$2,
            sortOrder: 100000 + p * 10000 + i,
          ),
        );
        added++;
      }
    }
    return added;
  }

  static List<(String, String)> _parse(String source) {
    final lines = source
        .replaceFirst('\uFEFF', '')
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .split('\n');

    final result = <(String, String)>[];
    String? name;
    var pending = false;

    for (final raw in lines) {
      final line = raw.trim();
      if (line.isEmpty) continue;

      if (line.toUpperCase().startsWith('#EXTINF:')) {
        final comma = line.indexOf(',');
        name = comma < 0 ? '' : line.substring(comma + 1).trim();
        pending = true;
        if (name!.toLowerCase().contains('telegram') ||
            name!.toLowerCase().contains('t.me/') ||
            name!.toLowerCase().contains('subscribe')) {
          pending = false;
          name = null;
        }
        continue;
      }
      if (line.startsWith('#')) continue;

      if (!pending) continue;

      final uri = Uri.tryParse(line);
      if (uri == null ||
          (uri.scheme != 'http' && uri.scheme != 'https') ||
          uri.host.isEmpty) {
        continue;
      }

      final channelName = name != null && name!.isNotEmpty
          ? name!
          : 'قناة ${result.length + 1}';

      result.add((channelName, line));
      name = null;
      pending = false;
    }
    return result;
  }
}
