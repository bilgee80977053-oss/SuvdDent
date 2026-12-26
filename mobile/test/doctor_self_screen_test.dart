import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexora_dental_mobile/live/doctor_self_screen.dart';

import 'director_catalog_test.dart' as fixture;

const profile = {
  'id': 20,
  'fullName': 'Туршилтын эмч',
  'specialty': 'Шүдний эмчилгээ',
  'practiceStartYear': 2019,
  'isPublished': false,
  'isActive': true,
  'version': '12345678-1234-1234-1234-123456789abc',
  'workingHours': [
    {'dayOfWeek': 1, 'startMinute': 540, 'endMinute': 720},
    {'dayOfWeek': 1, 'startMinute': 810, 'endMinute': 1020},
  ],
};

void main() {
  testWidgets('Verified Doctor reads split hours, retries and drops late refresh on logout',
      (tester) async {
    final lateRead = Completer<http.Response>();
    final calls = <String>[];
    var identities = 0;
    var reads = 0;
    final client = MockClient((r) async {
      calls.add('${r.method} ${r.url.path}');
      if (r.url.path == '/api/Auth/login') {
        return fixture.reply({
          'token': 'synthetic-doctor-token',
          'userId': 9,
          'clinicId': 7,
          'role': 'Doctor',
          'fullName': 'Туршилтын эмч',
        });
      }
      expect(r.headers['authorization'], 'Bearer synthetic-doctor-token');
      expect(r.followRedirects, isFalse);
      expect(r.url.query, isEmpty);
      if (r.url.path == '/api/Auth/me') {
        return fixture.reply({
          'userId': '9',
          'clinicId': '7',
          'role': ++identities == 1 ? 'Patient' : 'Doctor',
        });
      }
      expect(r.url.path, '/api/Doctors/me');
      expect(r.headers['cache-control'], 'no-store');
      if (++reads == 1) return fixture.reply({}, 503);
      if (reads == 2) return fixture.reply(profile);
      return lateRead.future;
    });
    await tester.pumpWidget(MaterialApp(
      home: DoctorSelfScreen(settings: fixture.settings, client: client),
    ));
    Future<void> login() async {
      await tester.enterText(find.byType(TextFormField).first, 'doctor@example.invalid');
      await tester.enterText(find.byType(TextFormField).last, 'synthetic-password');
      await tester.tap(find.text('Эмчээр нэвтрэх'));
      await tester.pumpAndSettle();
    }

    await login();
    expect(reads, 0);
    expect(find.textContaining('Нэвтрэлт баталгаажаагүй'), findsOneWidget);
    await login();
    expect(find.text('Профайл, хуваарийг ачаалж чадсангүй.'), findsOneWidget);
    expect(find.text('Ажлын цаг тохируулаагүй байна.'), findsNothing);
    await tester.tap(find.text('Дахин оролдох'));
    await tester.pumpAndSettle();
    expect(find.text('Туршилтын эмч'), findsOneWidget);
    expect(find.text('Нийтлээгүй'), findsOneWidget);
    expect(find.text('Даваа'), findsOneWidget);
    expect(find.text('09:00–12:00\n13:30–17:00'), findsOneWidget);
    await tester.tap(find.text('Мэдээлэл шинэчлэх'));
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await tester.tap(find.byTooltip('Гарах'));
    await tester.pump();
    lateRead.complete(fixture.reply(profile));
    await tester.pumpAndSettle();
    expect(find.text('Туршилтын эмч'), findsNothing);
    expect(find.text('Эмчээр нэвтрэх'), findsOneWidget);
    expect(calls, [
      'POST /api/Auth/login', 'GET /api/Auth/me',
      'POST /api/Auth/login', 'GET /api/Auth/me',
      'GET /api/Doctors/me', 'GET /api/Doctors/me', 'GET /api/Doctors/me',
    ]);
  });

  testWidgets('Doctor rejects overlaps, saves adjacent shifts and explicitly reloads a conflict',
      (tester) async {
    final writes = <http.Request>[];
    var reads = 0;
    const current = '22345678-1234-1234-1234-123456789abc';
    const shifts = [
      {'dayOfWeek': 1, 'startMinute': 540, 'endMinute': 720},
      {'dayOfWeek': 1, 'startMinute': 720, 'endMinute': 1440},
    ];
    final client = MockClient((r) async {
      if (r.url.path == '/api/Auth/login') {
        return fixture.reply({
          'token': 'synthetic-doctor-token',
          'userId': 9,
          'clinicId': 7,
          'role': 'Doctor',
          'fullName': 'Туршилтын эмч',
        });
      }
      if (r.url.path == '/api/Auth/me') {
        return fixture.reply({'userId': '9', 'clinicId': '7', 'role': 'Doctor'});
      }
      if (r.method == 'GET') {
        expect(r.url.path, '/api/Doctors/me');
        if (++reads == 1) return fixture.reply(profile);
        return fixture.reply({...profile, 'version': current});
      }
      writes.add(r);
      if (writes.length == 1) return fixture.reply({}, 409);
      return fixture.reply({
        ...profile,
        'version': '32345678-1234-1234-1234-123456789abc',
        'workingHours': shifts,
      });
    });
    await tester.pumpWidget(MaterialApp(
      home: DoctorSelfScreen(settings: fixture.settings, client: client),
    ));
    Future<void> tap(String label) async {
      final target = find.text(label);
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tester.enterText(find.byType(TextFormField).first, 'doctor@example.invalid');
    await tester.enterText(find.byType(TextFormField).last, 'synthetic-password');
    await tap('Эмчээр нэвтрэх');
    await tap('Ажлын хуваарь засах');
    final monday = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    ).first;
    await tester.enterText(monday, '09:00-12:00\n11:59-24:00');
    await tap('Хуваарь хадгалах');
    expect(find.textContaining('Ажлын цаг давхцаж байна.'), findsOneWidget);
    expect(writes, isEmpty);
    await tester.enterText(monday, '09:00-12:00\n12:00-24:00');
    await tap('Хуваарь хадгалах');
    expect(reads, 1);
    expect(writes, hasLength(1));
    expect(find.text('Ажлын хуваарь засах'), findsNothing);
    await tap('Хуваарийг дахин унших');
    expect(reads, 2);
    expect(writes, hasLength(1));
    await tap('Ажлын хуваарь засах');
    await tester.enterText(monday, '09:00-12:00\n12:00-24:00');
    await tap('Хуваарь хадгалах');
    expect(find.text('09:00–12:00\n12:00–24:00'), findsOneWidget);
    expect(writes, hasLength(2));
    for (final (index, request) in writes.indexed) {
      expect(request.method, 'PUT');
      expect(request.url.path, '/api/Doctors/me/working-hours');
      expect(request.url.query, isEmpty);
      expect(request.headers['authorization'], 'Bearer synthetic-doctor-token');
      expect(jsonDecode(request.body), {
        'version': index == 0 ? profile['version'] : current,
        'intervals': shifts,
      });
    }
  });
}
