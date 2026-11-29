import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexora_dental_mobile/functional_main.dart';
import 'package:nexora_dental_mobile/live/live_patient_flow.dart';
import 'package:nexora_dental_mobile/pwa_main.dart';

import 'live_api_test.dart' as fixture;

void main() {
  test('public cancellation uses explicit same-origin JSON body', () async {
    final settings = PwaDemoApiSettings.fromBrowserUri(
      Uri.parse('https://synthetic.trycloudflare.com/'),
    )!;
    final api = fixture.makeApi((request) {
      if (request.url.path == '/api/Auth/login') {
        return fixture.response({...fixture.authJson, 'clinicId': 1});
      }
      expect(request.url.origin, settings.baseUrl);
      expect(request.url.path, '/api/appointments/41/cancel');
      expect(request.method, 'POST');
      expect(request.headers['content-type'], 'application/json');
      expect(request.headers['cache-control'], 'no-store');
      expect(request.followRedirects, isFalse);
      expect(jsonDecode(request.body), <String, dynamic>{});
      return fixture.response({
        ...fixture.appointmentJson,
        'status': 'Cancelled',
      });
    }, apiSettings: settings);
    addTearDown(api.close);
    await api.login('test@example.invalid', 'Test8SyntheticPassword!');
    expect((await api.cancelAppointment(41)).status, 'Cancelled');
  });

  test('public demo origin pinned to edge or approved HTTPS', () {
    PwaDemoApiSettings? read(String uri) =>
        PwaDemoApiSettings.fromBrowserUri(Uri.parse(uri));
    final edge = read(
      'https://unit-test-1.trycloudflare.com/?api=https://other.invalid',
    )!;
    expect(edge.baseUrl, 'https://unit-test-1.trycloudflare.com');
    expect(edge.clinicId, 1);
    expect(edge.usesMidnightUi, isTrue);
    expect(edge.isPublicDemo, isTrue);
    expect(edge.isFunctionalLocal, isFalse);
    expect(edge.isSandboxCatalog, isTrue);
    for (final bad in [
      'https://trycloudflare.com/',
      'https://a.b.trycloudflare.com/',
      'https://ab.trycloudflare.com.evil.invalid/',
      'https://ab.trycloudflare.com:8443/',
      'https://user@ab.trycloudflare.com/',
      'http://ab.trycloudflare.com/',
      'https://ab.trycloudflare.com/api/foo',
      'https://example.invalid/',
      'http://127.0.0.1:7235/',
    ]) {
      expect(read(bad), isNull, reason: bad);
    }
    expect(
      PwaDemoApiSettings.fromBrowserUri(
        Uri.parse('https://demo.example.invalid/'),
        approvedOrigin: 'https://demo.example.invalid',
      )?.baseUrl,
      'https://demo.example.invalid',
    );
    expect(
      PwaDemoApiSettings.fromBrowserUri(
        Uri.parse('http://127.0.0.1:7235/'),
        allowLoopback: true,
      )?.error,
      isNull,
    );
    expect(
      PwaDemoApiSettings.fromBrowserUri(
        Uri.parse('http://demo.example.invalid:7235/'),
        allowLoopback: true,
      ),
      isNull,
    );
    expect(
      FunctionalLocalApiSettings.fromBrowserUri(
        Uri.parse('https://unit-test.trycloudflare.com/'),
      ),
      isNull,
    );
  });

  testWidgets(
    'public registration rejects real addresses and shows demo OTP only',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final settings = PwaDemoApiSettings.fromBrowserUri(
        Uri.parse('https://synthetic.trycloudflare.com/'),
      )!;
      var registrations = 0;
      final api = fixture.makeApi((request) {
        registrations++;
        expect(
          request.url.toString(),
          'https://synthetic.trycloudflare.com/api/Auth/register',
        );
        expect(request.followRedirects, isFalse);
        expect(request.headers['cache-control'], 'no-store');
        expect(jsonDecode(request.body), {
          'fullName': 'Туршилтын хүн',
          'email': 'sample@example.invalid',
          'password': 'Example9Password!',
          'phone': null,
          'clinicId': 1,
          'verificationMethod': 'email',
        });
        return fixture.response({
          'message': 'Жишээ код бэлэн.',
          'userId': 3,
          'registrationToken': 'synthetic-test-pending',
          'retryAfterSeconds': 60,
        });
      }, apiSettings: settings);
      await tester.pumpWidget(
        MaterialApp(
          home: LivePatientFlow(
            settings: settings,
            api: api,
            landOnHomeAfterLogin: true,
          ),
        ),
      );
      Future<void> tap(String text) async {
        final primary = find.widgetWithText(FilledButton, text);
        final target = primary.evaluate().isEmpty ? find.text(text) : primary;
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap('Үргэлжлүүлэх');
      await tap('Эхлэх');
      await tap('Бүртгүүлэх');
      final fields = find.byType(TextFormField);
      for (final (index, value) in [
        (0, 'Туршилтын хүн'),
        (2, 'not-a-demo@real.invalid'),
        (3, 'Example9Password!'),
        (4, 'Example9Password!'),
      ]) {
        await tester.ensureVisible(fields.at(index));
        await tester.enterText(fields.at(index), value);
      }
      await tap('Бүртгэл үүсгэх');
      expect(registrations, 0);
      expect(find.textContaining('Зөвхөн @example.invalid'), findsOneWidget);
      await tester.enterText(fields.at(2), 'sample@example.invalid');
      await tap('Бүртгэл үүсгэх');
      expect(
        find.textContaining('Бодит имэйл болон SMS илгээхгүй'),
        findsOneWidget,
      );
      await tap('Код авах');
      expect(registrations, 1);
      expect(find.textContaining('Үзүүлэнгийн код: 628374'), findsOneWidget);
      expect(find.textContaining('Бодит мэдээлэл бүү оруул.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
