import 'package:flutter_test/flutter_test.dart';
import 'package:aram_tv/services/cinema/cinema_library_service.dart';

void main() {
  group('Cinema offline download URL policy', () {
    test('accepts direct progressive video files and ignores signed query strings', () {
      expect(
        CinemaLibraryService.supportsDirectMediaUrl(
          'https://cdn.example/movie.mp4?token=abc',
        ),
        isTrue,
      );
      expect(
        CinemaLibraryService.supportsDirectMediaUrl(
          'http://cdn.example/episode.webm',
        ),
        isTrue,
      );
      expect(
        CinemaLibraryService.supportsDirectMediaUrl(
          'https://cdn.example/video.mov',
        ),
        isTrue,
      );
    });

    test('does not treat playlists, pages, or unsafe schemes as a direct file', () {
      expect(
        CinemaLibraryService.supportsDirectMediaUrl(
          'https://cdn.example/master.m3u8',
        ),
        isFalse,
      );
      expect(
        CinemaLibraryService.supportsDirectMediaUrl(
          'https://cdn.example/manifest.mpd',
        ),
        isFalse,
      );
      expect(
        CinemaLibraryService.supportsDirectMediaUrl(
          'https://cdn.example/watch/page.html',
        ),
        isFalse,
      );
      expect(
        CinemaLibraryService.supportsDirectMediaUrl(
          'javascript:alert(1)',
        ),
        isFalse,
      );
    });
  });
}
