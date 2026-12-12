import 'package:connected_relief/features/authentication/domain/auth_mode.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('resolveAuthMode', () {
    test('default: mock while developing, unconfigured in release', () {
      expect(resolveAuthMode('', isRelease: false), AuthMode.mock);
      expect(resolveAuthMode('', isRelease: true), AuthMode.unconfigured);
    });
    test('explicit mock is allowed everywhere (demo builds)', () {
      expect(resolveAuthMode('mock', isRelease: true), AuthMode.mock);
      expect(resolveAuthMode(' MOCK ', isRelease: false), AuthMode.mock);
    });
    test('anything else fails closed', () {
      expect(resolveAuthMode('unconfigured', isRelease: false),
          AuthMode.unconfigured);
      expect(resolveAuthMode('backend', isRelease: false),
          AuthMode.unconfigured);
      expect(resolveAuthMode('true', isRelease: false), AuthMode.unconfigured);
    });
    test('an API URL selects the INQAD server, mock still wins when asked', () {
      const url = 'https://api.example.dz/api/v1';
      expect(resolveAuthMode('', isRelease: true, apiBaseUrl: url),
          AuthMode.backend);
      expect(resolveAuthMode('backend', isRelease: false, apiBaseUrl: url),
          AuthMode.backend);
      expect(resolveAuthMode('mock', isRelease: false, apiBaseUrl: url),
          AuthMode.mock);
      expect(resolveAuthMode('other', isRelease: false, apiBaseUrl: url),
          AuthMode.unconfigured);
    });
  });
}
