import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'app/app_theme.dart';
import 'app/nexora_app.dart';
import 'live/models.dart';

const functionalEntryMarker = 'SUVDDENT_FUNCTIONAL_LOCAL_HTTPS';

void main() {
  final settings = kIsWeb
      ? FunctionalLocalApiSettings.fromBrowserUri(Uri.base)
      : null;
  runApp(
    settings == null
        ? MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light,
            home: const Scaffold(
              body: Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'SuvdDent-ийн ажиллуулагчийг нээгээд гарч ирсэн '
                    'локал HTTPS хаягаар орно уу.',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
          )
        : NexoraDentalApp(
            key: const ValueKey(functionalEntryMarker),
            settings: settings,
          ),
  );
}

/// This bundled Web app has no compile-time API URL and no demo fallback.
/// Static assets and real API requests use precisely the browser's origin;
/// different hostnames and ports aren't interchangeable for TLS or cookies.
final class FunctionalLocalApiSettings extends ApiSettings {
  FunctionalLocalApiSettings._(String apiOrigin)
    : super(baseUrl: apiOrigin, clinicId: 1);

  static FunctionalLocalApiSettings? fromBrowserUri(Uri location) {
    if (location.scheme != 'https' ||
        (location.host != 'localhost' && location.host != '127.0.0.1') ||
        !location.hasPort ||
        location.port < 1024 ||
        location.port > 65535 ||
        location.userInfo.isNotEmpty) {
      return null;
    }
    return FunctionalLocalApiSettings._(location.origin);
  }

  @override
  bool get isFunctionalLocal => true;
}
