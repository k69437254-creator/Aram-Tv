import 'package:flutter_test/flutter_test.dart';
import 'package:aram_tv/services/commentary/fox_fm_service.dart';

void main() {
  group('FoxFmService.tracks', () {
    test('contains all 33 source entries from the supplied FoX FM files', () {
      expect(FoxFmService.tracks, hasLength(33));
      expect(FoxFmService.tracks.map((track) => track.id).toSet(), hasLength(33));
      expect(FoxFmService.tracks.map((track) => track.url).toSet(), hasLength(33));
    });

    test('uses the supplied HTTPS vulpfm.cc endpoints', () {
      for (final track in FoxFmService.tracks) {
        final uri = Uri.parse(track.url);
        expect(uri.scheme, 'https');
        expect(uri.host, 'vulpfm.cc');
      }
    });

    test('every displayed group has at least one station', () {
      expect(FoxFmService.groups, hasLength(10));
      for (final group in FoxFmService.groups) {
        expect(FoxFmService.tracks.any((track) => track.group == group), isTrue,
            reason: 'Missing FoX FM stations for group $group');
      }
    });

    test('keeps the expected numbers in each group', () {
      expect(FoxFmService.tracks.where((t) => t.group == 'Live'), hasLength(4));
      expect(FoxFmService.tracks.where((t) => t.group == 'FoX FM'), hasLength(9));
      expect(FoxFmService.tracks.where((t) => t.group == 'StarzPlay'), hasLength(2));
      expect(FoxFmService.tracks.where((t) => t.group == 'Shasha'), hasLength(2));
      expect(FoxFmService.tracks.where((t) => t.group == 'Thmanyah'), hasLength(3));
      expect(FoxFmService.tracks.where((t) => t.group == 'Shahid'), hasLength(2));
      expect(FoxFmService.tracks.where((t) => t.group == 'Alkass'), hasLength(4));
      expect(FoxFmService.tracks.where((t) => t.group == 'Xtra'), hasLength(3));
      expect(FoxFmService.tracks.where((t) => t.group == 'English'), hasLength(2));
      expect(FoxFmService.tracks.where((t) => t.group == 'French'), hasLength(2));
    });
  });
}
