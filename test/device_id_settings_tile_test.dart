import 'package:aram_tv/presentation/widgets/device_id_settings_tile.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const platform = MethodChannel('aramtv/platform');

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(platform, null);
  });

  testWidgets('shows the exact native device ID from Settings', (tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(platform, (call) async {
          expect(call.method, 'getDeviceId');
          return '0123456789abcdef';
        });

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: DeviceIdSettingsTile())),
    );

    await tester.tap(find.text('معرّف الجهاز'));
    await tester.pumpAndSettle();

    expect(find.text('0123456789abcdef'), findsOneWidget);
    expect(find.text('نسخ المعرّف'), findsOneWidget);
  });

  testWidgets('shows an error for an invalid native device ID', (tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(platform, (call) async => 'invalid-id');

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: DeviceIdSettingsTile())),
    );

    await tester.tap(find.text('معرّف الجهاز'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('تعذّر قراءة معرّف الجهاز'), findsOneWidget);
  });
}
