import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:nexora_dental_mobile/live/dental_api.dart';
import 'package:nexora_dental_mobile/live/director_catalog_api.dart';
import 'package:nexora_dental_mobile/live/models.dart';

import '../test/director_catalog_test.dart' as fixture;
import '../test/director_directory_test.dart' show profile;

void main() {
  test('Director rejects wrong profile and skips inactive assignments', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async {
      await server.close(force: true);
    });
    final reads = <String>[];
    server.listen((request) async {
      await request.drain<void>();
      final path = request.uri.path;
      final http.Response result;
      if (path.startsWith('/api/admin/')) {
        reads.add('${request.method} $path');
        expect(request.headers.value('authorization'), 'Bearer director-only-token');
        expect(request.headers.value('cache-control'), 'no-store');
        result = fixture.reply({...profile, 'isActive': false});
      } else {
        result = fixture.normal(http.Request(request.method, request.uri));
      }
      request.response
        ..statusCode = result.statusCode
        ..headers.contentType = ContentType.json
        ..add(result.bodyBytes);
      await request.response.close();
    });
    final api = DirectorCatalogApi(
      ApiSettings(baseUrl: 'http://127.0.0.1:${server.port}', clinicId: 7),
      client: IOClient(HttpClient()..findProxy = (_) => 'DIRECT'),
    );
    addTearDown(api.close);
    await api.login('99999999', 'test-password');
    await expectLater(api.doctorOverview(21), throwsA(isA<ApiFailure>()));
    final result = await api.doctorOverview(20);
    expect(result.profile.isActive, isFalse);
    expect(result.links, isNull);
    api.logout();
    await expectLater(api.doctorOverview(20), throwsA(isA<ApiFailure>()));
    expect(reads, ['GET /api/admin/Doctors/21', 'GET /api/admin/Doctors/20']);
  });
}
