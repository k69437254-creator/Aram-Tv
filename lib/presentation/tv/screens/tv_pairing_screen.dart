import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/models.dart';
import '../../../services/pairing/pairing_models.dart';
import '../../../services/pairing/tv_pairing_server.dart';
import '../../../state/pairing_providers.dart';
import '../../../state/providers.dart';
import '../player/tv_player_screen.dart';

class TvPairingScreen extends ConsumerStatefulWidget {
  const TvPairingScreen({super.key});

  @override
  ConsumerState<TvPairingScreen> createState() => _TvPairingScreenState();
}

class _TvPairingScreenState extends ConsumerState<TvPairingScreen> {
  String? _ip;
  int? _port;
  String? _code;
  int _connected = 0;
  String? _syncStatus;
  StreamSubscription<RemoteCommand>? _commandSubscription;

  @override
  void initState() {
    super.initState();
    _startServer();
  }

  Future<void> _startServer() async {
    final server = ref.read(tvPairingServerProvider);
    final info = await server.start();
    if (!mounted) return;
    setState(() {
      _ip = info.ip;
      _port = info.port;
      _code = info.code;
    });

    _commandSubscription = server.incomingCommands.listen((cmd) {
      unawaited(_handleRemoteCommand(server, cmd));
    });
  }

  Future<void> _handleRemoteCommand(
    TvPairingServer server,
    RemoteCommand cmd,
  ) async {
    if (cmd.type == RemoteCommandType.syncLibrary) {
      final rawLibrary = cmd.payload['library'];
      if (rawLibrary is Map) {
        final result = await ref
            .read(importExportProvider)
            .importFromJson(jsonEncode(Map<String, dynamic>.from(rawLibrary)));
        ref.read(dataRevisionProvider.notifier).state++;
        if (mounted) {
          setState(() {
            _syncStatus = result.hasErrors
                ? 'وصلت ${result.importedChannels} قناة، مع ${result.errors.length} ملاحظة في الاستيراد.'
                : 'تم استلام ${result.importedChannels} قناة من الهاتف.';
          });
        }
      }
    } else if (cmd.type == RemoteCommandType.openChannel) {
      final rawChannel = cmd.payload['channel'];
      if (rawChannel is Map) {
        final data = Map<String, dynamic>.from(rawChannel);
        final id = data['id'] as String?;
        final url = data['streamUrl'] as String? ?? '';
        final uri = Uri.tryParse(url);
        if (id != null &&
            uri != null &&
            (uri.isScheme('http') || uri.isScheme('https'))) {
          final categoryName = data['category'] as String? ?? 'general';
          final category = ChannelCategory.values.firstWhere(
            (value) => value.name.toLowerCase() == categoryName.toLowerCase(),
            orElse: () => ChannelCategory.general,
          );
          await ref
              .read(channelRepoProvider)
              .upsert(
                id: id,
                name: data['name'] as String? ?? id,
                transponderId:
                    data['transponderId'] as String? ?? 'tp_iptv_internet',
                category: category,
                streamUrl: url,
                logoUrl: data['logoUrl'] as String?,
                epgChannelId: data['epgChannelId'] as String?,
                userAgent: data['userAgent'] as String?,
                isFavorite: data['isFavorite'] as bool?,
                sortOrder: data['sortOrder'] as int?,
              );
          ref.read(dataRevisionProvider.notifier).state++;
        }
      }
      final channelId = cmd.payload['channelId'] as String?;
      if (channelId != null && mounted) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => TvPlayerScreen(initialChannelId: channelId),
          ),
        );
      }
    }
    if (mounted) setState(() => _connected = server.connectedCount);
  }

  @override
  void dispose() {
    _commandSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_ip == null) {
      return const Center(
        child: CircularProgressIndicator(color: AppColors.accentPrimary),
      );
    }

    final payload = PairingQrPayload(
      ip: _ip!,
      port: _port!,
      code: _code!,
      tvName: 'تلفاز Aram Tv',
    ).encode();

    return SafeArea(
      child: Center(
        child: GlassPanel(
          padding: const EdgeInsets.all(36),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'افتح تطبيق Aram Tv على هاتفك وامسح الرمز',
                style: TextStyle(fontSize: 20, color: AppColors.textPrimary),
              ),
              const SizedBox(height: 24),
              Container(
                padding: const EdgeInsets.all(16),
                color: Colors.white,
                child: QrImageView(
                  data: payload,
                  size: 220,
                  backgroundColor: Colors.white,
                ),
              ),
              const SizedBox(height: 24),
              const Text(
                'أو أدخل الكود يدوياً',
                style: TextStyle(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 8),
              Text(
                _code!.splitMapJoin('', onNonMatch: (c) => '$c '),
                style: AppTypography.tabularNumbers(
                  size: 36,
                  weight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                '$_ip:$_port',
                style: AppTypography.tabularNumbers(
                  size: 14,
                  color: AppColors.textMuted,
                ),
              ),
              if (_syncStatus != null) ...[
                const SizedBox(height: 10),
                Text(
                  _syncStatus!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
              const SizedBox(height: 24),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _connected > 0 ? Icons.check_circle : Icons.hourglass_top,
                    color: _connected > 0
                        ? AppColors.success
                        : AppColors.warning,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _connected > 0
                        ? 'متصل بـ $_connected هاتف'
                        : 'بانتظار اتصال الهاتف...',
                    style: const TextStyle(color: AppColors.textSecondary),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
