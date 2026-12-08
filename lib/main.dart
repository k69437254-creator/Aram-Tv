import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/platform/device_profile.dart';
import 'data/local/app_database.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  var startupStage = 'تهيئة قاعدة البيانات المحلية';

  try {
    await AppDatabase.initialize();

    startupStage = 'اكتشاف نوع الجهاز';
    final deviceProfile = await DeviceProfile.detect();

    runApp(ProviderScope(child: AramTvApp(deviceProfile: deviceProfile)));
  } catch (error, stackTrace) {
    debugPrint('ARAM_TV_STARTUP_FAILURE: $startupStage');
    debugPrint('ARAM_TV_STARTUP_ERROR: $error');
    debugPrintStack(stackTrace: stackTrace);

    runApp(
      _StartupFailureApp(
        stage: startupStage,
        error: error,
        stackTrace: stackTrace,
      ),
    );
  }
}

class _StartupFailureApp extends StatelessWidget {
  const _StartupFailureApp({
    required this.stage,
    required this.error,
    required this.stackTrace,
  });

  final String stage;
  final Object error;
  final StackTrace stackTrace;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: const Color(0xFF10131A),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.error_outline,
                  color: Colors.orangeAccent,
                  size: 42,
                ),
                const SizedBox(height: 16),
                const Text(
                  'تعذر بدء Aram TV',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 23,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'مرحلة الفشل: $stage',
                  style: const TextStyle(
                    color: Colors.orangeAccent,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'لم يتم حذف القنوات أو إعادة ضبط قاعدة البيانات. '
                  'تفاصيل الخطأ أدناه لتحديد الإصلاح المطلوب:',
                  style: TextStyle(color: Colors.white70, fontSize: 14),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1B202B),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: SingleChildScrollView(
                      child: SelectableText(
                        '$error\n\n$stackTrace',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
