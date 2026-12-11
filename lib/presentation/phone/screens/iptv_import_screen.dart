import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../../core/theme/app_theme.dart';
import '../../../services/iptv/iptv_playlist_service.dart';
import '../../../services/iptv/iptv_channel_importer.dart';
import '../../../services/pairing/pairing_models.dart';
import '../../../state/pairing_providers.dart';
import '../../../state/providers.dart';

/// Imports live sports channel playlists into the existing local channel DB.
class IptvImportScreen extends ConsumerStatefulWidget {
  const IptvImportScreen({super.key});

  @override
  ConsumerState<IptvImportScreen> createState() => _IptvImportScreenState();
}

class _IptvImportScreenState extends ConsumerState<IptvImportScreen> {
  final IptvPlaylistService _playlistService = IptvPlaylistService();
  final IptvChannelLibraryImporter _importer = IptvChannelLibraryImporter();

  static const String _internetTransponderId = 'tp_iptv_internet';

  bool _busy = false;
  String? _activeSourceId;
  String? _message;
  bool _messageIsError = false;

  static const String _lastSportsRefreshKey = 'iptv_sports_last_success_ms_v2';
  @override
  Widget build(BuildContext context) {
    final channels = ref.watch(allChannelsProvider);
    final savedInternetChannels = channels
        .where((channel) => channel.transponderId == _internetTransponderId)
        .length;

    return Scaffold(
      backgroundColor: AppColors.backgroundDeep,
      appBar: AppBar(
        backgroundColor: AppColors.backgroundDeep,
        title: const Text('قنوات الإنترنت الرياضية'),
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
                        'أضف قنوات رياضية حقيقية إلى مكتبتك',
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
                  'يجلب التطبيق قائمة M3U عبر الإنترنت، ويستخرج أسماء القنوات والشعارات وروابط البث، ثم يحفظها على الجهاز. لا تحتاج إلى طبق أو رسيفر؛ تشغيل الفيديو يحتاج اتصال إنترنت.',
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
                        'قنوات الإنترنت المحفوظة حالياً: $savedInternetChannels',
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          const Text(
            'مصادر مباشرة',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          for (final source in IptvPlaylistService.sources) ...[
            _sourceCard(source),
            const SizedBox(height: 10),
          ],
          if (_busy) ...[
            const SizedBox(height: 18),
            const Center(
              child: Column(
                children: [
                  CircularProgressIndicator(color: AppColors.accentPrimary),
                  SizedBox(height: 10),
                  Text(
                    'جارٍ جلب القائمة وتحليلها وحفظ القنوات…',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                ],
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
            'ملاحظة: وجود القناة في القائمة لا يعني أن بثها متاح دائماً؛ قد تتغير الروابط أو يتوقف الخادم أو يمنع البث في بعض المناطق. أعد تحديث المصدر أو جرّب قناة أخرى إذا تعذر التشغيل.',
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

  Widget _sourceCard(IptvPlaylistSource source) {
    final isActive = _busy && _activeSourceId == source.id;
    return GlassPanel(
      borderColor: AppColors.skyHairline,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            source.title,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            source.description,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 10),
          SelectableText(
            source.url,
            style: const TextStyle(color: AppColors.textMuted, fontSize: 10),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _busy ? null : () => _importRemote(source),
              icon: isActive
                  ? const SizedBox(
                      width: 17,
                      height: 17,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.sync_rounded),
              label: Text(isActive ? 'جارٍ التحديث…' : 'تحديث هذه القائمة'),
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
      // The local import has already succeeded; a disconnected TV must not
      // turn a successful local import into an apparent import failure.
    }
  }

  Future<void> _importRemote(
    IptvPlaylistSource source, {
    bool automatic = false,
  }) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _activeSourceId = source.id;
      _message = null;
      _messageIsError = false;
    });

    try {
      final content = await _playlistService.download(source);
      final entries = IptvPlaylistService.parsePlaylist(
        content,
        sportsOnly: source.sportsOnly,
      );
      if (entries.isEmpty) {
        throw const FormatException(
          'لم نعثر على قنوات رياضية قابلة للاستيراد في هذه القائمة.',
        );
      }
      final summary = await _importer.saveEntries(entries);
      ref.read(dataRevisionProvider.notifier).state++;
      ref.read(selectedSatelliteFilterProvider.notifier).state = null;
      await _syncPairedTvIfConnected();
      if (source.id == IptvPlaylistService.sources.first.id) {
        await Hive.box<dynamic>('app_settings')
            .put(_lastSportsRefreshKey, DateTime.now().millisecondsSinceEpoch);
      }
      if (!mounted) return;
      setState(() {
        final prefix = automatic ? 'تم التحديث التلقائي اليومي.\n' : '';
        _message =
            prefix + _formatSummary(source.title, entries.length, summary);
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = 'تعذّر تحديث ${source.title}.\n${_friendlyError(error)}';
        _messageIsError = true;
      });
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _activeSourceId = null;
        });
      }
    }
  }

  String _formatSummary(String source, int parsed, IptvImportSummary summary) {
    return 'اكتمل استيراد "$source".\n'
        'القنوات التي جرى تحليلها: $parsed\n'
        'أُضيفت إلى قائمة الإنترنت: ${summary.added}  •  حُدّثت: ${summary.updated}\n'
        'القنوات الموجودة في أقسام أخرى بقيت دون نقل أو حذف، وأضيفت نسخة إلى قائمة الإنترنت عند الحاجة.\n'
        'افتح الرئيسية؛ ستظهر قائمة الإنترنت تلقائياً.';
  }

  String _urlKey(String url) =>
      Uri.tryParse(url.trim())?.toString() ?? url.trim();

  String _friendlyError(Object error) {
    if (error is TimeoutException) {
      return 'انتهت مهلة الاتصال. تحقق من الإنترنت وحاول مرة أخرى.';
    }
    if (error is SocketException) {
      return 'لا يوجد اتصال بالخادم. تحقق من الإنترنت وحاول مرة أخرى.';
    }
    if (error is HttpException) return error.message;
    if (error is FormatException) return error.message;
    return error.toString();
  }
}
