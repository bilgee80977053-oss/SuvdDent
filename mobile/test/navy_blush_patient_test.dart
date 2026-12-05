import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexora_dental_mobile/app/app_theme.dart';
import 'package:nexora_dental_mobile/app/navy_blush_patient.dart';
import 'package:nexora_dental_mobile/live/live_patient_flow.dart';
import 'package:nexora_dental_mobile/pwa_functional_main.dart';

import 'live_api_test.dart' as fixture;

double _contrast(Color a, Color b) {
  final x = a.computeLuminance();
  final y = b.computeLuminance();
  return x > y ? (x + .05) / (y + .05) : (y + .05) / (x + .05);
}

void main() {
  const origin = 'https://suvddent-ci-example.onrender.com';
  final settings = PwaFunctionalApiSettings.fromBrowserUri(
    Uri.parse('$origin/'),
    approvedOrigin: origin,
  )!;

  test('Navy & Blush meets 4.5:1 text contrast for core components', () {
    for (final (foreground, background) in [
      (NavyBlushColors.ink, NavyBlushColors.canvas),
      (NavyBlushColors.ink, NavyBlushColors.surface),
      (NavyBlushColors.ink, NavyBlushColors.action),
      (NavyBlushColors.muted, NavyBlushColors.surface),
      (NavyBlushColors.muted, NavyBlushColors.elevated),
      (NavyBlushColors.accent, NavyBlushColors.canvas),
      (NavyBlushColors.accent, NavyBlushColors.selected),
    ]) {
      expect(_contrast(foreground, background), greaterThanOrEqualTo(4.5));
    }
  });

  for (final width in [320.0, 375.0, 390.0, 430.0, 768.0, 1024.0, 1440.0]) {
    testWidgets('approved PWA Welcome and Auth route fit $width px', (
      tester,
    ) async {
      tester.view
        ..physicalSize = Size(width, width <= 430 ? 680 : 900)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var networkCalls = 0;
      final api = fixture.makeApi((request) {
        networkCalls++;
        return fixture.standard(request);
      }, apiSettings: settings);

      await tester.pumpWidget(
        MaterialApp(
          theme: MidnightTheme.navyBlush,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: true,
              textScaler: TextScaler.linear(width == 320 ? 2 : 1),
            ),
            child: child!,
          ),
          home: LivePatientFlow(
            settings: settings,
            api: api,
            landOnHomeAfterLogin: true,
          ),
        ),
      );

      final start = find.byKey(const ValueKey('v3-welcome-continue'));
      expect(find.byType(NavyBlushWelcome), findsOneWidget);
      expect(find.byType(AnimatedScale), findsNothing);
      await tester.ensureVisible(start);
      await tester.pumpAndSettle();
      await tester.tap(start);
      await tester.pumpAndSettle();
      expect(find.byType(NavyBlushAuthHeader), findsOneWidget);
      expect(find.byType(TextFormField), findsNWidgets(2));
      expect(find.byType(NavyBlushNavigation), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(NavyBlushWelcome), findsOneWidget);
      expect(networkCalls, 0);
    });
  }

  testWidgets('V3 uses existing verified identity and patient profile APIs', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final requests = <String>[];
    final api = fixture.makeApi((request) {
      expect(request.url.origin, origin);
      requests.add(request.url.path);
      return switch (request.url.path) {
        '/api/Auth/login' => fixture.response({
          ...fixture.authJson,
          'clinicId': 1,
        }),
        '/api/Auth/me' => fixture.response({
          'userId': '9',
          'name': 'Тест',
          'role': 'Patient',
          'clinicId': '1',
        }),
        _ => fixture.standard(request),
      };
    }, apiSettings: settings);
    await tester.pumpWidget(
      MaterialApp(
        theme: MidnightTheme.navyBlush,
        home: LivePatientFlow(
          settings: settings,
          api: api,
          landOnHomeAfterLogin: true,
        ),
      ),
    );

    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap(find.byKey(const ValueKey('v3-welcome-continue')));
    await tester.enterText(
      find.byType(TextFormField).at(0),
      'synthetic@example.invalid',
    );
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'synthetic-password',
    );
    await tap(find.widgetWithText(FilledButton, 'Нэвтрэх'));
    expect(find.byType(NavyBlushDashboard), findsOneWidget);
    expect(requests, ['/api/Auth/login', '/api/Auth/me']);
    await tap(
      find.descendant(
        of: find.byType(NavyBlushNavigation),
        matching: find.text('Миний'),
      ),
    );
    expect(requests.last, '/api/Patients/me');
    expect(find.byType(NavyBlushProfileCard), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
