import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:nexora_dental_mobile/functional_main.dart';
import 'package:nexora_dental_mobile/live/dental_api.dart';
import 'package:nexora_dental_mobile/live/models.dart';

import 'live_api_test.dart' as fixture;

void main() {
  test('Functional mode keeps the exact HTTPS loopback origin', () {
    for (final value in [
      'https://localhost:7235',
      'https://127.0.0.1:17235',
      'https://localhost:1024',
      'https://127.0.0.1:65535',
    ]) {
      final settings = FunctionalLocalApiSettings.fromBrowserUri(
        Uri.parse('$value/app?unused=parameter#fragment'),
      );
      expect(settings, isNotNull, reason: value);
      expect(settings!.baseUrl, value);
      expect(settings.error, isNull);
      expect(settings.isAcademic, isFalse);
      expect(settings.isFunctionalLocal, isTrue);
      expect(settings.clinicId, 1);
    }
  });

  test('Functional mode refuses HTTP and non-loopback or invalid ports', () {
    for (final value in [
      'http://localhost:7235/',
      'http://127.0.0.1:7235/',
      'https://localhost/',
      'https://127.0.0.1:443/',
      'https://localhost:800/',
      'https://localhost:65536/',
      'https://127.0.0.2:7235/',
      'https://[::1]:7235/',
      'https://localhost.example.invalid:7235/',
      'https://other.example.invalid:7235/?url=https://localhost:7235/',
      'https://username@localhost:7235/',
      'file:///app/index.html',
    ]) {
      expect(
        FunctionalLocalApiSettings.fromBrowserUri(Uri.parse(value)),
        isNull,
        reason: value,
      );
    }
  });

  test(
    'Functional registration asks the same origin for an email OTP',
    () async {
      final settings = FunctionalLocalApiSettings.fromBrowserUri(
        Uri.parse('https://localhost:17235/'),
      )!;
      var requests = 0;
      final api = DentalApi(
        settings,
        client: MockClient((request) async {
          requests += 1;
          expect(request.url.origin, settings.baseUrl);
          expect(request.url.path, '/api/Auth/register');
          expect(request.method, 'POST');
          expect(request.headers['authorization'], isNull);
          expect(request.followRedirects, isFalse);
          final json = jsonDecode(request.body);
          expect(json['verificationMethod'], 'email');
          expect(json['clinicId'], 1);
          return fixture.response({
            'message': 'Кодын хүсэлт хүлээн авлаа.',
            'userId': 9,
            'registrationToken': 'synthetic-pending',
            'retryAfterSeconds': 60,
            'verificationMethod': 'email',
          });
        }),
      );
      addTearDown(api.close);
      final receipt = await api.register(
        'Тест',
        'synthetic@example.invalid',
        'synthetic-password',
        '00000001',
        verificationMethod: RegistrationMethod.email,
      );
      expect(requests, 1);
      expect(receipt.method, RegistrationMethod.email);
      expect(api.authenticated, isFalse);
    },
  );
}
