import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:crypto/crypto.dart' as package_crypto;
import 'package:flutter_test/flutter_test.dart';
import 'package:aram_tv/services/licensing/offline_license_service.dart';

void main() {
  late Ed25519 algorithm;
  late SimpleKeyPair keyPair;
  late SimplePublicKey publicKey;
  late OfflineLicenseService service;
  late DateTime now;
  late List<int> shortCodeSecret;
  const deviceId = '0123456789abcdef';
  const otherDeviceId = 'fedcba9876543210';

  setUp(() async {
    algorithm = Ed25519();
    keyPair = await algorithm.newKeyPair();
    publicKey = await keyPair.extractPublicKey();
    now = DateTime.utc(2026, 12, 11, 12);
    shortCodeSecret = List<int>.generate(32, (index) => (index * 7 + 3) & 0xff);
    service = OfflineLicenseService(
      publicKeyBytes: publicKey.bytes,
      shortCodeSecretBytes: shortCodeSecret,
      clock: () => now,
    );
  });

  String shortCode(String purpose, {String? targetDevice, int? issuedMinute}) {
    final id = (targetDevice ?? deviceId).toLowerCase();
    final input = purpose == 'permanent'
        ? 'aram-tv-short-v1|permanent|$id'
        : 'aram-tv-short-v1|trial|$id|$issuedMinute';
    final digest = package_crypto.Hmac(
      package_crypto.sha256,
      shortCodeSecret,
    ).convert(utf8.encode(input)).bytes;
    var value = 0;
    for (var index = 0; index < 4; index++) {
      value = (value << 8) | digest[index];
    }
    return (value % 100000000).toString().padLeft(8, '0');
  }

  Future<String> signedToken(Map<String, Object> payload) async {
    final bytes = utf8.encode(jsonEncode(payload));
    final signature = await algorithm.sign(bytes, keyPair: keyPair);
    final body = base64Url.encode(bytes).replaceAll('=', '');
    final proof = base64Url.encode(signature.bytes).replaceAll('=', '');
    return '$body.$proof';
  }

  Map<String, Object> trialPayload({int durationSeconds = 7200}) {
    final issued = now.millisecondsSinceEpoch ~/ 1000;
    return {
      'v': 1,
      't': 'trial',
      'd': deviceId,
      'i': issued,
      'e': issued + durationSeconds,
      'n': 'test-nonce',
    };
  }

  test(
    'accepts an offline 8-digit permanent code only on its device',
    () async {
      final code = shortCode('permanent');
      expect(code, matches(RegExp(r'^\d{8}$')));

      final valid = await service.validateToken(code, deviceId);
      final wrongDevice = await service.validateToken(code, otherDeviceId);

      expect(valid.state, OfflineLicenseState.activePermanent);
      expect(wrongDevice.state, isNot(OfflineLicenseState.activePermanent));
    },
  );

  test(
    'accepts an offline 8-digit trial and expires it after 120 minutes',
    () async {
      final issuedMinute = now.millisecondsSinceEpoch ~/ 60000;
      final code = shortCode('trial', issuedMinute: issuedMinute);

      final valid = await service.validateToken(code, deviceId);
      expect(valid.state, OfflineLicenseState.activeTrial);
      expect(valid.expiresAtEpochSeconds, (issuedMinute + 120) * 60);

      now = DateTime.fromMillisecondsSinceEpoch(
        (issuedMinute + 120) * 60000,
        isUtc: true,
      );
      final expired = await service.validateToken(code, deviceId);
      expect(expired.state, OfflineLicenseState.expired);
    },
  );

  test('rejects an 8-digit code generated for another device', () async {
    final code = shortCode('permanent', targetDevice: otherDeviceId);
    final result = await service.validateToken(code, deviceId);
    expect(result.isAllowed, isFalse);
  });

  test('bundled public key accepts an owner-signed permanent fixture', () async {
    const signedFixture =
        'eyJ2IjoxLCJ0IjoicGVybWFuZW50IiwiZCI6IjExMTEyMjIyMzMzMzQ0NDQiLCJpIjoxNzY1NDU0NDAwLCJlIjowLCJuIjoiZGFydC1maXh0dXJlIn0.Z0TXnrnbArcg9mbLYVYAIUTp-_WbfIDQlseHdC21LWrHkHaAdZnCLuXwaz9nZiMjHduugFooJysVdKfWzNNzDw';
    final bundledService = OfflineLicenseService();

    final result = await bundledService.validateToken(
      signedFixture,
      '1111222233334444',
    );

    expect(result.state, OfflineLicenseState.activePermanent);
  });

  test('accepts a valid permanent code for its assigned device', () async {
    final token = await signedToken({
      'v': 1,
      't': 'permanent',
      'd': deviceId,
      'i': 1900000000,
      'e': 0,
      'n': 'permanent-nonce',
    });

    final result = await service.validateToken(token, deviceId);

    expect(result.state, OfflineLicenseState.activePermanent);
    expect(result.isAllowed, isTrue);
  });

  test('rejects a correctly signed code on a different device', () async {
    final token = await signedToken(trialPayload());

    final result = await service.validateToken(token, otherDeviceId);

    expect(result.state, OfflineLicenseState.wrongDevice);
    expect(result.isAllowed, isFalse);
  });

  test('accepts a trial for no more than two hours from issuance', () async {
    final token = await signedToken(trialPayload());

    final result = await service.validateToken(token, deviceId);

    expect(result.state, OfflineLicenseState.activeTrial);
    expect(result.isAllowed, isTrue);
    expect(result.expiresAt, now.add(const Duration(hours: 2)));
  });

  test('rejects a trial whose signed lifetime exceeds two hours', () async {
    final token = await signedToken(trialPayload(durationSeconds: 7201));

    final result = await service.validateToken(token, deviceId);

    expect(result.state, OfflineLicenseState.invalid);
  });

  test('rejects a trial at its exact absolute expiry time', () async {
    final payload = trialPayload();
    final token = await signedToken(payload);
    now = now.add(const Duration(hours: 2));

    final result = await service.validateToken(token, deviceId);

    expect(result.state, OfflineLicenseState.expired);
    expect(result.isAllowed, isFalse);
  });

  test('rejects a token after any signed payload change', () async {
    final token = await signedToken(trialPayload());
    final parts = token.split('.');
    final changedBody = '${parts[0]}A';

    final result = await service.validateToken(
      '$changedBody.${parts[1]}',
      deviceId,
    );

    expect(result.state, OfflineLicenseState.invalid);
  });

  test('accepts harmless whitespace around a pasted code', () async {
    final token = await signedToken(trialPayload());

    final result = await service.validateToken(
      '\n ${token.substring(0, 20)}\n${token.substring(20)} ',
      deviceId,
    );

    expect(result.state, OfflineLicenseState.activeTrial);
  });

  test(
    'rejects a trial when the device clock is far behind issue time',
    () async {
      final token = await signedToken(trialPayload());
      now = now.subtract(const Duration(minutes: 6));

      final result = await service.validateToken(token, deviceId);

      expect(result.state, OfflineLicenseState.invalid);
    },
  );
}
