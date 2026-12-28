import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:hive_flutter/hive_flutter.dart';

enum LicenseRevocationStatus { allowed, revoked, unavailable }

class LicenseRevocationCheck {
  const LicenseRevocationCheck(this.status);

  final LicenseRevocationStatus status;
}

/// Downloads and verifies the owner's Ed25519-signed device revocation list.
/// The app ships only the public key. Network failures never invalidate an
/// otherwise valid local license; the last verified document is cached in Hive.
class OfflineLicenseRevocationService {
  static const String _feedUrl =
      'https://k69437254-creator.github.io/aram-tv-download-portal/license-revocations.json';
  static const String _publicKeyBase64 =
      'r5DyWn7Dawi8EuKW2hbE4OFAGLPgcacJ/hiG3wuOHGw=';
  static const String _documentStorageKey =
      'aram_license_revocation_document_v1';
  static final Ed25519 _algorithm = Ed25519();

  final DateTime Function() _clock;

  OfflineLicenseRevocationService({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  Future<LicenseRevocationCheck> checkDevice(String deviceId) async {
    final normalizedId = deviceId.trim().toLowerCase();
    if (!RegExp(r'^[0-9a-f]{8,64}$').hasMatch(normalizedId)) {
      return const LicenseRevocationCheck(LicenseRevocationStatus.unavailable);
    }

    final box = Hive.box<dynamic>('app_settings');

    // Prefer a fresh signed document. A cache-busting query and no-cache
    // headers avoid a stale CDN response after an admin update.
    try {
      final remoteDocument = await _downloadDocument().timeout(
        const Duration(seconds: 6),
      );
      if (remoteDocument != null) {
        final remoteResult = await verifyDocument(remoteDocument, normalizedId);
        if (remoteResult != null) {
          await box.put(_documentStorageKey, remoteDocument);
          return LicenseRevocationCheck(
            remoteResult
                ? LicenseRevocationStatus.revoked
                : LicenseRevocationStatus.allowed,
          );
        }
      }
    } catch (_) {
      // Use the last verified document below. Temporary network errors must
      // not lock out paying customers whose license is already stored locally.
    }

    final cachedDocument = box.get(_documentStorageKey);
    if (cachedDocument is String && cachedDocument.isNotEmpty) {
      final cachedResult = await verifyDocument(cachedDocument, normalizedId);
      if (cachedResult != null) {
        return LicenseRevocationCheck(
          cachedResult
              ? LicenseRevocationStatus.revoked
              : LicenseRevocationStatus.allowed,
        );
      }
    }

    return const LicenseRevocationCheck(LicenseRevocationStatus.unavailable);
  }

  Future<String?> _downloadDocument() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
    try {
      final uri = Uri.parse(_feedUrl).replace(
        queryParameters: <String, String>{
          'v': _clock().millisecondsSinceEpoch.toString(),
        },
      );
      final request = await client
          .getUrl(uri)
          .timeout(const Duration(seconds: 4));
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      request.headers.set(HttpHeaders.cacheControlHeader, 'no-cache, no-store');
      request.headers.set(HttpHeaders.pragmaHeader, 'no-cache');

      final response = await request.close().timeout(
        const Duration(seconds: 4),
      );
      if (response.statusCode != HttpStatus.ok ||
          response.contentLength > 65536) {
        return null;
      }

      final bytes = <int>[];
      await for (final chunk in response) {
        if (bytes.length + chunk.length > 65536) return null;
        bytes.addAll(chunk);
      }
      return utf8.decode(bytes, allowMalformed: false);
    } finally {
      client.close(force: true);
    }
  }

  /// Returns true/false for a valid signed document, or null if malformed,
  /// unsigned, signed by another key, or containing invalid fields.
  /// Public for deterministic unit tests; the private signing key is never
  /// included in the application.
  static Future<bool?> verifyDocument(
    String signedDocument,
    String deviceId,
  ) async {
    try {
      final normalizedId = deviceId.trim().toLowerCase();
      if (!RegExp(r'^[0-9a-f]{8,64}$').hasMatch(normalizedId)) {
        return null;
      }

      final envelope = jsonDecode(signedDocument);
      if (envelope is! Map<String, dynamic>) return null;
      final payloadEncoded = envelope['payload'];
      final signatureEncoded = envelope['signature'];
      if (payloadEncoded is! String || signatureEncoded is! String) {
        return null;
      }

      final payloadBytes = _decodeBase64Url(payloadEncoded);
      final signatureBytes = _decodeBase64Url(signatureEncoded);
      if (payloadBytes.isEmpty || signatureBytes.length != 64) return null;

      final publicKeyBytes = base64Decode(_publicKeyBase64);
      final publicKey = SimplePublicKey(
        publicKeyBytes,
        type: KeyPairType.ed25519,
      );
      final authentic = await _algorithm.verify(
        payloadBytes,
        signature: Signature(signatureBytes, publicKey: publicKey),
      );
      if (!authentic) return null;

      final payload = jsonDecode(utf8.decode(payloadBytes));
      if (payload is! Map<String, dynamic> || payload['v'] != 1) {
        return null;
      }
      final issuedAt = payload['issuedAt'];
      final rawIds = payload['revokedDeviceIds'];
      if (issuedAt is! int || issuedAt <= 0 || rawIds is! List) {
        return null;
      }
      if (rawIds.length > 10000 ||
          rawIds.any(
            (value) =>
                value is! String ||
                !RegExp(r'^[0-9a-f]{8,64}$').hasMatch(value),
          )) {
        return null;
      }

      return rawIds.contains(normalizedId);
    } catch (_) {
      return null;
    }
  }

  static List<int> _decodeBase64Url(String value) {
    final standard = value.replaceAll('-', '+').replaceAll('_', '/');
    final padding = (4 - standard.length % 4) % 4;
    return base64.decode(standard.padRight(standard.length + padding, '='));
  }
}
