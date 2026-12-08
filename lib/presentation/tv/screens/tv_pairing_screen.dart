import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../../core/theme/app_theme.dart';
import '../../../services/pairing/pairing_models.dart';
import '../../../state/pairing_providers.dart';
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

  @override
  void initState() {
    super.initState();
    _startServer();
  }

  Future<void> _startServer() async {
    final server = ref.read(tvPairingServerProvider);
    final info = await server.start();
    setState(() {
      _ip = info.ip;
      _port = info.port;
      _code = info.code;
    });

    server.incomingCommands.listen((cmd) {
      if (cmd.type == RemoteCommandType.openChannel) {
        final channelId = cmd.payload['channelId'] as String?;
        if (channelId != null && mounted) {
          Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => TvPlayerScreen(initialChannelId: channelId),
          ));
        }
      }
      setState(() => _connected = server.connectedCount);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_ip == null) {
      return const Center(child: CircularProgressIndicator(color: AppColors.accentPrimary));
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
              const Text('افتح تطبيق Aram Tv على هاتفك وامسح الرمز',
                  style: TextStyle(fontSize: 20, color: AppColors.textPrimary)),
              const SizedBox(height: 24),
              Container(
                padding: const EdgeInsets.all(16),
                color: Colors.white,
                child: QrImageView(data: payload, size: 220, backgroundColor: Colors.white),
              ),
              const SizedBox(height: 24),
              const Text('أو أدخل الكود يدوياً', style: TextStyle(color: AppColors.textSecondary)),
              const SizedBox(height: 8),
              Text(
                _code!.splitMapJoin('', onNonMatch: (c) => '$c '),
                style: AppTypography.tabularNumbers(size: 36, weight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              Text('$_ip:$_port', style: AppTypography.tabularNumbers(size: 14, color: AppColors.textMuted)),
              const SizedBox(height: 24),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _connected > 0 ? Icons.check_circle : Icons.hourglass_top,
                    color: _connected > 0 ? AppColors.success : AppColors.warning,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _connected > 0 ? 'متصل بـ $_connected هاتف' : 'بانتظار اتصال الهاتف...',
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
