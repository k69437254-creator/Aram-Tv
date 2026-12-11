import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../core/theme/app_theme.dart';
import '../../../services/discovery/lan_discovery.dart';
import '../../../services/pairing/pairing_models.dart';
import '../../../state/pairing_providers.dart';
import '../../../state/providers.dart';

class PhonePairingScreen extends ConsumerStatefulWidget {
  const PhonePairingScreen({super.key});

  @override
  ConsumerState<PhonePairingScreen> createState() => _PhonePairingScreenState();
}

class _PhonePairingScreenState extends ConsumerState<PhonePairingScreen> {
  bool _scanning = false;
  bool _discovering = false;
  List<DiscoveredTv> _discovered = [];
  final _ipCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  StreamSubscription<PairingConnectionState>? _connectionSubscription;

  @override
  void initState() {
    super.initState();
    _connectionSubscription = ref
        .read(phonePairingClientProvider)
        .connectionState
        .listen((s) {
          if (!mounted) return;
          ref.read(pairingConnectionStateProvider.notifier).state = s;
          if (s == PairingConnectionState.connected) {
            _syncLibrary(showFeedback: false);
          }
        });
  }

  @override
  void dispose() {
    _connectionSubscription?.cancel();
    _ipCtrl.dispose();
    _codeCtrl.dispose();
    super.dispose();
  }

  void _syncLibrary({bool showFeedback = true}) {
    final library = ref.read(importExportProvider).exportAll();
    ref.read(phonePairingClientProvider).sendLibrarySync(library);
    if (showFeedback && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('أُرسل طلب مزامنة مكتبة القنوات إلى التلفاز.'),
        ),
      );
    }
  }

  Future<void> _runDiscovery() async {
    setState(() => _discovering = true);
    final results = await LanDiscoveryService().discoverTvs();
    if (mounted)
      setState(() {
        _discovered = results;
        _discovering = false;
      });
  }

  Future<void> _connect(String ip, int port, String code) async {
    await ref
        .read(phonePairingClientProvider)
        .connect(ip: ip, port: port, code: code);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(pairingConnectionStateProvider);
    final connected = state == PairingConnectionState.connected;
    final media = MediaQuery.of(context);
    final scaleFactor = (media.textScaler.scale(16) / 16)
        .clamp(0.9, 1.15)
        .toDouble();

    return MediaQuery(
      data: media.copyWith(textScaler: TextScaler.linear(scaleFactor)),
      child: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'الربط بالتلفاز',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 14),
              GlassPanel(
                child: Row(
                  children: [
                    Icon(
                      connected
                          ? Icons.check_circle
                          : Icons.radio_button_unchecked,
                      color: connected
                          ? AppColors.success
                          : AppColors.textMuted,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        connected ? 'متصل بالتلفاز بنجاح' : _statusLabel(state),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (connected) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () => _syncLibrary(),
                  icon: const Icon(Icons.sync_rounded),
                  label: const Text('مزامنة مكتبة القنوات مع التلفاز'),
                ),
              ],
              const SizedBox(height: 16),
              if (_scanning)
                AspectRatio(
                  aspectRatio: 1,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: MobileScanner(
                      onDetect: (capture) {
                        final barcode = capture.barcodes.firstOrNull;
                        final raw = barcode?.rawValue;
                        if (raw == null) return;
                        final payload = PairingQrPayload.tryDecode(raw);
                        if (payload != null) {
                          setState(() => _scanning = false);
                          _connect(payload.ip, payload.port, payload.code);
                        }
                      },
                    ),
                  ),
                )
              else
                FilledButton.icon(
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text(
                    'مسح رمز QR من شاشة التلفاز',
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                  onPressed: () => setState(() => _scanning = true),
                ),
              const SizedBox(height: 18),
              const Text(
                'أو الاكتشاف التلقائي على الشبكة',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                icon: _discovering
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.wifi_find),
                label: Text(
                  _discovering
                      ? 'جارِ البحث...'
                      : 'بحث عن أجهزة تلفاز على شبكتي',
                ),
                onPressed: _discovering ? null : _runDiscovery,
              ),
              for (final tv in _discovered)
                Card(
                  color: AppColors.backgroundElevated,
                  margin: const EdgeInsets.only(top: 8),
                  child: ListTile(
                    leading: const Icon(
                      Icons.tv,
                      color: AppColors.accentPrimary,
                    ),
                    title: Text(
                      tv.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 14,
                      ),
                    ),
                    subtitle: Text(
                      '${tv.ip}:${tv.port}',
                      style: AppTypography.tabularNumbers(size: 11),
                    ),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: () => _showCodeEntryFor(tv),
                  ),
                ),
              const SizedBox(height: 18),
              const Text(
                'أو إدخال يدوي',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _ipCtrl,
                style: const TextStyle(fontSize: 14),
                decoration: const InputDecoration(
                  labelText: 'عنوان IP الخاص بالتلفاز',
                  labelStyle: TextStyle(fontSize: 13),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _codeCtrl,
                keyboardType: TextInputType.number,
                maxLength: 6,
                style: const TextStyle(fontSize: 14),
                decoration: const InputDecoration(
                  labelText: 'كود الاقتران (6 أرقام)',
                  labelStyle: TextStyle(fontSize: 13),
                ),
              ),
              FilledButton(
                onPressed: () {
                  final ip = _ipCtrl.text.trim();
                  final code = _codeCtrl.text.trim();
                  if (ip.isEmpty || code.length != 6) return;
                  _connect(ip, 41820, code);
                },
                child: const Text(
                  'اتصال',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showCodeEntryFor(DiscoveredTv tv) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.backgroundPanel,
        title: Text('أدخل كود الاقتران المعروض على ${tv.name}'),
        content: TextField(
          controller: _codeCtrl,
          keyboardType: TextInputType.number,
          maxLength: 6,
          decoration: const InputDecoration(labelText: 'كود الاقتران'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              _connect(tv.ip, tv.port, _codeCtrl.text.trim());
            },
            child: const Text('اتصال'),
          ),
        ],
      ),
    );
  }

  String _statusLabel(PairingConnectionState s) {
    switch (s) {
      case PairingConnectionState.connecting:
        return 'جارِ الاتصال...';
      case PairingConnectionState.rejected:
        return 'الكود غير صحيح — حاول مجدداً';
      case PairingConnectionState.error:
        return 'تعذّر الاتصال بالشبكة';
      default:
        return 'غير مرتبط بأي تلفاز حالياً';
    }
  }
}

extension on List<Barcode> {
  Barcode? get firstOrNull => isEmpty ? null : first;
}
