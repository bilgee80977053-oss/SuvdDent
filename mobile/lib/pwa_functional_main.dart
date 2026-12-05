import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'app/app_theme.dart';
import 'app/nexora_app.dart';
import 'live/models.dart';

const pwaFunctionalEntryMarker = 'SUVDDENT_MIDNIGHT_PUBLIC_EMAIL';

void main() {
  final settings = kIsWeb
      ? PwaFunctionalApiSettings.fromBrowserUri(Uri.base)
      : null;
  runApp(
    settings == null
        ? MaterialApp(
            title: 'SuvdDent',
            debugShowCheckedModeBanner: false,
            theme: MidnightTheme.navyBlush,
            home: const Scaffold(
              body: Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'SuvdDent-ийг зөвшөөрөгдсөн HTTPS холбоосоор нээнэ үү.',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
          )
        : NexoraDentalApp(
            key: const ValueKey(pwaFunctionalEntryMarker),
            settings: settings,
            useNavyBlush: true,
          ),
  );
}

/// Only the explicit PWA entry can use these origins. No API-base override
/// from query/fragment/storage. Windows and the academic launchers are separate.
final class PwaFunctionalApiSettings extends ApiSettings {
  PwaFunctionalApiSettings._(String origin)
    : super(baseUrl: origin, clinicId: 1);

  static final _quickTunnel = RegExp(
    r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.trycloudflare\.com$',
  );

  static PwaFunctionalApiSettings? fromBrowserUri(
    Uri location, {
    String approvedOrigin = const String.fromEnvironment('SUVDDENT_PWA_ORIGIN'),
    bool allowLoopback = const bool.fromEnvironment(
      'SUVDDENT_PWA_ALLOW_LOOPBACK',
    ),
  }) {
    if (!location.hasAuthority ||
        location.userInfo.isNotEmpty ||
        (location.path.isNotEmpty && location.path != '/')) {
      return null;
    }

    final approved = Uri.tryParse(approvedOrigin);
    final explicitHttps =
        approved != null &&
        approved.scheme == 'https' &&
        approved.host.isNotEmpty &&
        approved.userInfo.isEmpty &&
        !approved.hasQuery &&
        !approved.hasFragment &&
        (approved.path.isEmpty || approved.path == '/') &&
        location.scheme == 'https' &&
        location.origin == approved.origin;
    final quickTunnel =
        location.scheme == 'https' &&
        location.port == 443 &&
        _quickTunnel.hasMatch(location.host);
    final localSmoke =
        allowLoopback &&
        location.scheme == 'http' &&
        (location.host == '127.0.0.1' || location.host == 'localhost') &&
        location.hasPort &&
        location.port >= 1024 &&
        location.port <= 65535;
    if (!explicitHttps && !quickTunnel && !localSmoke) return null;
    return PwaFunctionalApiSettings._(location.origin);
  }

  @override
  bool get isPublicFunctional => true;

  // Factory above validates the origin. This additionally supports the explicit,
  // compile-time loopback-only smoke build; public release uses HTTPS.
  @override
  String? get error => null;
}
