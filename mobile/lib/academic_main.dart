import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'app/nexora_app.dart';
import 'live/models.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final origin = Uri.base;
  if (!kIsWeb || !AcademicApiSettings.acceptsBrowserOrigin(origin)) {
    showAcademicLaunchError();
    return;
  }

  final client = http.Client();
  AcademicApiSettings? settings;
  try {
    settings = await AcademicApiSettings.load(origin, client);
  } finally {
    client.close();
  }
  if (settings == null || settings.error != null) {
    showAcademicLaunchError();
    return;
  }
  runApp(NexoraDentalApp(settings: settings));
}

const academicLaunchError =
    'Сургалтын серверийн тохиргоог уншиж чадсангүй. '
    'Багцын ажиллуулагчаар дахин нээнэ үү.';

void showAcademicLaunchError() {
  runApp(
    const MaterialApp(
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(academicLaunchError, textAlign: TextAlign.center),
          ),
        ),
      ),
    ),
  );
}

/// This entry point alone supports the disposable academic HTTP API. The
/// ordinary release entry point and ApiSettings retain their HTTPS rules.
class AcademicApiSettings extends ApiSettings {
  AcademicApiSettings._(this.webPort, int apiPort)
    : super(baseUrl: 'http://127.0.0.1:$apiPort', clinicId: 1);

  static const configPath = '/suvddent-academic-config.json';
  static const _maxConfigBytes = 256;
  // Dart on the web can see a JSON number ending in .0 as an int. Match
  // the launcher's two integer tokens exactly, not only their Dart types.
  static final _configFormat = RegExp(
    r'^[ \t\r\n]*\{[ \t\r\n]*"(apiPort|webPort)"[ \t\r\n]*:[ \t\r\n]*([1-9][0-9]{3,4})'
    r'[ \t\r\n]*,[ \t\r\n]*"(apiPort|webPort)"[ \t\r\n]*:[ \t\r\n]*([1-9][0-9]{3,4})'
    r'[ \t\r\n]*\}[ \t\r\n]*$',
  );

  final int webPort;

  static bool _validPort(Object? value) =>
      value is int && value >= 1024 && value <= 65535;

  static bool acceptsBrowserOrigin(Uri origin) =>
      origin.scheme == 'http' &&
      (origin.host == '127.0.0.1' || origin.host == 'localhost') &&
      origin.hasPort &&
      _validPort(origin.port) &&
      origin.userInfo.isEmpty;

  /// Load exclusively from the launcher's trusted loopback page origin, never
  /// from a user-provided API URL or a fallback port. The caller owns [client].
  static Future<AcademicApiSettings?> load(
    Uri origin,
    http.Client client,
  ) async {
    if (!acceptsBrowserOrigin(origin)) return null;
    final url = Uri(
      scheme: origin.scheme,
      host: origin.host,
      port: origin.port,
      path: configPath,
    );
    final request = http.Request('GET', url)
      ..followRedirects = false
      ..headers['Accept'] = 'application/json';

    try {
      return await _readConfig(
        client,
        request,
        origin.port,
      ).timeout(const Duration(seconds: 5));
    } on Exception {
      // An unavailable, malformed, or rejected config never starts the app.
      return null;
    }
  }

  static Future<AcademicApiSettings?> _readConfig(
    http.Client client,
    http.Request request,
    int originPort,
  ) async {
    final response = await client.send(request);
    final declaredLength = response.contentLength;
    if (response.statusCode != 200 ||
        (declaredLength != null && declaredLength > _maxConfigBytes)) {
      return null;
    }
    final bytes = <int>[];
    await for (final chunk in response.stream) {
      if (bytes.length + chunk.length > _maxConfigBytes) return null;
      bytes.addAll(chunk);
    }
    final match = _configFormat.firstMatch(utf8.decode(bytes));
    if (match == null || match.group(1) == match.group(3)) return null;
    final firstPort = int.parse(match.group(2)!);
    final secondPort = int.parse(match.group(4)!);
    final apiFirst = match.group(1) == 'apiPort';
    final apiPort = apiFirst ? firstPort : secondPort;
    final webPort = apiFirst ? secondPort : firstPort;
    if (!_validPort(apiPort) ||
        !_validPort(webPort) ||
        webPort != originPort ||
        apiPort == webPort) {
      return null;
    }
    return AcademicApiSettings._(webPort, apiPort);
  }

  @override
  bool get isAcademic => true;

  @override
  String? get error =>
      kIsWeb && acceptsBrowserOrigin(Uri.base) && Uri.base.port == webPort
      ? null
      : academicLaunchError;
}
