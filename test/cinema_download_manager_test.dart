import 'dart:io';

import 'package:aram_tv/services/cinema/cinema_library_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('download status parsing', () {
    test('maps Android DownloadManager status codes', () {
      expect(parseCinemaDownloadStatus(1), CinemaDownloadStatus.pending);
      expect(parseCinemaDownloadStatus(2), CinemaDownloadStatus.running);
      expect(parseCinemaDownloadStatus(4), CinemaDownloadStatus.paused);
      expect(parseCinemaDownloadStatus(8), CinemaDownloadStatus.successful);
      expect(parseCinemaDownloadStatus(16), CinemaDownloadStatus.failed);
    });

    test('maps stored status names and legacy records', () {
      expect(
        parseCinemaDownloadStatus('running'),
        CinemaDownloadStatus.running,
      );
      expect(
        parseCinemaDownloadStatus('cancelled'),
        CinemaDownloadStatus.cancelled,
      );
      expect(parseCinemaDownloadStatus(null), CinemaDownloadStatus.successful);
      expect(CinemaDownloadStatus.running.isActive, isTrue);
      expect(CinemaDownloadStatus.successful.isTerminal, isTrue);
      expect(CinemaDownloadStatus.paused.labelAr, contains('سيستأنف'));
    });
  });

  group('download formatting', () {
    test('formats bytes across units', () {
      expect(formatCinemaBytes(512), '512 B');
      expect(formatCinemaBytes(2048), '2.0 KB');
      expect(formatCinemaBytes(5 * 1024 * 1024), '5.0 MB');
      expect(formatCinemaBytes(2 * 1024 * 1024 * 1024), '2.00 GB');
    });

    test('speed tracker smooths samples and ignores resets', () {
      final tracker = CinemaDownloadSpeedTracker();
      final start = DateTime(2026, 12, 19, 12);
      expect(tracker.add(0, now: start), 0);
      final speed = tracker.add(
        1024 * 1024,
        now: start.add(const Duration(seconds: 1)),
      );
      expect(speed, closeTo(1024 * 1024, 1));
      expect(formatCinemaSpeed(speed), '1.0 MB/ث');
      expect(
        tracker.add(10, now: start.add(const Duration(seconds: 2))),
        speed,
      );
      expect(formatCinemaSpeed(0), '');
    });
  });

  group('downloadable urls', () {
    test('accepts direct files and HLS, rejects pages and DASH', () {
      expect(
        CinemaLibraryService.supportsDirectMediaUrl(
          'https://cdn.example.com/movie.mp4?token=abc',
        ),
        isTrue,
      );
      expect(
        CinemaLibraryService.supportsHlsUrl(
          'https://cdn.example.com/live/index.m3u8',
        ),
        isTrue,
      );
      expect(
        CinemaLibraryService.isDownloadableMediaUrl(
          'https://example.com/watch/123',
        ),
        isFalse,
      );
      expect(
        CinemaLibraryService.isDownloadableMediaUrl(
          'https://cdn.example.com/manifest.mpd',
        ),
        isFalse,
      );
    });
  });

  group('clean display title', () {
    test('strips type prefixes, translation suffixes and years', () {
      expect(
        cleanCinemaDisplayTitle('مسلسل The Rings of Power'),
        'The Rings of Power',
      );
      expect(cleanCinemaDisplayTitle('فيلم I Play Rocky 2026'), 'I Play Rocky');
      expect(cleanCinemaDisplayTitle('برنامج Million Dollar مترجم'),
          'Million Dollar');
      expect(cleanCinemaDisplayTitle('Tokyo Revengers'), 'Tokyo Revengers');
    });
  });

  group('background download contracts', () {
    test('native side uses system DownloadManager with notifications', () {
      final kotlin = File(
        'android/app/src/main/kotlin/com/aramtv/app/CinemaDownloadManager.kt',
      ).readAsStringSync();
      final main = File(
        'android/app/src/main/kotlin/com/aramtv/app/MainActivity.kt',
      ).readAsStringSync();
      expect(kotlin, contains('DownloadManager.Request'));
      expect(kotlin, contains('VISIBILITY_VISIBLE_NOTIFY_COMPLETED'));
      expect(kotlin, contains('manager.remove(id)'));
      expect(kotlin, contains('addRequestHeader'));
      expect(main, contains('"aramtv/downloads"'));
      expect(main, contains('CinemaDownloadManager'));
    });

    test('details downloads through playback extraction paths with cancel',
        () {
      final details = File(
        'lib/presentation/cinema/cinema_details_screen.dart',
      ).readAsStringSync();
      expect(details, contains('_resolveSources(details, episode, title)'));
      expect(
        details,
        contains('CinemaLibraryService.downloadDirectMediaInBackground'),
      );
      expect(details, contains('إلغاء التنزيل'));
      expect(details, contains('activeDownloadForWork'));
      expect(details, contains('GoldenBackground'));
      expect(details, contains('GoldenPill'));
    });

    test('library screens are golden and compatibility note is removed', () {
      final screens = File(
        'lib/presentation/cinema/cinema_library_screens.dart',
      ).readAsStringSync();
      expect(screens, contains('GoldenBackground'));
      expect(screens, contains('refreshDownloads'));
      expect(screens, contains('cancelDownload'));
      expect(screens, isNot(contains('تنبيه التوافق')));
    });

    test('service reconciles and cancels through the channel', () {
      final service = File(
        'lib/services/cinema/cinema_library_service.dart',
      ).readAsStringSync();
      expect(service, contains("MethodChannel(\n    'aramtv/downloads'"));
      expect(service, contains('refreshDownloads'));
      expect(service, contains('cancelDownload'));
      expect(service, contains('_downloadHls'));
      expect(service, contains('await _downloads.put(id, record)'));
    });
  });
}
