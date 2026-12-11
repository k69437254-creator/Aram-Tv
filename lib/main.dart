import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/platform/device_profile.dart';
import 'data/local/app_database.dart';
import 'services/firebase_runtime.dart';
import 'services/iptv/iptv_auto_import_service.dart';
import 'state/providers.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  FlutterError.onError = (details) {
    debugPrint('ARAM_TV_FRAMEWORK_ERROR: ${details.exceptionAsString()}');
    debugPrintStack(stackTrace: details.stack);
    FlutterError.presentError(details);
  };

  ui.PlatformDispatcher.instance.onError = (error, stackTrace) {
    debugPrint('ARAM_TV_ASYNC_ERROR: $error');
    debugPrintStack(stackTrace: stackTrace);
    return true;
  };

  ErrorWidget.builder = (details) {
    final message = details.exceptionAsString();
    debugPrint('ARAM_TV_WIDGET_BUILD_ERROR: $message');
    debugPrintStack(stackTrace: details.stack);
    return _VisibleWidgetError(message: message, stackTrace: details.stack);
  };

  runApp(const ProviderScope(child: _StartupGate()));
}

class _StartupGate extends ConsumerStatefulWidget {
  const _StartupGate();

  @override
  ConsumerState<_StartupGate> createState() => _StartupGateState();
}

class _StartupGateState extends ConsumerState<_StartupGate> {
  String _stage = 'تهيئة قاعدة البيانات المحلية';
  DeviceProfile? _deviceProfile;
  Object? _startupError;
  StackTrace? _startupStackTrace;

  @override
  void initState() {
    super.initState();
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    try {
      await AppDatabase.initialize();
      // Cloud services are best-effort and deliberately do not gate the
      // local-first startup path (Hive, phones, and Android TV).
      unawaited(FirebaseRuntime.initialize());
      unawaited(IptvAutoImportService.refreshIfDue(onImportCompleted: () {
        if (!mounted) return;
        ref.read(dataRevisionProvider.notifier).state++;
      }));

      _stage = 'اكتشاف نوع الجهاز';
      final deviceProfile = await DeviceProfile.detect();

      if (!mounted) return;
      setState(() => _deviceProfile = deviceProfile);
    } catch (error, stackTrace) {
      debugPrint('ARAM_TV_STARTUP_FAILURE: $_stage');
      debugPrint('ARAM_TV_STARTUP_ERROR: $error');
      debugPrintStack(stackTrace: stackTrace);

      if (!mounted) return;
      setState(() {
        _startupError = error;
        _startupStackTrace = stackTrace;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = _deviceProfile;
    if (profile != null) {
      return AramTvApp(deviceProfile: profile);
    }

    final error = _startupError;
    if (error != null) {
      return _StartupStatusApp(
        title: 'تعذر بدء Aram TV',
        message: 'مرحلة الفشل: $_stage\n\n$error\n\n$_startupStackTrace',
        isFailure: true,
      );
    }

    return _StartupStatusApp(
      title: 'جاري تشغيل Aram TV',
      message: '$_stage…',
      isFailure: false,
    );
  }
}

class _StartupStatusApp extends StatelessWidget {
  const _StartupStatusApp({
    required this.title,
    required this.message,
    required this.isFailure,
  });

  final String title;
  final String message;
  final bool isFailure;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: const Color(0xFF06080D),
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isFailure ? Icons.error_outline : Icons.live_tv_rounded,
                    color: isFailure
                        ? Colors.orangeAccent
                        : const Color(0xFF2FD3C7),
                    size: 48,
                  ),
                  const SizedBox(height: 18),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (!isFailure) ...[
                    const CircularProgressIndicator(
                      color: Color(0xFF2FD3C7),
                    ),
                    const SizedBox(height: 14),
                  ],
                  Flexible(
                    child: SingleChildScrollView(
                      child: SelectableText(
                        message,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 13,
                          height: 1.5,
                        ),
                      ),
                    ),
                  ),
                  if (isFailure) ...[
                    const SizedBox(height: 16),
                    const Text(
                      'لم يتم حذف القنوات أو إعادة ضبط قاعدة البيانات.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white54, fontSize: 12),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _VisibleWidgetError extends StatelessWidget {
  const _VisibleWidgetError({required this.message, required this.stackTrace});

  final String message;
  final StackTrace? stackTrace;

  @override
  Widget build(BuildContext context) {
    final diagnostic = stackTrace == null
        ? ''
        : stackTrace.toString().split('\n').take(12).join('\n');
    final displayText = diagnostic.isEmpty
        ? 'حدث خطأ أثناء بناء واجهة Aram TV:\n\n$message'
        : 'حدث خطأ أثناء بناء واجهة Aram TV:\n\n$message\n\nتفاصيل تقنية:\n$diagnostic';
    return Directionality(
      textDirection: TextDirection.rtl,
      child: ColoredBox(
        color: const Color(0xFF180B0B),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: SingleChildScrollView(
              child: SelectableText(
                displayText,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  height: 1.5,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
