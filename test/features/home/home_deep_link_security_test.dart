import 'package:flutter_test/flutter_test.dart';
import '../../../lib/features/home/navigation/home_deep_link.dart';

void main() {
  group('isAllowedExternalHomeLink', () {
    const allowed = {'help.example.com', 'desapay.example'};

    test('accepts exact allowlisted HTTPS host', () {
      expect(
        isAllowedExternalHomeLink(
          Uri.parse('https://help.example.com/support'),
          allowedHosts: allowed,
        ),
        isTrue,
      );
    });

    test('rejects HTTP and unlisted hosts', () {
      expect(
        isAllowedExternalHomeLink(
          Uri.parse('http://help.example.com'),
          allowedHosts: allowed,
        ),
        isFalse,
      );
      expect(
        isAllowedExternalHomeLink(
          Uri.parse('https://evil.example.com'),
          allowedHosts: allowed,
        ),
        isFalse,
      );
    });

    test('rejects suffix spoofing and embedded credentials', () {
      expect(
        isAllowedExternalHomeLink(
          Uri.parse('https://help.example.com.evil.test'),
          allowedHosts: allowed,
        ),
        isFalse,
      );
      expect(
        isAllowedExternalHomeLink(
          Uri.parse('https://attacker@help.example.com'),
          allowedHosts: allowed,
        ),
        isFalse,
      );
    });

    test('fails closed when allowlist is empty', () {
      expect(
        isAllowedExternalHomeLink(
          Uri.parse('https://help.example.com'),
          allowedHosts: const {},
        ),
        isFalse,
      );
    });
  });
}
