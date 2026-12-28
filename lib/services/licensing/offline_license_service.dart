import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart' as package_crypto;

import 'package:cryptography/cryptography.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';

enum OfflineLicenseState {
  missing,
  activePermanent,
  activeTrial,
  expired,
  invalid,
  wrongDevice,
  clockRollback,
  revoked,
}

class OfflineLicenseValidation {
  const OfflineLicenseValidation({
    required this.state,
    required this.message,
    this.expiresAtEpochSeconds,
  });

  final OfflineLicenseState state;
  final String message;
  final int? expiresAtEpochSeconds;

  bool get isAllowed =>
      state == OfflineLicenseState.activePermanent ||
      state == OfflineLicenseState.activeTrial;

  bool get isTrial =>
      state == OfflineLicenseState.activeTrial ||
      (state == OfflineLicenseState.expired && expiresAtEpochSeconds != null);

  DateTime? get expiresAt => expiresAtEpochSeconds == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(
          expiresAtEpochSeconds! * 1000,
          isUtc: true,
        );
}

/// Offline Ed25519 licence verification. Only the public key is shipped in
/// the APK; the matching private key is kept in the owner's local admin tool.
class OfflineLicenseService {
  OfflineLicenseService({
    List<int>? publicKeyBytes,
    List<int>? shortCodeSecretBytes,
    DateTime Function()? clock,
  }) : _publicKeyBytes = publicKeyBytes ?? base64Decode(_publicKeyBase64),
       _shortCodeSecretBytes = shortCodeSecretBytes ?? _buildShortCodeSecret(),
       _clock = clock ?? DateTime.now;

  static const String _publicKeyBase64 =
      '+1zxnybHoN5bDZUyUdEbSugaoVpMflQ+Q6MVxzpsihc=';
  static const String _licenseStorageKey = 'aram_offline_license_v1';
  static const String _lastSeenStorageKey = 'aram_offline_license_last_seen';
  static const int maxTrialSeconds = 2 * 60 * 60;
  static const int _clockRollbackToleranceSeconds = 120;
  static const MethodChannel _platform = MethodChannel('aramtv/platform');

  final List<int> _publicKeyBytes;
  final List<int> _shortCodeSecretBytes;
  final DateTime Function() _clock;
  final Ed25519 _algorithm = Ed25519();

  static List<int> _buildShortCodeSecret() {
    const encoded = String.fromEnvironment('ARAM_LICENSE_SHORT_SECRET');
    if (encoded.isEmpty) return const <int>[];
    try {
      return base64Decode(encoded);
    } catch (_) {
      return const <int>[];
    }
  }

  Future<String> readDeviceId() async {
    final value = await _platform.invokeMethod<String>('getDeviceId');
    final id = value?.trim().toLowerCase() ?? '';
    if (id.isEmpty || !RegExp(r'^[0-9a-f]{8,64}$').hasMatch(id)) {
      throw StateError('تعذّر قراءة معرّف هذا الجهاز من Android.');
    }
    return id;
  }

  Future<OfflineLicenseValidation> loadStored(String deviceId) async {
    final box = Hive.box<dynamic>('app_settings');
    final token = box.get(_licenseStorageKey);
    if (token is! String || token.trim().isEmpty) {
      return const OfflineLicenseValidation(
        state: OfflineLicenseState.missing,
        message: 'أدخل كود التفعيل لفتح التطبيق.',
      );
    }

    final result = await validateToken(token, deviceId);
    if (!result.isTrial) return result;

    final now = _nowSeconds();
    final lastSeen = box.get(_lastSeenStorageKey);
    if (lastSeen is int && now + _clockRollbackToleranceSeconds < lastSeen) {
      return OfflineLicenseValidation(
        state: OfflineLicenseState.clockRollback,
        message: 'تم اكتشاف تغيير كبير في ساعة الجهاز. اضبط التاريخ والوقت تلقائياً ثم أعد فتح التطبيق.',
        expiresAtEpochSeconds: result.expiresAtEpochSeconds,
      );
    }

    // Also record the clock when an expired trial code is entered/loaded.
    // This stops a simple forward-then-backward clock change on this install.
    await box.put(
      _lastSeenStorageKey,
      max(now, lastSeen is int ? lastSeen : 0),
    );
    return result;
  }

  Future<OfflineLicenseValidation> activate(
    String token,
    String deviceId,
  ) async {
    final result = await validateToken(token, deviceId);
    final box = Hive.box<dynamic>('app_settings');
    if (result.isTrial) {
      final now = _nowSeconds();
      final lastSeen = box.get(_lastSeenStorageKey);
      if (lastSeen is int && now + _clockRollbackToleranceSeconds < lastSeen) {
        return OfflineLicenseValidation(
          state: OfflineLicenseState.clockRollback,
          message: 'تم اكتشاف تغيير كبير في ساعة الجهاز. اضبط التاريخ والوقت تلقائياً ثم أعد المحاولة.',
          expiresAtEpochSeconds: result.expiresAtEpochSeconds,
        );
      }
      // Keep an expired signed trial token as a local clock watermark too.
      await box.put(_licenseStorageKey, token.trim());
      await box.put(
        _lastSeenStorageKey,
        max(now, lastSeen is int ? lastSeen : 0),
      );
      return result;
    }
    if (!result.isAllowed) return result;

    await box.put(_licenseStorageKey, token.trim());
    await box.delete(_lastSeenStorageKey);
    return result;
  }

