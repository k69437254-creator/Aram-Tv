import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'app.dart';
import 'core/platform/device_profile.dart';
import 'data/local/app_database.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await AppDatabase.initialize();
  final deviceProfile = await DeviceProfile.detect();

  runApp(
    ProviderScope(
      child: AramTvApp(deviceProfile: deviceProfile),
    ),
  );
}
