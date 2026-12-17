import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geriatriccare/core/config/server_endpoint.dart';

void main() {
  test('medical documents use the Node server for the current platform', () {
    const path = '/medical-documents';
    if (kIsWeb) {
      final endpoint = serverEndpoint(path);
      expect(endpoint.host, Uri.base.host);
      expect(endpoint.port, 3000);
      expect(endpoint.path, path);
    } else {
      final platform = debugDefaultTargetPlatformOverride;
      addTearDown(() => debugDefaultTargetPlatformOverride = platform);
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(serverEndpoint(path).toString(), 'http://10.0.2.2:3000$path');
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      expect(serverEndpoint(path).toString(), 'http://localhost:3000$path');
    }
  });
}
