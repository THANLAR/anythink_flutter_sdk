@TestOn('browser')
library;

import 'package:anythink_flutter_sdk/src/transport/browser_origin_web.dart';
import 'package:test/test.dart';

void main() {
  test('distinguishes browser origins by scheme, host and port', () {
    final location = Uri.base;
    expect(sharesBrowserOrigin(location.replace(path: '/different')), isTrue);
    expect(
      sharesBrowserOrigin(location.replace(host: 'example.test')),
      isFalse,
    );
    expect(
      sharesBrowserOrigin(location.replace(port: location.port + 1)),
      isFalse,
    );
    final otherScheme = location.scheme == 'https' ? 'http' : 'https';
    expect(sharesBrowserOrigin(location.replace(scheme: otherScheme)), isFalse);
  });
}
