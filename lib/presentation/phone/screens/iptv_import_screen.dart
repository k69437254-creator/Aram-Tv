import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../../core/theme/app_theme.dart';
import '../../../services/iptv/iptv_playlist_service.dart';
import '../../../services/iptv/iptv_channel_importer.dart';
import '../../../services/pairing/pairing_models.dart';
import '../../../state/pairing_providers.dart';
import '../../../state/providers.dart';

/// Updates the channel library without displaying internal playlist details.
class IptvImportScreen extends ConsumerStatefulWidget {
  const IptvImportScreen({super.key});

  @override
  ConsumerState<IptvImportScreen> createState() => _IptvImportScreenState();
}

class _IptvImportScreenState extends ConsumerState<IptvImportScreen> {
  final IptvPlaylistService _playlistService = IptvPlaylistService();
  final IptvChannelLibraryImporter _importer = IptvChannelLibraryImporter();

  static const String _internetTransponderId = 'tp_iptv_internet';
  static const String _lastSportsRefreshKey = 'iptv_sports_last_success_ms_v2';

  bool _busy = false;
  String? _message;
  bool _messageIsError = false;

  @override
  Widget build(BuildContext context) {
    final channels = ref.watch(allChannelsProvider);
    final savedChannels = channels
        .where((channel) => channel.transponderId == _internetTransponderId)
        .length;

    return Scaffold(
      backgroundColor: AppColors.backgroundDeep,
      appBar: AppBar(
        backgroundColor: AppColors.backgroundDeep,
        title: const Text('تحديث مكتبة القنوات'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          GlassPanel(
            borderColor: AppColors.accentPrimary,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(
                      Icons.live_tv_rounded,
                      color: AppColors.accentPrimary,
                      size: 28,
                    ),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'تحديث القنوات وإضافتها إلى مكتبتك',
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'يحدّث التطبيق القنوات المتاحة تلقائياً ويحفظ النتائج على جهازك. قد يحتاج تشغيل بعض القنوات إلى اتصال إنترنت.',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    height: 1.5,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Icon(
                      Icons.check_circle_outline,
                      color: AppColors.success,
                      size: 18,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        'القنوات الإضافية المحفوظة: $savedChannels',
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _refreshAllSources,
                    icon: _busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.sync_rounded),
                    label: Text(
                      _busy ? 'جارٍ تحديث المكتبة...' : 'تحديث مكتبة القنوات',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_busy) ...[
            const SizedBox(height: 18),
            const Center(
              child: Text(
                'جارٍ فحص القنوات وحفظ المتاح منها...',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
              ),
            ),
          ],
          if (_message != null) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: (_messageIsError ? AppColors.danger : AppColors.success)
                    .withOpacity(0.10),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color:
                      (_messageIsError ? AppColors.danger : AppColors.success)
                          .withOpacity(0.45),
                ),
              ),
              child: Text(
                _message!,
                style: TextStyle(
                  color: _messageIsError
                      ? AppColors.danger
                      : AppColors.textPrimary,
                  height: 1.5,
                  fontSize: 13,
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          const Text(
            'قد تتغير إتاحة بعض القنوات مع الوقت. عند تعذر التشغيل، حدّث المكتبة أو جرّب قناة أخرى.',
            style: TextStyle(
              color: AppColors.textMuted,
              fontSize: 11,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _syncPairedTvIfConnected() async {
    if (ref.read(pairingConnectionStateProvider) !=
        PairingConnectionState.connected) {
      return;
    }
    try {
      ref
          .read(phonePairingClientProvider)
          .sendLibrarySync(ref.read(importExportProvider).exportAll());
    } catch (_) {
      // Local refresh remains successful even if the TV is temporarily offline.
    }
  }

  Future<void> _refreshAllSources() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
      _messageIsError = false;
    });

    var completed = 0;
    var failed = 0;
    var parsedChannels = 0;
    var addedChannels = 0;
    var updatedChannels = 0;

    try {
      for (final source in IptvPlaylistService.sources) {
        try {
          final content = await _playlistService.download(source);
          final entries = IptvPlaylistService.parsePlaylist(
            content,
            sportsOnly: source.sportsOnly,
          );
          if (entries.isEmpty) {
            failed++;
            continue;
          }
          final summary = await _importer.saveEntries(entries);
          completed++;
          parsedChannels += entries.length;
          addedChannels += summary.added;
          updatedChannels += summary.updated;
        } catch (_) {
          // Never render exceptions: they can contain internal request URLs.
          failed++;
        }
      }

      if (completed > 0) {
        ref.read(dataRevisionProvider.notifier).state++;
        ref.read(selectedSatelliteFilterProvider.notifier).state = null;
        await _syncPairedTvIfConnected();
        try {
          await Hive.box<dynamic>(
            'app_settings',
          ).put(_lastSportsRefreshKey, DateTime.now().millisecondsSinceEpoch);
        } catch (_) {
          // The refreshed channel data is already stored locally.
        }
      }

      if (!mounted) return;
      setState(() {
        if (completed == 0) {
          _message =
              'تعذّر تحديث المكتبة حالياً. تحقق من الاتصال وحاول مجدداً.';
          _messageIsError = true;
        } else {
          final partial = failed > 0 ? '\nتعذّر تحديث بعض القنوات.' : '';
          _message =
              'اكتمل تحديث المكتبة.\n'
              'القنوات التي تمت مراجعتها: $parsedChannels\n'
              'أُضيفت: $addedChannels  •  حُدّثت: $updatedChannels$partial';
          _messageIsError = false;
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _message = 'تعذّر تحديث المكتبة حالياً. تحقق من الاتصال وحاول مجدداً.';
        _messageIsError = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
