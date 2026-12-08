import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/models/models.dart';
import '../data/repositories/repositories.dart';

final satelliteRepoProvider = Provider((ref) => SatelliteRepository());
final transponderRepoProvider = Provider((ref) => TransponderRepository());
final channelRepoProvider = Provider((ref) => ChannelRepository());
final epgRepoProvider = Provider((ref) => EpgRepository());
final importExportProvider = Provider((ref) => ImportExportService());

/// رقم إصدار يُستخدم كمحفّز لإعادة بناء القوائم بعد أي تعديل في Hive
/// (إضافة/حذف/تعديل)، لأن Hive لا يوفر Stream تفاعلياً جاهزاً بدون طبقة
/// إضافية هنا.
final dataRevisionProvider = StateProvider<int>((ref) => 0);

final satellitesProvider = Provider<List<Satellite>>((ref) {
  ref.watch(dataRevisionProvider);
  return ref.watch(satelliteRepoProvider).getAll();
});

final enabledSatellitesProvider = Provider<List<Satellite>>((ref) {
  return ref.watch(satellitesProvider).where((s) => s.isEnabled).toList();
});

final transpondersForSatelliteProvider =
    Provider.family<List<Transponder>, String>((ref, satelliteId) {
  ref.watch(dataRevisionProvider);
  return ref.watch(transponderRepoProvider).getForSatellite(satelliteId);
});

final allChannelsProvider = Provider<List<Channel>>((ref) {
  ref.watch(dataRevisionProvider);
  return ref.watch(channelRepoProvider).getAll();
});

final channelsByCategoryProvider =
    Provider.family<List<Channel>, ChannelCategory>((ref, category) {
  return ref
      .watch(allChannelsProvider)
      .where((c) => c.category == category)
      .toList();
});

final favoriteChannelsProvider = Provider<List<Channel>>((ref) {
  return ref.watch(allChannelsProvider).where((c) => c.isFavorite).toList();
});

/// فلتر القمر الصناعي المختار حالياً في شاشة التصفح (null = كل الأقمار).
final selectedSatelliteFilterProvider = StateProvider<String?>((ref) => null);

final filteredChannelsProvider = Provider<List<Channel>>((ref) {
  final satId = ref.watch(selectedSatelliteFilterProvider);
  final all = ref.watch(allChannelsProvider);
  if (satId == null) return all;
  final tpIds = ref
      .watch(transponderRepoProvider)
      .getForSatellite(satId)
      .map((t) => t.id)
      .toSet();
  return all.where((c) => tpIds.contains(c.transponderId)).toList();
});

/// --- حالة المشغّل ---

enum AspectMode { fill, fit, ratio16x9, ratio4x3, zoom }

class PlayerState {
  const PlayerState({
    this.currentChannelId,
    this.isPlaying = false,
    this.isBuffering = false,
    this.aspectMode = AspectMode.fit,
    this.isMosaicMode = false,
    this.mosaicChannelIds = const [],
    this.resolutionLabel = '—',
    this.bitrateKbps = 0,
    this.selectedAudioTrack,
    this.subtitlesEnabled = false,
    this.sleepTimerEnd,
  });

  final String? currentChannelId;
  final bool isPlaying;
  final bool isBuffering;
  final AspectMode aspectMode;
  final bool isMosaicMode;
  final List<String> mosaicChannelIds;
  final String resolutionLabel;
  final int bitrateKbps;
  final String? selectedAudioTrack;
  final bool subtitlesEnabled;
  final DateTime? sleepTimerEnd;

  PlayerState copyWith({
    String? currentChannelId,
    bool? isPlaying,
    bool? isBuffering,
    AspectMode? aspectMode,
    bool? isMosaicMode,
    List<String>? mosaicChannelIds,
    String? resolutionLabel,
    int? bitrateKbps,
    String? selectedAudioTrack,
    bool? subtitlesEnabled,
    DateTime? sleepTimerEnd,
    bool clearSleepTimer = false,
  }) {
    return PlayerState(
      currentChannelId: currentChannelId ?? this.currentChannelId,
      isPlaying: isPlaying ?? this.isPlaying,
      isBuffering: isBuffering ?? this.isBuffering,
      aspectMode: aspectMode ?? this.aspectMode,
      isMosaicMode: isMosaicMode ?? this.isMosaicMode,
      mosaicChannelIds: mosaicChannelIds ?? this.mosaicChannelIds,
      resolutionLabel: resolutionLabel ?? this.resolutionLabel,
      bitrateKbps: bitrateKbps ?? this.bitrateKbps,
      selectedAudioTrack: selectedAudioTrack ?? this.selectedAudioTrack,
      subtitlesEnabled: subtitlesEnabled ?? this.subtitlesEnabled,
      sleepTimerEnd:
          clearSleepTimer ? null : (sleepTimerEnd ?? this.sleepTimerEnd),
    );
  }
}

class PlayerController extends StateNotifier<PlayerState> {
  PlayerController() : super(const PlayerState());

  void playChannel(String channelId) {
    state = state.copyWith(
      currentChannelId: channelId,
      isPlaying: true,
      isBuffering: true,
    );
  }

  void markBuffering(bool buffering) =>
      state = state.copyWith(isBuffering: buffering);

  void togglePlayPause() => state = state.copyWith(isPlaying: !state.isPlaying);

  void setAspect(AspectMode mode) => state = state.copyWith(aspectMode: mode);

  void setAudioTrack(String track) =>
      state = state.copyWith(selectedAudioTrack: track);

  void toggleSubtitles() =>
      state = state.copyWith(subtitlesEnabled: !state.subtitlesEnabled);

  void setSleepTimer(Duration d) =>
      state = state.copyWith(sleepTimerEnd: DateTime.now().add(d));

  void clearSleepTimer() => state = state.copyWith(clearSleepTimer: true);

  void updateTechInfo({required String resolution, required int bitrate}) {
    state = state.copyWith(resolutionLabel: resolution, bitrateKbps: bitrate);
  }

  /// وضع العرض المتعدد (Mosaic): يضيف/يزيل قناة من شبكة البث المتزامن.
  void toggleMosaicChannel(String channelId) {
    final list = List<String>.from(state.mosaicChannelIds);
    if (list.contains(channelId)) {
      list.remove(channelId);
    } else if (list.length < 4) {
      list.add(channelId);
    }
    state = state.copyWith(
      mosaicChannelIds: list,
      isMosaicMode: list.isNotEmpty,
    );
  }

  void exitMosaic() =>
      state = state.copyWith(isMosaicMode: false, mosaicChannelIds: []);
}

final playerControllerProvider =
    StateNotifierProvider<PlayerController, PlayerState>(
        (ref) => PlayerController());
