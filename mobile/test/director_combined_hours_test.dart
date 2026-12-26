import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexora_dental_mobile/live/director_catalog_api.dart';
import 'package:nexora_dental_mobile/live/director_catalog_screen.dart';

import 'director_catalog_test.dart' as fixture;

void main() {
  testWidgets('Overlap stays local, combined PUT preserves split hours and locks on conflict',
      (tester) async {
    const version = '12345678-1234-1234-1234-123456789abc';
    const morning = {'dayOfWeek': 1, 'startMinute': 540, 'endMinute': 720};
    const doctor = {
      'id': 20,
      'fullName': 'Туршилтын эмч',
      'specialty': 'Эмчилгээ',
      'practiceStartYear': 2019,
      'version': version,
      'biography': null,
      'photoPath': '/uploads/doctors/7/sample.png',
      'isPublished': false,
      'isActive': true,
      'workingHours': [
        morning,
        {'dayOfWeek': 1, 'startMinute': 780, 'endMinute': 1020},
      ],
    };
    final writes = <http.Request>[];
    final pending = Completer<http.Response>();
    final api = DirectorCatalogApi(fixture.settings, client: MockClient((r) async {
      if (r.method != 'GET' && r.url.path != '/api/Auth/login') {
        writes.add(r);
        return pending.future;
      }
      if (r.url.path == '/api/admin/Doctors') return fixture.reply([doctor]);
      return fixture.normal(r);
    }));
    await tester.pumpWidget(MaterialApp(
      home: DirectorCatalogScreen(settings: fixture.settings, api: api),
    ));
    Future<void> tap(String label) async {
      final target = find.text(label);
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.first, '99999999');
    await tester.enterText(fields.last, 'test-password');
    await tap('Захирлаар нэвтрэх');
    await tap('Эмчийн жагсаалт харах');
    await tap('Мэдээлэл, цагийг хамт засах');
    await tester.enterText(fields.first, 'Шүдний эмчилгээ');
    final afternoon = find.widgetWithText(TextFormField, 'Даваа · Эхлэх').last;
    await tester.ensureVisible(afternoon);
    await tester.enterText(afternoon, '11:30');
    await tap('Хамт хадгалах');
    expect(find.text('Ажлын цагууд давхцаж байна.'), findsOneWidget);
    expect(writes, isEmpty);

    await tester.ensureVisible(afternoon);
    await tester.enterText(afternoon, '13:30');
    await tap('Хамт хадгалах');
    final save = find.widgetWithText(FilledButton, 'Хамт хадгалах');
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    final request = writes.single;
    expect(request.method, 'PUT');
    expect(request.url.path, '/api/admin/Doctors/20/profile-and-hours');
    expect(request.headers['authorization'], 'Bearer director-only-token');
    expect(jsonDecode(utf8.decode(request.bodyBytes)), {
      'version': version,
      'profile': {
        'specialty': 'Шүдний эмчилгээ',
        'practiceStartYear': 2019,
        'biography': null,
        'photoPath': doctor['photoPath'],
      },
      'isPublished': false,
      'isActive': true,
      'intervals': [
        morning,
        {'dayOfWeek': 1, 'startMinute': 810, 'endMinute': 1020},
      ],
    });
    pending.complete(fixture.reply({}, 409));
    await tester.pumpAndSettle();
    expect(find.textContaining('Жагсаалтыг шинэчлээд'), findsOneWidget);
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    await tap('Болих');
    expect(writes, hasLength(1));
  });
}
