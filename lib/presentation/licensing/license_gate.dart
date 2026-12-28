import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/firebase_runtime.dart';
import '../../services/iptv/iptv_auto_import_service.dart';
import '../../services/licensing/offline_license_service.dart';
import '../../services/licensing/license_revocation_service.dart';
import '../../state/providers.dart';

class LicenseGate extends ConsumerStatefulWidget {
  const LicenseGate({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<LicenseGate> createState() => _LicenseGateState();
}

class _LicenseGateState extends ConsumerState<LicenseGate>
    with WidgetsBindingObserver {
  final OfflineLicenseService _service = OfflineLicenseService();
  final OfflineLicenseRevocationService _revocationService =
      OfflineLicenseRevocationService();
  final TextEditingController _codeController = TextEditingController();

  String? _deviceId;
  String? _deviceError;
  String? _message;
  OfflineLicenseValidation? _validation;
  Timer? _expiryTimer;
  bool _loading = true;
  bool _activating = false;
  bool _authorizedServicesStarted = false;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_restoreLicense());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _expiryTimer?.cancel();
    _codeController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_checking) {
      unawaited(_restoreLicense(showLoading: false));
    }
  }

  Future<void> _restoreLicense({bool showLoading = true}) async {
    if (_checking) return;
    _checking = true;
    if (showLoading && mounted) setState(() => _loading = true);
    try {
      final id = _deviceId ?? await _service.readDeviceId();
      var result = await _service.loadStored(id);
      result = await _applyRevocation(result, id);
      if (!mounted) return;
      setState(() {
        _deviceId = id;
        _deviceError = null;
        _validation = result;
        _loading = false;
        if (!result.isAllowed) _message = result.message;
      });
      if (result.isAllowed) {
        _startAuthorizedServices();
        _scheduleExpiry(result);
      } else {
        _expiryTimer?.cancel();
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _deviceError = 'تعذّر قراءة معرّف الجهاز: $error';
        _loading = false;
        _validation = null;
      });
    } finally {
      _checking = false;
    }
  }

  Future<void> _activate() async {
    final id = _deviceId;
    final token = _codeController.text.trim();
    if (id == null || token.isEmpty || _activating) return;

    setState(() {
      _activating = true;
      _message = null;
    });
    var result = await _service.activate(token, id);
    result = await _applyRevocation(result, id);
    if (!mounted) return;
    setState(() {
      _activating = false;
      _validation = result;
      _message = result.message;
    });
    if (result.isAllowed) {
      _codeController.clear();
      _startAuthorizedServices();
      _scheduleExpiry(result);
    }
  }

  Future<OfflineLicenseValidation> _applyRevocation(
    OfflineLicenseValidation validation,
    String deviceId,
  ) async {
    if (!validation.isAllowed) return validation;
    try {
      final check = await _revocationService.checkDevice(deviceId);
      if (check.status == LicenseRevocationStatus.revoked) {
        return const OfflineLicenseValidation(
          state: OfflineLicenseState.revoked,
          message: 'تم إيقاف هذا الترخيص. يرجى التواصل مع إدارة Aram TV.',
        );
      }
    } catch (_) {
      // Preserve a valid local license if the revocation service is unavailable.
    }
    return validation;
  }

  void _startAuthorizedServices() {
    if (_authorizedServicesStarted) return;
    _authorizedServicesStarted = true;
    unawaited(FirebaseRuntime.initialize());
    unawaited(
      IptvAutoImportService.refreshIfDue(
        onImportCompleted: () {
          if (!mounted) return;
          ref.read(dataRevisionProvider.notifier).state++;
        },
      ),
    );
  }

  void _scheduleExpiry(OfflineLicenseValidation result) {
    _expiryTimer?.cancel();
    final expiresAt = result.expiresAtEpochSeconds;
    if (expiresAt == null) return;
    final remaining =
        expiresAt - DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    if (remaining <= 0) {
      unawaited(_restoreLicense(showLoading: false));
      return;
    }
    _expiryTimer = Timer(Duration(seconds: remaining), () {
      unawaited(_restoreLicense(showLoading: false));
    });
  }

  Future<void> _copyDeviceId() async {
    final id = _deviceId;
    if (id == null) return;
    await Clipboard.setData(ClipboardData(text: id));
    if (!mounted) return;
    setState(
      () =>
          _message = 'تم نسخ معرّف الجهاز. أرسله إلى البائع لإصدار كود خاص بك.',
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        backgroundColor: Color(0xFF06080D),
        body: Center(
          child: CircularProgressIndicator(color: Color(0xFF2FD3C7)),
        ),
      );
    }

    if (_validation?.isAllowed == true) return widget.child;

    return Scaffold(
      backgroundColor: const Color(0xFF06080D),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: const Color(0xFF101722),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: const Color(0xFF263443)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(
                      Icons.verified_user_rounded,
                      size: 54,
                      color: Color(0xFF2FD3C7),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'تفعيل Aram TV',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 25,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'هذا الجهاز يحتاج إلى كود تفعيل قبل استخدام التطبيق.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white70, height: 1.5),
                    ),
                    const SizedBox(height: 24),
                    const Text(
                      'معرّف جهازك',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        color: Color(0xFF2FD3C7),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF080D14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: SelectableText(
                              _deviceId ?? 'غير متاح',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.5,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'نسخ معرّف الجهاز',
                            onPressed: _deviceId == null ? null : _copyDeviceId,
                            icon: const Icon(
                              Icons.copy_rounded,
                              color: Color(0xFF2FD3C7),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'أرسل هذا المعرّف إلى البائع للحصول على كود تجريبي أو دائم.',
                      textAlign: TextAlign.right,
                      style: TextStyle(color: Colors.white54, fontSize: 12),
                    ),
                    const SizedBox(height: 22),
                    TextField(
                      controller: _codeController,
                      minLines: 1,
                      maxLines: 1,
                      textAlign: TextAlign.center,
                      textDirection: TextDirection.ltr,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.done,
                      autocorrect: false,
                      enableSuggestions: false,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        letterSpacing: 2,
                      ),
                      decoration: InputDecoration(
                        labelText: 'كود التفعيل',
                        hintText: 'أدخل 8 أرقام أو الصق الكود القديم',
                        labelStyle: const TextStyle(color: Colors.white70),
                        hintStyle: const TextStyle(color: Colors.white38),
                        filled: true,
                        fillColor: const Color(0xFF080D14),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(
                            color: Color(0xFF304252),
                          ),
                        ),
                      ),
                      onSubmitted: (_) => _activate(),
                    ),
                    const SizedBox(height: 14),
                    ElevatedButton.icon(
                      onPressed: _activating || _deviceId == null
                          ? null
                          : _activate,
                      icon: _activating
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.lock_open_rounded),
                      label: Text(
                        _activating ? 'جارٍ التحقق…' : 'تفعيل التطبيق',
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF2FD3C7),
                        foregroundColor: const Color(0xFF061014),
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        textStyle: const TextStyle(fontWeight: FontWeight.w800),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                    if (_message != null || _deviceError != null) ...[
                      const SizedBox(height: 14),
                      Text(
                        _deviceError ?? _message!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Color(0xFFFFC078),
                          height: 1.5,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextButton.icon(
                      onPressed: _deviceError == null
                          ? null
                          : () => _restoreLicense(),
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('إعادة المحاولة'),
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white70,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'يعمل نظام التفعيل دون اتصال بالإنترنت.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white38, fontSize: 11),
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
}
