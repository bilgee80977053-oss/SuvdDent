import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexora_dental_mobile/academic_main.dart';

void main() {
  test('Academic origin accepts only explicit, valid loopback HTTP ports', () {
    for (final value in [
      'http://localhost:7357/',
      'http://127.0.0.1:15432/demo/?clinic=1#top',
      'http://127.0.0.1:65535/',
      'http://localhost:1024/',
    ]) {
      expect(
        AcademicApiSettings.acceptsBrowserOrigin(Uri.parse(value)),
        isTrue,
        reason: value,
      );
    }
    for (final value in [
      'https://localhost:7357/',
      'http://localhost/',
      'http://localhost:443/',
      'http://localhost:65536/',
      'http://admin@localhost:7357/',
      'http://127.0.0.2:7357/',
      'http://localhost.example.invalid:7357/',
      'http://192.168.1.2:7357/',
    ]) {
      expect(
        AcademicApiSettings.acceptsBrowserOrigin(Uri.parse(value)),
        isFalse,
        reason: value,
      );
    }
  });

  test(
    'Loads same-origin config once and fixes API host to 127.0.0.1',
    () async {
      final requested = <http.Request>[];
      final client = MockClient((request) async {
        requested.add(request);
        return http.Response('{"webPort": 17357, "apiPort": 15018}', 200);
      });
      addTearDown(client.close);
      final settings = await AcademicApiSettings.load(
        Uri.parse('http://localhost:17357/demo?ignored=1#page'),
        client,
      );
      final request = requested.single;
      expect(request.method, 'GET');
      expect(
        request.url.toString(),
        'http://localhost:17357/suvddent-academic-config.json',
      );
      expect(request.followRedirects, isFalse);
      expect(request.headers['authorization'], isNull);
      expect(settings, isNotNull);
      expect(settings!.clinicId, 1);
      expect(settings.isAcademic, isTrue);
      expect(settings.webPort, 17357);
      expect(settings.baseUrl, 'http://127.0.0.1:15018');
      // The same settings cannot activate this HTTP mode on a native build.
      expect(settings.error, academicLaunchError);
    },
  );

  test('An invalid origin never requests configuration', () async {
    final client = MockClient((_) async {
      fail('Unapproved host must never be contacted');
    });
    addTearDown(client.close);
    expect(
      await AcademicApiSettings.load(
        Uri.parse('http://unapproved.example.invalid:17357/'),
        client,
      ),
      isNull,
    );
  });

  test(
    'Rejects missing, wrong-port, noninteger and oversized config',
    () async {
      final origin = Uri.parse('http://127.0.0.1:17357/');
      for (final value in [
        '{}',
        'null',
        '[15018,17357]',
        '<html>Fallback page</html>',
        '{"apiPort":15018,"webPort":7357}',
        '{"apiPort":17357,"webPort":17357}',
        '{"apiPort":1023,"webPort":17357}',
        '{"apiPort":65536,"webPort":17357}',
        '{"apiPort":15018.0,"webPort":17357}',
        '{"apiPort":15018e0,"webPort":17357}',
        '{"apiPort":015018,"webPort":17357}',
        '{"apiPort":15018,"webPort":17357,"webPort":17357}',
        '{"apiPort":"15018","webPort":17357}',
        '{"apiPort":15018,"webPort":17357,"baseUrl":"http://example.invalid"}',
        '{"apiPort":15018,"webPort":17357}${List.filled(256, ' ').join()}',
      ]) {
        final client = MockClient((_) async => http.Response(value, 200));
        expect(
          await AcademicApiSettings.load(origin, client),
          isNull,
          reason: value,
        );
        client.close();
      }
    },
  );

  test(
    'Missing config, redirect and transport errors never fall back',
    () async {
      final origin = Uri.parse('http://127.0.0.1:17357/');
      for (final status in [302, 404, 500]) {
        var requests = 0;
        final client = MockClient((request) async {
          requests += 1;
          expect(request.followRedirects, isFalse);
          return http.Response(
            '{"apiPort":15018,"webPort":17357}',
            status,
            headers: {'location': 'http://example.invalid/ignored'},
          );
        });
        expect(await AcademicApiSettings.load(origin, client), isNull);
        expect(requests, 1);
        client.close();
      }
      final client = MockClient(
        (_) async => throw http.ClientException('offline'),
      );
      addTearDown(client.close);
      expect(await AcademicApiSettings.load(origin, client), isNull);
    },
  );
}
