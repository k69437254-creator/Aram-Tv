import 'package:flutter_test/flutter_test.dart';
import 'package:aram_tv/services/licensing/license_revocation_service.dart';

void main() {
  group('OfflineLicenseRevocationService signature verification', () {
    const revokedDocument =
        '{"payload":"eyJpc3N1ZWRBdCI6MTc5ODQ3NjkxOSwicmV2b2tlZERldmljZUlkcyI6WyIwMTIzYWJjZCJdLCJ2IjoxfQ","signature":"HlbW1B4LxryhlbPETRZ8LQph67T8vbJYbraDpnAnwfHsqWwYZ3vTrPK2lynvmpuoyJPvp0oo18n1mX-3URxUAw"}';
    const activeDocument =
        '{"payload":"eyJpc3N1ZWRBdCI6MTc5ODQ3NjkxOSwicmV2b2tlZERldmljZUlkcyI6W10sInYiOjF9","signature":"wLQaWmwXl1ofMHzjSs6SMQKdHNpNLuyHa_gvBn-_CPc0RlWzAneUsVPLBsWkD5GcvXsRI4j5JVQj5xEhnOd2AQ"}';

    test('revokes only the device explicitly listed', () async {
      expect(
        await OfflineLicenseRevocationService.verifyDocument(
          revokedDocument,
          '0123abcd',
        ),
        isTrue,
      );
      expect(
        await OfflineLicenseRevocationService.verifyDocument(
          revokedDocument,
          '98765432',
        ),
        isFalse,
      );
    });

    test('accepts a valid signed list with no revoked devices', () async {
      expect(
        await OfflineLicenseRevocationService.verifyDocument(
          activeDocument,
          '0123abcd',
        ),
        isFalse,
      );
    });

    test('rejects tampered or malformed documents', () async {
      expect(
        await OfflineLicenseRevocationService.verifyDocument(
          '{"payload":"not-a-payload","signature":"not-a-signature"}',
          '0123abcd',
        ),
        isNull,
      );
      expect(
        await OfflineLicenseRevocationService.verifyDocument(
          revokedDocument.replaceFirst('HlbW', 'AlbW'),
          '0123abcd',
        ),
        isNull,
      );
    });
  });
}