  Future<OfflineLicenseValidation> validateToken(
    String token,
    String deviceId,
  ) async {
    try {
      final compact = token.replaceAll(RegExp(r'\s+'), '');
      if (compact.isEmpty || compact.length > 1200) return _invalid();
      if (RegExp(r'^\d{8}$').hasMatch(compact)) {
        return _validateShortCode(compact, deviceId);
      }
      final parts = compact.split('.');
      if (parts.length != 2) return _invalid();

      final payloadBytes = _decodeBase64Url(parts[0]);
      final signatureBytes = _decodeBase64Url(parts[1]);
      if (payloadBytes.isEmpty || signatureBytes.length != 64) {
        return _invalid();
      }

      final publicKey = SimplePublicKey(
        _publicKeyBytes,
        type: KeyPairType.ed25519,
      );
      final signature = Signature(signatureBytes, publicKey: publicKey);
      final authentic = await _algorithm.verify(
        payloadBytes,
        signature: signature,
      );
      if (!authentic) return _invalid();

      final decoded = jsonDecode(utf8.decode(payloadBytes));
      if (decoded is! Map<String, dynamic>) return _invalid();
      if (decoded['v'] != 1) return _invalid();

      final type = decoded['t'];
      final licensedDevice = decoded['d'];
      final issued = decoded['i'];
      final expires = decoded['e'];
      if (licensedDevice is! String || issued is! int || expires is! int) {
        return _invalid();
      }
      if (licensedDevice.toLowerCase() != deviceId.toLowerCase()) {
        return const OfflineLicenseValidation(
          state: OfflineLicenseState.wrongDevice,
          message: 'هذا الكود مخصص لجهاز آخر.',
        );
      }

      if (type == 'permanent' && expires == 0) {
        return const OfflineLicenseValidation(
          state: OfflineLicenseState.activePermanent,
          message: 'تم تفعيل النسخة الدائمة بنجاح.',
        );
      }

      if (type == 'trial' &&
          expires > issued &&
          expires - issued <= maxTrialSeconds) {
        final now = _nowSeconds();
        if (now < issued - 300) {
          return const OfflineLicenseValidation(
            state: OfflineLicenseState.invalid,
            message: 'تاريخ الجهاز أسبق من تاريخ إصدار الكود. اضبط الوقت ثم أعد المحاولة.',
          );
        }
        if (now >= expires) {
          return OfflineLicenseValidation(
            state: OfflineLicenseState.expired,
            message: 'انتهت مدة التجربة. أدخل كود الشراء الدائم لفتح التطبيق.',
            expiresAtEpochSeconds: expires,
          );
        }
        return OfflineLicenseValidation(
          state: OfflineLicenseState.activeTrial,
          message: 'تم تفعيل التجربة بنجاح.',
          expiresAtEpochSeconds: expires,
        );
      }
      return _invalid();
    } on FormatException {
      return _invalid();
    } on TypeError {
      return _invalid();
    } catch (_) {
      return _invalid();
    }
  }

  OfflineLicenseValidation _validateShortCode(String code, String deviceId) {
    if (_shortCodeSecretBytes.length != 32) return _invalid();

    final normalizedDevice = deviceId.toLowerCase();
    final permanent = _shortCodeValue('permanent', normalizedDevice);
    if (_constantTimeEquals(code, permanent)) {
      return const OfflineLicenseValidation(
        state: OfflineLicenseState.activePermanent,
        message: 'تم تفعيل النسخة الدائمة بنجاح.',
      );
    }

    final now = _nowSeconds();
    final nowMinute = now ~/ 60;
    // Recent buckets are checked first. A trial is valid for at most
    // 120 minutes from the start of the minute in which it was issued.
    // The wider look-back lets the UI report an expired trial after expiry.
    for (var offset = 0; offset < 24 * 60; offset++) {
      final issuedMinute = nowMinute - offset;
      final candidate = _shortCodeValue(
        'trial',
        normalizedDevice,
        issuedMinute: issuedMinute,
      );
      if (!_constantTimeEquals(code, candidate)) continue;

      final expires = (issuedMinute + 120) * 60;
      if (now >= expires) {
        return OfflineLicenseValidation(
          state: OfflineLicenseState.expired,
          message: 'انتهت مدة التجربة. أدخل كود التفعيل الدائم لفتح التطبيق.',
          expiresAtEpochSeconds: expires,
        );
      }
      return OfflineLicenseValidation(
        state: OfflineLicenseState.activeTrial,
        message: 'تم تفعيل التجربة بنجاح.',
        expiresAtEpochSeconds: expires,
      );
    }
    return _invalid();
  }

  String _shortCodeValue(String purpose, String deviceId, {int? issuedMinute}) {
    final input = purpose == 'permanent'
        ? 'aram-tv-short-v1|permanent|$deviceId'
        : 'aram-tv-short-v1|trial|$deviceId|$issuedMinute';
    final digest = package_crypto.Hmac(
      package_crypto.sha256,
      _shortCodeSecretBytes,
    ).convert(utf8.encode(input)).bytes;
    var value = 0;
    for (var index = 0; index < 4; index++) {
      value = (value << 8) | digest[index];
    }
    return (value % 100000000).toString().padLeft(8, '0');
  }

  bool _constantTimeEquals(String left, String right) {
    if (left.length != right.length) return false;
    var difference = 0;
    for (var index = 0; index < left.length; index++) {
      difference |= left.codeUnitAt(index) ^ right.codeUnitAt(index);
    }
    return difference == 0;
  }

  int _nowSeconds() => _clock().toUtc().millisecondsSinceEpoch ~/ 1000;

  List<int> _decodeBase64Url(String value) {
    final standard = value.replaceAll('-', '+').replaceAll('_', '/');
    final padding = (4 - standard.length % 4) % 4;
    return base64.decode(standard.padRight(standard.length + padding, '='));
  }

  OfflineLicenseValidation _invalid() => const OfflineLicenseValidation(
    state: OfflineLicenseState.invalid,
    message: 'كود التفعيل غير صحيح أو تم العبث به.',
  );
}
