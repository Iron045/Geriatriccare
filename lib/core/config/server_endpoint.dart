import 'package:flutter/foundation.dart';

const _serverUrl = String.fromEnvironment('OTP_SERVER_URL');

Uri serverEndpoint(String path) {
  final serverUrl = _serverUrl.isNotEmpty ? _serverUrl : _defaultServerUrl();
  final base = serverUrl.endsWith('/')
      ? serverUrl.substring(0, serverUrl.length - 1)
      : serverUrl;
  return Uri.parse('$base$path');
}

String _defaultServerUrl() {
  if (kIsWeb) {
    final page = Uri.base;
    if (page.scheme == 'https') return page.origin;
    return Uri(scheme: 'http', host: page.host, port: 3000).toString();
  }
  final host = defaultTargetPlatform == TargetPlatform.android
      ? '10.0.2.2'
      : 'localhost';
  return 'http://$host:3000';
}
