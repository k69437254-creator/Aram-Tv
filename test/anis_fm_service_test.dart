import 'package:flutter_test/flutter_test.dart';
import 'package:aram_tv/services/commentary/anis_fm_service.dart';

String makePlaylist({
  String host = 'radio.anisfm.vip',
  String scheme = 'http',
  String token = 'TEST_ONLY',
  int firstTrack = 1,
}) {
  return List.generate(5, (index) {
    final number = index + firstTrack;
    return '#EXTINF:-1,Anis Sport $number\n'
        '$scheme://$host/live/pn/$number?token=$token';
  }).join('\n');
}

void main() {
  group('AnisFmService.parsePlaylist', () {
    test('parses the five supported sports tracks in order', () {
      final tracks = AnisFmService.parsePlaylist(makePlaylist());

      expect(tracks, hasLength(5));
      for (var i = 0; i < 5; i++) {
        expect(tracks[i].number, i + 1);
        expect(tracks[i].name, 'Anis Sport ${i + 1}');
        expect(tracks[i].id, 'anis_sport_${i + 1}');
      }
    });

    test('rejects an untrusted host', () {
      expect(
        () =>
            AnisFmService.parsePlaylist(makePlaylist(host: 'example.invalid')),
        throwsFormatException,
      );
    });

    test('rejects unsupported URL schemes', () {
      expect(
        () => AnisFmService.parsePlaylist(makePlaylist(scheme: 'ftp')),
        throwsFormatException,
      );
    });

    test('rejects URLs without a token', () {
      final content = List.generate(5, (index) {
        final number = index + 1;
        return '#EXTINF:-1,Anis Sport $number\n'
            'https://radio.anisfm.vip/live/pn/$number';
      }).join('\n');

      expect(() => AnisFmService.parsePlaylist(content), throwsFormatException);
    });

    test('rejects incomplete playlists', () {
      expect(
        () => AnisFmService.parsePlaylist(
          makePlaylist().split('\n').take(4).join('\n'),
        ),
        throwsFormatException,
      );
    });

    test('accepts URLs allowed by the release build validator', () {
      final withFragment = makePlaylist().replaceAll(
        '?token=TEST_ONLY',
        '?token=TEST_ONLY#client-fragment',
      );
      expect(AnisFmService.parsePlaylist(withFragment), hasLength(5));

      final withUserInfo =
          makePlaylist(host: 'build-user:build-pass@radio.anisfm.vip');
      expect(AnisFmService.parsePlaylist(withUserInfo), hasLength(5));
    });

    test('does not expose stream URLs through track toString', () {
      final tracks = AnisFmService.parsePlaylist(makePlaylist());

      expect(tracks.first.toString(), isNot(contains('TEST_ONLY')));
      expect(tracks.first.toString(), isNot(contains('http://')));
    });

    test('rejects empty and oversized input', () {
      expect(() => AnisFmService.parsePlaylist(''), throwsFormatException);
      expect(
        () => AnisFmService.parsePlaylist('x' * 1048577),
        throwsFormatException,
      );
    });
  });
}
