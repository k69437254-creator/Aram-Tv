import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/models.dart';
import '../../../data/repositories/repositories.dart';
import '../../../services/iptv/iptv_playlist_service.dart';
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
  final ChannelRepository _channelRepo = ChannelRepository();
  final SatelliteRepository _satelliteRepo = SatelliteRepository();
  final TransponderRepository _transponderRepo = TransponderRepository();

  static const String _internetSatelliteId = 'sat_iptv_internet';
  static const String _internetTransponderId = 'tp_iptv_internet';

  bool _busy = false;
  String? _activeSourceId;
  String? _message;
  bool _messageIsError = false;
  bool _autoRefreshStarted = false;

  static const String _lastSportsRefreshKey = 'iptv_sports_last_success_ms_v2';
  static const String _lastSportsAttemptKey = 'iptv_sports_last_attempt_ms_v2';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _autoRefreshSportsIfDue();
    });
  }

  Future<void> _autoRefreshSportsIfDue() async {
    if (_autoRefreshStarted || !mounted) return;
    _autoRefreshStarted = true;
    final settings = Hive.box<dynamic>('app_settings');
    final lastRefresh = settings.get(_lastSportsRefreshKey);
    final lastAttempt = settings.get(_lastSportsAttemptKey);
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final oneDayMs = const Duration(hours: 24).inMilliseconds;
    final oneHourMs = const Duration(hours: 1).inMilliseconds;
    if (lastRefresh is int && nowMs - lastRefresh < oneDayMs) return;
    if (lastAttempt is int && nowMs - lastAttempt < oneHourMs) return;

    // Failed downloads are retried after one hour; _lastSportsRefreshKey is
    // updated only after a successful import in _importRemote.
    await settings.put(_lastSportsAttemptKey, nowMs);
    if (!mounted) return;
    await _importRemote(IptvPlaylistService.sources.first, automatic: true);
  }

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
          GlassPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Row(
                  children: [
                    Icon(
                      Icons.file_download_outlined,
                      color: AppColors.accentPrimary,
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'استيراد من Free-Codecs أو ملف خارجي',
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'من صفحة Free-Codecs الرياضية، نزّل ملف M3U أو انسخ محتوى القائمة، ثم استخدم أحد الخيارين أدناه. القائمة يجب أن تحتوي على قنوات، لا ملف HLS خاصاً بمقطع فيديو واحد.',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _copyFreeCodecsUrl,
                  icon: const Icon(Icons.copy_rounded),
                  label: const Text('نسخ رابط قائمة Free-Codecs الرياضية'),
                ),
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: _busy ? null : _importPlaylistFile,
                  icon: const Icon(Icons.folder_open_rounded),
                  label: const Text('اختيار ملف M3U من الهاتف'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _pastePlaylistFromClipboard,
                  icon: const Icon(Icons.content_paste_rounded),
                  label: const Text('لصق محتوى قائمة M3U'),
                ),
              ],
            ),
          ),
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

  Future<void> _copyFreeCodecsUrl() async {
    await Clipboard.setData(
      const ClipboardData(text: IptvPlaylistService.freeCodecsSportsPageUrl),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('تم نسخ الرابط. افتحه في المتصفح ونزّل ملف M3U الرياضي.'),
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
      final summary = await _saveEntries(entries);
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

  Future<void> _importPlaylistFile() async {
    if (_busy) return;
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['m3u', 'm3u8', 'txt'],
        withData: true,
        allowMultiple: false,
      );
      if (picked == null || picked.files.isEmpty) return;
      final file = picked.files.single;
      final content = file.bytes != null
          ? utf8.decode(file.bytes!, allowMalformed: true)
          : (file.path != null ? await File(file.path!).readAsString() : null);
      if (content == null) {
        throw const FormatException('لم نتمكن من قراءة الملف المختار.');
      }
      await _importText(content, sourceLabel: file.name, sportsOnly: true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = 'تعذّر استيراد الملف.\n${_friendlyError(error)}';
        _messageIsError = true;
      });
    }
  }

  Future<void> _pastePlaylistFromClipboard() async {
    if (_busy) return;
    try {
      final data = await Clipboard.getData('text/plain');
      final content = data?.text;
      if (content == null || content.trim().isEmpty) {
        throw const FormatException('الحافظة فارغة. انسخ محتوى ملف M3U أولاً.');
      }
      await _importText(
        content,
        sourceLabel: 'قائمة M3U من الحافظة',
        sportsOnly: true,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = 'تعذّر لصق القائمة.\n${_friendlyError(error)}';
        _messageIsError = true;
      });
    }
  }

  Future<void> _importText(
    String content, {
    required String sourceLabel,
    required bool sportsOnly,
  }) async {
    setState(() {
      _busy = true;
      _activeSourceId = 'local';
      _message = null;
      _messageIsError = false;
    });
    try {
      final entries = IptvPlaylistService.parsePlaylist(
        content,
        sportsOnly: sportsOnly,
      );
      if (entries.isEmpty) {
        throw const FormatException(
          'لم نعثر على قنوات في الملف. تأكد أنك استوردت قائمة M3U كاملة وليست رابط صفحة ويب.',
        );
      }
      final summary = await _saveEntries(entries);
      ref.read(dataRevisionProvider.notifier).state++;
      ref.read(selectedSatelliteFilterProvider.notifier).state = null;
      await _syncPairedTvIfConnected();
      if (!mounted) return;
      setState(() {
        _message = _formatSummary(sourceLabel, entries.length, summary);
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = 'تعذّر تحليل القائمة.\n${_friendlyError(error)}';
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

  Future<_ImportSummary> _saveEntries(List<IptvChannelEntry> entries) async {
    final satellite = await _satelliteRepo.upsert(
      id: _internetSatelliteId,
      name: 'قنوات الإنترنت (IPTV)',
      orbitalPosition: 0,
      isEnabled: true,
    );
    final transponder = await _transponderRepo.upsert(
      id: _internetTransponderId,
      satelliteId: satellite.id,
      frequencyMhz: 0,
      polarization: Polarization.horizontal,
      symbolRateKs: 0,
      fec: 'IPTV',
      standard: BroadcastStandard.dvbS2,
      label: 'بث عبر الإنترنت — ليس تردداً فضائياً',
    );

    // Only records already in the Internet group are updated in place.
    // A matching URL under another group is kept intact, and a separate IPTV
    // record is created so the imported channel is visible in the Internet list.
    final existingInternetByUrl = <String, Channel>{};
    for (final channel in _channelRepo.getAll()) {
      if (channel.transponderId == transponder.id) {
        existingInternetByUrl[_urlKey(channel.streamUrl)] = channel;
      }
    }

    var added = 0;
    var updated = 0;

    for (final entry in entries) {
      final key = _urlKey(entry.streamUrl);
      final existing = existingInternetByUrl[key];
      var id =
          existing?.id ?? IptvPlaylistService.stableChannelId(entry.streamUrl);

      if (existing == null) {
        var conflict = _channelRepo.getById(id);
        var suffix = 2;
        // Never overwrite a channel attached to another group merely because its URL matches.
        while (conflict != null) {
          id =
              '${IptvPlaylistService.stableChannelId(entry.streamUrl)}_$suffix';
          conflict = _channelRepo.getById(id);
          suffix++;
        }
      }

      await _channelRepo.upsert(
        id: id,
        name: entry.name,
        transponderId: transponder.id,
        category: ChannelCategory.sports,
        streamUrl: entry.streamUrl,
        logoUrl: entry.logoUrl ?? existing?.logoUrl,
        epgChannelId: entry.tvgId ?? existing?.epgChannelId,
        parentalPin: existing?.parentalPin,
        userAgent: entry.userAgent ?? existing?.userAgent,
      );
      if (existing == null) {
        added++;
      } else {
        updated++;
      }
      final saved = _channelRepo.getById(id);
      if (saved != null) existingInternetByUrl[key] = saved;
    }

    return _ImportSummary(added: added, updated: updated);
  }

  String _formatSummary(String source, int parsed, _ImportSummary summary) {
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

class _ImportSummary {
  const _ImportSummary({required this.added, required this.updated});

  final int added;
  final int updated;
}
