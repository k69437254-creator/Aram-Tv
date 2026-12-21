import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/golden_design.dart';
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
    _connectionSubscription =
        ref.read(phonePairingClientProvider).connectionState.listen((s) {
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
    final scaleFactor =
        (media.textScaler.scale(16) / 16).clamp(0.9, 1.15).toDouble();

    // Scaffold/Material ضروريان هنا: بدونهما يسري أسلوب النص
    // الافتراضي الأصفر المسطّر على كل نص خارج الأزرار والحقول.
    return Scaffold(
      backgroundColor: Golden.bg,
      body: DefaultTextStyle.merge(
        // الخط العربي نفسه من ثيم التطبيق (IBM Plex Sans Arabic)؛
        // نلغي التسطير فقط ونثبّت لون النص الذهبي.
        style: const TextStyle(
          decoration: TextDecoration.none,
          color: Golden.text,
        ),
        child: MediaQuery(
          data: media.copyWith(textScaler: TextScaler.linear(scaleFactor)),
          child: GoldenBackground(
            child: SafeArea(
              bottom: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const GoldenHeader(
                      icon: Icons.cast_connected_rounded,
                      title: 'الربط بالتلفاز',
                      subtitle: 'اقتران الهاتف بالتلفاز ومزامنة مكتبة القنوات',
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: Golden.card(radius: 20),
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
                              connected
                                  ? 'متصل بالتلفاز بنجاح'
                                  : _statusLabel(state),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Golden.text,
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
                        style: _goldOutlineStyle(),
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
                                _connect(
                                    payload.ip, payload.port, payload.code);
                              }
                            },
                          ),
                        ),
                      )
                    else
                      FilledButton.icon(
                        style: _goldFilledStyle(),
                        icon: const Icon(Icons.qr_code_scanner),
                        label: const Text(
                          'مسح رمز QR من شاشة التلفاز',
                          maxLines: 2,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w600),
                        ),
                        onPressed: () => setState(() => _scanning = true),
                      ),
                    const SizedBox(height: 18),
                    const Text(
                      'أو الاكتشاف التلقائي على الشبكة',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Golden.goldLight,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      style: _goldOutlineStyle(),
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
                        color: Golden.panel,
                        margin: const EdgeInsets.only(top: 8),
                        child: ListTile(
                          leading: const Icon(
                            Icons.tv,
                            color: Golden.gold,
                          ),
                          title: Text(
                            tv.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Golden.text,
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
                        color: Golden.goldLight,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _ipCtrl,
                      style: const TextStyle(fontSize: 14, color: Golden.text),
                      decoration: _goldInput('عنوان IP الخاص بالتلفاز'),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _codeCtrl,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      style: const TextStyle(fontSize: 14, color: Golden.text),
                      decoration: _goldInput('كود الاقتران (6 أرقام)'),
                    ),
                    FilledButton(
                      style: _goldFilledStyle(),
                      onPressed: () {
                        final ip = _ipCtrl.text.trim();
                        final code = _codeCtrl.text.trim();
                        if (ip.isEmpty || code.length != 6) return;
                        _connect(ip, 41820, code);
                      },
                      child: const Text(
                        'اتصال',
                        style: TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  ButtonStyle _goldFilledStyle() => FilledButton.styleFrom(
        backgroundColor: Golden.gold,
        foregroundColor: const Color(0xFF2A1D08),
        padding: const EdgeInsets.symmetric(vertical: 16),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
        ),
        elevation: 6,
        shadowColor: Golden.goldDeep.withOpacity(0.45),
      );

  ButtonStyle _goldOutlineStyle() => OutlinedButton.styleFrom(
        foregroundColor: Golden.goldLight,
        backgroundColor: Golden.panel.withOpacity(0.72),
        padding: const EdgeInsets.symmetric(vertical: 15),
        side: BorderSide(color: Golden.goldDeep.withOpacity(0.75)),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
        ),
      );

  InputDecoration _goldInput(String label) => InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(fontSize: 13, color: Golden.muted),
        filled: true,
        fillColor: Golden.panel.withOpacity(0.78),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: Golden.goldDeep.withOpacity(0.45)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: Golden.gold, width: 1.4),
        ),
      );

  void _showCodeEntryFor(DiscoveredTv tv) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Golden.panel,
        title: Text(
          'أدخل كود الاقتران المعروض على ${tv.name}',
          style: const TextStyle(
            color: Golden.text,
            decoration: TextDecoration.none,
          ),
        ),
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
