import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexora_dental_mobile/live/director_catalog_screen.dart';

import 'director_catalog_test.dart' as fixture;

const profile = {
  'id': 20,
  'fullName': 'Бүртгэлтэй эмч',
  'specialty': 'Шүдний эмчилгээ',
  'practiceStartYear': 2019,
  'version': '12345678-1234-1234-1234-123456789abc',
  'biography': 'Туршилтын танилцуулга',
  'photoPath': null,
  'isPublished': false,
  'isActive': true,
  'workingHours': [],
};

void main() {
  testWidgets('Director retries roster, filters and reads consistent services',
      (tester) async {
    var loads = 0;
    var links = 0;
    final writes = <String>[];
    final api = fixture.makeApi((request) {
      final path = request.url.path;
      if (request.method != 'GET') writes.add(path);
      if (path == '/api/admin/Doctors') {
        if (++loads == 1) return fixture.reply({}, 503);
        return fixture.reply([
          {...profile, 'biography': null},
          {...profile, 'id': 21, 'fullName': 'Өөр эмч', 'specialty': 'Гажиг засал'},
        ]);
      }
      if (path == '/api/admin/Doctors/20') return fixture.reply(profile);
      if (path == '/api/admin/Doctors/20/services') {
        if (++links == 3) return fixture.reply({}, 401);
        return fixture.reply({
          'doctorProfileId': 20,
          'version': links == 1 ? 'changed' : profile['version'],
          'services': [
            {
              'serviceId': 3,
              'durationMinutes': 30,
              'bufferBeforeMinutes': 5,
              'bufferAfterMinutes': 10,
              'isActive': true,
            },
          ],
        });
      }
      return fixture.normal(request);
    });
    Future<void> tap(String label) async {
      final target = find.text(label);
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(MaterialApp(
      home: DirectorCatalogScreen(settings: fixture.settings, api: api),
    ));
    await tester.enterText(find.byType(TextFormField).first, '99999999');
    await tester.enterText(find.byType(TextFormField).last, 'test-password');
    await tap('Захирлаар нэвтрэх');
    await tap('Эмчийн жагсаалт харах');
    expect(find.text('Эмчийн жагсаалтыг ачаалж чадсангүй.'), findsOneWidget);
    await tap('Эмчийн жагсаалтыг дахин ачаалах');
    expect(find.text('Өөр эмч'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'xyz');
    await tester.pumpAndSettle();
    expect(find.text('Хайлттай тохирох эмч олдсонгүй.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'ШҮДНИЙ');
    await tester.pumpAndSettle();
    expect(find.text('Өөр эмч'), findsNothing);
    await tap('Профайл ба үйлчилгээ');
    expect(find.text('Туршилтын танилцуулга'), findsNothing);
    expect(find.textContaining('30 минут ·'), findsNothing);
    await tap('Дахин оролдох');
    expect(find.text('Туршилтын танилцуулга'), findsOneWidget);
    expect(find.text('30 минут · Өмнө 5 мин, дараа 10 мин'), findsOneWidget);
    await tap('Дэлгэрэнгүйг шинэчлэх');
    expect(find.text('Захирлаар нэвтрэх'), findsOneWidget);
    expect(find.text('Туршилтын танилцуулга'), findsNothing);
    expect(find.text('Бүртгэлтэй эмч'), findsNothing);
    expect(loads, 2);
    expect(links, 3);
    expect(writes, ['/api/Auth/login']);
  });
}
