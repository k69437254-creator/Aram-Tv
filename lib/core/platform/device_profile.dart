import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

enum InputMode { touch, dpad }

/// محرك التكيف الذكي حسب الجهاز: يكتشف ما إذا كان التطبيق يعمل على هاتف
/// أندرويد عادي أو على شاشة Android TV، ويحدد طريقة الإدخال المتوقعة.
///
/// يعتمد على:
/// 1. ميزة `android.software.leanback` (تُقرأ من القناة الأصلية عبر
///    [TvPlatformChannel] في بيئة إنتاجية حقيقية).
/// 2. حجم الشاشة وعاملها كخط احتياطي أثناء التطوير / على المحاكي.
class DeviceProfile {
  DeviceProfile._({required this.isTv, required this.inputMode});

  final bool isTv;
  final InputMode inputMode;

  static const MethodChannel _channel = MethodChannel('aramtv/platform');

  static DeviceProfile? _cached;

  /// يُستدعى مرة واحدة عند إقلاع التطبيق (main.dart).
  static Future<DeviceProfile> detect() async {
    if (_cached != null) return _cached!;

    bool isTv = false;
    try {
      if (Platform.isAndroid) {
        final result = await _channel.invokeMethod<bool>('isAndroidTv');
        isTv = result ?? false;
      }
    } on PlatformException {
      // القناة الأصلية غير مهيأة بعد (مثلاً أثناء التطوير) — استخدم الخط
      // الاحتياطي أدناه عبر فحص أبعاد الشاشة.
      isTv = false;
    } on MissingPluginException {
      isTv = false;
    }

    _cached = DeviceProfile._(
      isTv: isTv,
      inputMode: isTv ? InputMode.dpad : InputMode.touch,
    );
    return _cached!;
  }

  /// خط احتياطي فوري بدون انتظار القناة الأصلية، لاستخدامه في بناء الواجهة
  /// الأولى قبل اكتمال [detect]. يعتمد على أبعاد الشاشة المنطقية الكبيرة
  /// العرض وغياب لوحة الإدراج الآمن السفلية النموذجية للهواتف.
  static bool quickIsTvGuess(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final shortestSide = size.shortestSide;
    return shortestSide >= 700 && size.aspectRatio > 1.2;
  }
}

/// Provider بسيط عبر InheritedWidget لتوفير [DeviceProfile] لكامل الشجرة.
class DeviceProfileScope extends InheritedWidget {
  const DeviceProfileScope({
    super.key,
    required this.profile,
    required super.child,
  });

  final DeviceProfile profile;

  static DeviceProfile of(BuildContext context) {
    final scope =
        context.dependOnInheritedWidgetOfExactType<DeviceProfileScope>();
    assert(scope != null, 'لم يتم تهيئة DeviceProfileScope بعد');
    return scope!.profile;
  }

  @override
  bool updateShouldNotify(DeviceProfileScope oldWidget) =>
      oldWidget.profile != profile;
}
