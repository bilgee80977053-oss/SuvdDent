import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexora_dental_mobile/live/live_patient_flow.dart';
import 'package:nexora_dental_mobile/pwa_functional_main.dart';

import 'live_api_test.dart' as fixture;

void main() {
  test('functional PWA is HTTPS, same origin, and never a demo fallback', () {
    final settings = PwaFunctionalApiSettings.fromBrowserUri(
      Uri.parse(
        'https://teaching-session.trycloudflare.com/?api=https://other.invalid',
      ),
    )!;
    expect(settings.baseUrl, 'https://teaching-session.trycloudflare.com');
    expect(settings.usesMidnightUi, isTrue);
    expect(settings.isPublicPwa, isTrue);
    expect(settings.isPublicDemo, isFalse);
    expect(settings.isAcademic, isFalse);
    for (final rejected in [
      'http://teaching-session.trycloudflare.com',
      'https://teaching-session.trycloudflare.com:8443',
      'https://teaching-session.trycloudflare.com.other.invalid',
      'https://teaching-session.trycloudflare.com/api/Auth/login',
      'https://user@teaching-session.trycloudflare.com',
      'https://example.net',
      'http://localhost:7235',
    ]) {
      expect(
        PwaFunctionalApiSettings.fromBrowserUri(Uri.parse(rejected)),
        isNull,
      );
    }
    expect(
      PwaFunctionalApiSettings.fromBrowserUri(
        Uri.parse('https://class.example.net/'),
        approvedOrigin: 'https://class.example.net',
      )?.baseUrl,
      'https://class.example.net',
    );
  });

  testWidgets('Midnight QR flow registers by email and verifies server OTP', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final settings = PwaFunctionalApiSettings.fromBrowserUri(
      Uri.parse('https://teaching-session.trycloudflare.com/'),
    )!;
    final calls = <String>[];
    final api = fixture.makeApi((request) {
      calls.add(request.url.path);
      expect(request.url.origin, settings.baseUrl);
      expect(request.followRedirects, isFalse);
      expect(request.headers['cache-control'], 'no-store');
      final body = jsonDecode(request.body);
      if (request.url.path == '/api/Auth/register') {
        expect(body, {
          'fullName': 'Сургалтын хэрэглэгч',
          'email': 'classroom@university.example',
          'password': 'Example9Password!',
          'phone': '99999999',
          'clinicId': 1,
          'verificationMethod': 'email',
        });
        return fixture.response({
          'message': 'Имэйлээр код илгээсэн.',
          'userId': 3,
          'registrationToken': 'test-pending',
          'retryAfterSeconds': 60,
        });
      }
      expect(request.url.path, '/api/Auth/verify');
      expect(body, {
        'userId': 3,
        'code': '314159',
        'registrationToken': 'test-pending',
      });
      return fixture.response({'message': 'Имэйл баталгаажлаа.', 'userId': 3});
    }, apiSettings: settings);
    addTearDown(api.close);
    await tester.pumpWidget(
      MaterialApp(
        home: LivePatientFlow(settings: settings, api: api),
      ),
    );
    Future<void> tap(String label) async {
      final primary = find.widgetWithText(FilledButton, label);
      final target = primary.evaluate().isNotEmpty ? primary : find.text(label);
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap('Үргэлжлүүлэх');
    await tap('Эхлэх');
    await tap('Бүртгүүлэх');
    final fields = find.byType(TextFormField);
    for (final (i, value) in [
      (0, 'Сургалтын хэрэглэгч'),
      (1, '99999999'),
      (2, 'classroom@university.example'),
      (3, 'Example9Password!'),
      (4, 'Example9Password!'),
    ]) {
      await tester.ensureVisible(fields.at(i));
      await tester.enterText(fields.at(i), value);
    }
    await tap('Бүртгэл үүсгэх');
    expect(
      find.textContaining('Бодит имэйл болон SMS илгээхгүй'),
      findsNothing,
    );
    expect(calls, isEmpty);
    await tap('Код авах');
    expect(
      find.textContaining('Имэйлээр ирсэн 6 оронтой кодоо'),
      findsOneWidget,
    );
    expect(find.textContaining('Үзүүлэнгийн код'), findsNothing);
    expect(find.textContaining('Бодит мэдээлэл бүү оруул.'), findsNothing);
    await tester.enterText(find.byType(TextFormField).last, '314159');
    await tap('Код шалгах');
    expect(calls, ['/api/Auth/register', '/api/Auth/verify']);
    expect(find.text('Эргээд тавтай морил'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
