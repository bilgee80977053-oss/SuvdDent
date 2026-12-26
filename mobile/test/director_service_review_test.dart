import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:nexora_dental_mobile/live/director_catalog_screen.dart';

import 'director_catalog_test.dart' as fixture;

void main() {
  testWidgets('Director checks a changed tariff before explicitly saving a revised price',
      (tester) async {
    final writes = <http.Request>[];
    var reads = 0;
    final api = fixture.makeApi((request) {
      if (request.url.path == '/api/Auth/login') return fixture.normal(request);
      if (request.method != 'GET') writes.add(request);
      final latest = {
        ...fixture.service,
        'minPrice': writes.isEmpty ? 12000 : writes.length == 1 ? 12500 : 13000,
        'name': writes.isEmpty ? fixture.service['name']
            : writes.length == 1 ? '  Шинэ нэр  ' : 'Шинэ нэр',
        'maxPrice': writes.length == 1 ? null : 16000,
        'description': writes.length == 1 ? '  Шинэ тайлбар  ' : 'Шинэ тайлбар',
      };
      if (request.url.path == '/api/admin/services/3') {
        if (request.method == 'GET') {
          expect(request.headers['authorization'], 'Bearer director-only-token');
          expect(request.headers['cache-control'], 'no-store');
          expect(request.followRedirects, isFalse);
          if (++reads == 1) return fixture.reply({}, 503);
        }
        if (request.method == 'PUT' && writes.length == 1) {
          return fixture.reply({}, 409);
        }
        return fixture.reply(latest);
      }
      if (request.url.path == '/api/admin/services' && writes.isNotEmpty) {
        return fixture.reply([latest]);
      }
      return fixture.normal(request);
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

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.first, '99999999');
    await tester.enterText(fields.last, 'test-password');
    await tap('Захирлаар нэвтрэх');
    await tap('Засах');
    final price = fields.at(2);
    await tester.enterText(price, '11000');
    await tap('Хадгалах');
    expect(writes, isEmpty);
    await tap('Дахин шалгах');
    expect(find.text('11000'), findsOneWidget);
    expect(find.text('Хадгалах'), findsNothing);
    await tap('Серверийн утгыг авах');
    expect(find.text('12000'), findsOneWidget);
    expect(find.text('Шинэ тайлбар'), findsOneWidget);
    expect(writes, isEmpty);
    await tester.enterText(price, '13000');
    await tap('Хадгалах');
    expect(reads, 3);
    expect(writes.single.method, 'PUT');
    expect(writes.single.url.path, '/api/admin/services/3');
    expect(jsonDecode(utf8.decode(writes.single.bodyBytes)), {
      'name': fixture.service['name'],
      'description': 'Шинэ тайлбар',
      'minPrice': 13000,
      'maxPrice': 16000,
      'aftercareText': null,
      'expected': {
        'name': fixture.service['name'],
        'description': 'Шинэ тайлбар',
        'minPrice': 12000,
        'maxPrice': 16000,
        'aftercareText': null,
        'isActive': true,
      },
    });
    expect(find.text('13000'), findsOneWidget);
    expect(find.text('Хадгалах'), findsNothing);
    await tap('Дахин шалгах');
    expect(reads, 4);
    expect(writes, hasLength(1));
    expect(find.text('13000'), findsOneWidget);
    await tap('Серверийн утгыг авах');
    expect(find.text('12500'), findsOneWidget);
    expect(writes, hasLength(1));
    await tester.enterText(price, '13000');
    await tester.enterText(fields.at(3), '16000');
    await tap('Хадгалах');
    expect(reads, 5);
    expect(writes, hasLength(2));
    expect(writes.last.method, 'PUT');
    expect(writes.last.url.path, '/api/admin/services/3');
    expect(jsonDecode(utf8.decode(writes.last.bodyBytes)), {
      'name': 'Шинэ нэр',
      'description': 'Шинэ тайлбар',
      'minPrice': 13000,
      'maxPrice': 16000,
      'aftercareText': null,
      'expected': {
        'name': '  Шинэ нэр  ',
        'description': '  Шинэ тайлбар  ',
        'minPrice': 12500,
        'maxPrice': null,
        'aftercareText': null,
        'isActive': true,
      },
    });
    expect(find.text('13000–16000 ₮'), findsOneWidget);
  });
}
