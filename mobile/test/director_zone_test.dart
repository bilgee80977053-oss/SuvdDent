import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexora_dental_mobile/live/director_catalog_screen.dart';

import 'director_catalog_test.dart' as fixture;

void main() {
  testWidgets('Director reviews server zone and reloads after conflict without replay',
      (tester) async {
    const versions = [
      '11111111-1111-1111-1111-111111111111',
      '22222222-2222-2222-2222-222222222222',
      '33333333-3333-3333-3333-333333333333',
    ];
    var reads = 0;
    final writes = <Object?>[];
    final api = fixture.makeApi((r) {
      if (!r.url.path.startsWith('/api/Clinic/me/')) return fixture.normal(r);
      expect(r.headers['authorization'], 'Bearer director-only-token');
      expect(r.headers['cache-control'], 'no-store');
      expect(r.followRedirects, isFalse);
      expect(r.url.query, isEmpty);
      if (r.method == 'GET') {
        expect(r.url.path, '/api/Clinic/me/location');
        reads++;
      } else {
        expect(r.method, 'POST');
        expect(r.url.path, '/api/Clinic/me/timezone-confirmation');
        writes.add(jsonDecode(r.body));
        if (writes.length == 1) return fixture.reply({}, 409);
      }
      final confirmed = writes.length == 2;
      return fixture.reply({
        'countryCode': 'MN',
        'provinceOrCapitalCode': '11',
        'soumOrDistrictCode': '1101',
        'addressLine': 'Synthetic address $reads',
        'candidateTimeZoneId': 'Asia/Ulaanbaatar',
        'suggestedTimeZoneId': 'Asia/Ulaanbaatar',
        'effectiveTimeZoneId': confirmed ? 'Asia/Ulaanbaatar' : null,
        'timeZoneStatus': confirmed ? 1 : 0,
        'version': versions[confirmed ? 2 : reads - 1],
      });
    });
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

    await tester.enterText(find.byType(TextFormField).first, '99999999');
    await tester.enterText(find.byType(TextFormField).last, 'test-password');
    await tap('Захирлаар нэвтрэх');
    expect(reads, 0);
    await tap('Эмнэлгийн байршил, цагийн бүс');
    const confirm = 'Цагийн бүс баталгаажуулах';
    await tap(confirm);
    await tap('Болих');
    expect(writes, isEmpty);
    await tap(confirm);
    await tap('Батлах');
    expect(find.text(confirm), findsNothing);
    await tap('Байршлыг дахин унших');
    expect(writes, hasLength(1));
    expect(find.text('Synthetic address 2'), findsOneWidget);
    await tap(confirm);
    await tap('Батлах');
    expect(writes, [
      for (final version in versions.take(2))
        {'version': version, 'timeZoneId': 'Asia/Ulaanbaatar'},
    ]);
    expect(find.text('Баталгаажсан цагийн бүс: Asia/Ulaanbaatar'), findsOneWidget);
    expect(find.text(confirm), findsNothing);
    await tester.tap(find.byTooltip('Гарах'));
    await tester.pumpAndSettle();
    expect(find.text('Synthetic address 2'), findsNothing);
  });
}
