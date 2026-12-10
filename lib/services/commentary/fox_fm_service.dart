/// FoX FM external audio tracks supplied in the user's FoXFM M3U/CFG files.
/// URLs are kept as supplied; this model does not imply that every endpoint is online.
class FoxFmTrack {
  const FoxFmTrack({
    required this.id,
    required this.name,
    required this.url,
    required this.group,
  });

  final String id;
  final String name;
  final String url;
  final String group;

  @override
  String toString() => 'FoxFmTrack($id, $name)';
}

class FoxFmService {
  FoxFmService._();

  static const List<String> groups = <String>[
    'Live',
    'FoX FM',
    'StarzPlay',
    'Shasha',
    'Thmanyah',
    'Shahid',
    'Alkass',
    'Xtra',
    'English',
    'French',
  ];

  static const List<FoxFmTrack> tracks = <FoxFmTrack>[
    FoxFmTrack(id: 'fox_live_1', name: 'FoX FM Live 1', url: 'https://vulpfm.cc/live1', group: 'Live'),
    FoxFmTrack(id: 'fox_live_2', name: 'FoX FM Live 2', url: 'https://vulpfm.cc/live2', group: 'Live'),
    FoxFmTrack(id: 'fox_live_3', name: 'FoX FM Live 3', url: 'https://vulpfm.cc/live3', group: 'Live'),
    FoxFmTrack(id: 'fox_live_4', name: 'FoX FM Live 4', url: 'https://vulpfm.cc/live4', group: 'Live'),
    FoxFmTrack(id: 'fox_fm_1', name: 'FoX FM 1', url: 'https://vulpfm.cc/1', group: 'FoX FM'),
    FoxFmTrack(id: 'fox_fm_2', name: 'FoX FM 2', url: 'https://vulpfm.cc/2', group: 'FoX FM'),
    FoxFmTrack(id: 'fox_fm_3', name: 'FoX FM 3', url: 'https://vulpfm.cc/3', group: 'FoX FM'),
    FoxFmTrack(id: 'fox_fm_4', name: 'FoX FM 4', url: 'https://vulpfm.cc/4', group: 'FoX FM'),
    FoxFmTrack(id: 'fox_fm_5', name: 'FoX FM 5', url: 'https://vulpfm.cc/5', group: 'FoX FM'),
    FoxFmTrack(id: 'fox_fm_6', name: 'FoX FM 6', url: 'https://vulpfm.cc/6', group: 'FoX FM'),
    FoxFmTrack(id: 'fox_fm_7', name: 'FoX FM 7', url: 'https://vulpfm.cc/7', group: 'FoX FM'),
    FoxFmTrack(id: 'fox_fm_8', name: 'FoX FM 8', url: 'https://vulpfm.cc/8', group: 'FoX FM'),
    FoxFmTrack(id: 'fox_fm_9', name: 'FoX FM 9', url: 'https://vulpfm.cc/9', group: 'FoX FM'),
    FoxFmTrack(id: 'fox_starzplay_1', name: 'StarzPlay 1', url: 'https://vulpfm.cc/starzplay1', group: 'StarzPlay'),
    FoxFmTrack(id: 'fox_starzplay_2', name: 'StarzPlay 2', url: 'https://vulpfm.cc/starzplay2', group: 'StarzPlay'),
    FoxFmTrack(id: 'fox_shasha_1', name: 'Shasha 1', url: 'https://vulpfm.cc/shasha1', group: 'Shasha'),
    FoxFmTrack(id: 'fox_shasha_2', name: 'Shasha 2', url: 'https://vulpfm.cc/shasha2', group: 'Shasha'),
    FoxFmTrack(id: 'fox_thmanyah_1', name: 'Thmanyah 1', url: 'https://vulpfm.cc/thmanyah1', group: 'Thmanyah'),
    FoxFmTrack(id: 'fox_thmanyah_2', name: 'Thmanyah 2', url: 'https://vulpfm.cc/thmanyah2', group: 'Thmanyah'),
    FoxFmTrack(id: 'fox_thmanyah_3', name: 'Thmanyah 3', url: 'https://vulpfm.cc/thmanyah3', group: 'Thmanyah'),
    FoxFmTrack(id: 'fox_shahid_1', name: 'Shahid 1', url: 'https://vulpfm.cc/shahid1', group: 'Shahid'),
    FoxFmTrack(id: 'fox_shahid_2', name: 'Shahid 2', url: 'https://vulpfm.cc/shahid2', group: 'Shahid'),
    FoxFmTrack(id: 'fox_alkass_5', name: 'Alkass 5', url: 'https://vulpfm.cc/alkass5', group: 'Alkass'),
    FoxFmTrack(id: 'fox_alkass_6', name: 'Alkass 6', url: 'https://vulpfm.cc/alkass6', group: 'Alkass'),
    FoxFmTrack(id: 'fox_alkass_7', name: 'Alkass 7', url: 'https://vulpfm.cc/alkass7', group: 'Alkass'),
    FoxFmTrack(id: 'fox_alkass_8', name: 'Alkass 8', url: 'https://vulpfm.cc/alkass8', group: 'Alkass'),
    FoxFmTrack(id: 'fox_xtra_1', name: 'Xtra 1', url: 'https://vulpfm.cc/xtra1', group: 'Xtra'),
    FoxFmTrack(id: 'fox_xtra_2', name: 'Xtra 2', url: 'https://vulpfm.cc/xtra2', group: 'Xtra'),
    FoxFmTrack(id: 'fox_xtra_3', name: 'Xtra 3', url: 'https://vulpfm.cc/xtra3', group: 'Xtra'),
    FoxFmTrack(id: 'fox_english_1', name: 'English 1', url: 'https://vulpfm.cc/en1', group: 'English'),
    FoxFmTrack(id: 'fox_english_2', name: 'English 2', url: 'https://vulpfm.cc/en2', group: 'English'),
    FoxFmTrack(id: 'fox_french_1', name: 'French 1', url: 'https://vulpfm.cc/fr1', group: 'French'),
    FoxFmTrack(id: 'fox_french_2', name: 'French 2', url: 'https://vulpfm.cc/fr2', group: 'French'),
  ];
}
