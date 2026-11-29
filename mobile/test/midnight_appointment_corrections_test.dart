import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:nexora_dental_mobile/functional_main.dart';
import 'package:nexora_dental_mobile/live/clinical_service_details.dart';
import 'package:nexora_dental_mobile/live/appointment_detail_screen.dart';
import 'package:nexora_dental_mobile/live/live_patient_flow.dart';
import 'package:nexora_dental_mobile/live/dental_knowledge.dart';
import 'package:nexora_dental_mobile/live/models.dart';
import 'package:nexora_dental_mobile/live/reschedule_appointment_screen.dart';

import 'live_api_test.dart' as fixture;

final _settings = FunctionalLocalApiSettings.fromBrowserUri(
  Uri.parse('https://localhost:7235/'),
)!;

http.Response _functional(http.Request request) => switch (request.url.path) {
  '/api/Auth/login' => fixture.response({...fixture.authJson, 'clinicId': 1}),
  '/api/Auth/me' => fixture.response({
    'userId': '9',
    'name': 'Тест',
    'role': 'Patient',
    'clinicId': '1',
  }),
  _ => fixture.standard(request),
};

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _login(
  WidgetTester tester,
  http.Response Function(http.Request) handler,
) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: LivePatientFlow(
        settings: _settings,
        api: fixture.makeApi(handler, apiSettings: _settings),
        landOnHomeAfterLogin: true,
      ),
    ),
  );
  await _tap(tester, find.widgetWithText(FilledButton, 'Үргэлжлүүлэх'));
  await _tap(tester, find.widgetWithText(FilledButton, 'Эхлэх'));
  final fields = find.byType(TextFormField);
  await tester.enterText(fields.at(0), 'synthetic@example.invalid');
  await tester.enterText(fields.at(1), 'synthetic-password');
  await _tap(tester, find.widgetWithText(FilledButton, 'Нэвтрэх'));
}

void main() {
  test('clinical descriptions do not confuse examination or cleaning', () {
    expect(
      DentalKnowledge.forService('Шүд, буйлны үзлэг').name,
      'Шүд, буйлны үзлэг',
    );
    expect(
      DentalKnowledge.forService('Шүдний чулуу авах').name,
      'Шүдний чулуу, өнгөр цэвэрлэгээ',
    );
    expect(DentalKnowledge.forService('Шүд авах').name, 'Шүд авах');
  });

  test(
    'educational treatments use exact known names or unique aliases only',
    () {
      BookingService service(int id, String name) => BookingService.fromJson({
        ...fixture.serviceJson,
        'id': id,
        'name': name,
      });
      final actual = service(71, 'Ерөнхий үзлэг');
      final child = service(72, 'Хүүхдийн шүдний үзлэг');
      final unrelated = service(73, 'Шүдний өөр эмчилгээ');
      expect(
        ClinicalServiceDetails.catalogMatch('Шүдний үзлэг', [actual, child]),
        same(actual),
      );
      expect(
        ClinicalServiceDetails.catalogMatch('Шүдний үзлэг', [child]),
        isNull,
      );
      expect(
        ClinicalServiceDetails.catalogMatch('Цоорлын эмчилгээ', [unrelated]),
        isNull,
      );
      expect(
        ClinicalServiceDetails.catalogMatch('Шүдний үзлэг', [
          actual,
          service(74, 'Анхан шатны үзлэг'),
        ]),
        isNull,
      );
      expect(
        ClinicalServiceDetails.catalogMatch('Хүүхдийн шүдний үзлэг', [
          actual,
          child,
        ]),
        same(child),
      );
    },
  );

  testWidgets('Home treatment books an actual service straight to doctors', (
    tester,
  ) async {
    final reads = <String>[];
    var writes = 0;
    await _login(tester, (request) {
      if (request.url.path == '/api/appointments') writes++;
      if (request.url.path == '/api/appointments/services') {
        return fixture.response([
          {...fixture.serviceJson, 'id': 71, 'name': 'Ерөнхий үзлэг'},
          {...fixture.serviceJson, 'id': 72, 'name': 'Хүүхдийн шүдний үзлэг'},
        ]);
      }
      if (request.url.path == '/api/appointments/doctors') {
        reads.add(request.url.queryParameters['serviceId']!);
      }
      return _functional(request);
    });
    await _tap(tester, find.text('Үзлэг'));
    await _tap(tester, find.text('Эмчилгээний цаг захиалах'));
    expect(reads, ['71']);
    expect(find.text('Эмч сонгох'), findsOneWidget);
    expect(find.text('Тест эмч'), findsOneWidget);
    expect(find.text('Сонгосон үйлчилгээ: Ерөнхий үзлэг'), findsOneWidget);
    expect(writes, 0);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  for (final home in [true, false]) {
    testWidgets('confirmed reschedule success navigates once (home=$home)', (
      tester,
    ) async {
      var posts = 0, historyReads = 0;
      final source = fixture.appointmentJson;
      await _login(tester, (request) {
        final path = request.url.path;
        if (path == '/api/appointments/me') {
          historyReads++;
          return fixture.response({
            'page': 1,
            'pageSize': 20,
            'items': [source],
          });
        }
        if (path == '/api/appointments/41') return fixture.response(source);
        if (path.endsWith('/reschedule-slots')) {
          final date = request.url.queryParameters['date'];
          return fixture.response({
            'date': date,
            'timeZoneId': 'Asia/Ulaanbaatar',
            'slots': [
              {'startUtc': '${date}T01:30:00Z', 'endUtc': '${date}T02:00:00Z'},
            ],
          });
        }
        if (path.endsWith('/reschedule')) {
          posts++;
          final start = DateTime.parse(
            jsonDecode(request.body)['startUtc'] as String,
          );
          final end = start.add(const Duration(minutes: 30));
          return fixture.response({
            ...source,
            'id': 42,
            'startUtc': start.toIso8601String(),
            'endUtc': end.toIso8601String(),
            'occupiedStartUtc': start.toIso8601String(),
            'occupiedEndUtc': end.toIso8601String(),
          });
        }
        return _functional(request);
      });
      await _tap(tester, find.byTooltip('Миний захиалгууд'));
      if (home) {
        await _tap(tester, find.text('Захиалгын дэлгэрэнгүй харах'));
      }
      await _tap(
        tester,
        find.widgetWithText(
          home ? FilledButton : OutlinedButton,
          'Захиалгын цаг шилжүүлэх',
        ),
      );
      final slot = find.widgetWithText(OutlinedButton, '09:30');
      await tester.scrollUntilVisible(slot, 200);
      await _tap(tester, slot);
      expect(find.text('Таны захиалга баталгаажлаа!'), findsNothing);
      await _tap(
        tester,
        find.widgetWithText(FilledButton, 'Шинэ цаг баталгаажуулах'),
      );
      expect(find.text('Таны захиалга баталгаажлаа!'), findsOneWidget);
      expect(find.text('Та нүүр хэсэг рүү буцах уу?'), findsOneWidget);
      await _tap(
        tester,
        find.text(home ? 'Нүүр хэсэг рүү буцах' : 'Миний цагуудыг харах'),
      );
      expect(find.byType(RescheduleAppointmentScreen), findsNothing);
      expect(find.byType(AppointmentDetailScreen), findsNothing);
      expect(
        find.text(
          home
              ? 'Сайн байна уу!'
              : 'Өмнөх болон удахгүй болох захиалгаа эндээс харна уу.',
        ),
        findsOneWidget,
      );
      expect(posts, 1);
      expect(historyReads, home ? 2 : 3);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('fresh detail cancellation requires confirmation and refreshes', (
    tester,
  ) async {
    var writes = 0;
    var detailReads = 0;
    bool canceled = false;
    Map<String, Object?> appointment() => {
      ...fixture.appointmentJson,
      if (canceled) 'status': 'Cancelled',
    };
    await _login(tester, (request) {
      final path = request.url.path;
      if (path == '/api/appointments/41') {
        detailReads++;
        expect(request.method, 'GET');
        return fixture.response(appointment());
      }
      if (path == '/api/appointments/41/cancel') {
        writes++;
        expect(request.method, 'POST');
        canceled = true;
        return fixture.response(appointment());
      }
      if (path == '/api/appointments/me') {
        return fixture.response({
          'page': 1,
          'pageSize': 20,
          'items': [appointment()],
        });
      }
      return _functional(request);
    });
    await _tap(tester, find.byTooltip('Миний захиалгууд'));
    await _tap(tester, find.text('Захиалгын дэлгэрэнгүй харах'));
    await _tap(tester, find.widgetWithText(TextButton, 'Захиалга цуцлах'));
    expect(find.text('Захиалга цуцлах уу?'), findsOneWidget);
    await _tap(tester, find.widgetWithText(TextButton, 'Буцах'));
    expect(writes, 0);
    expect(detailReads, 1);
    await _tap(tester, find.widgetWithText(TextButton, 'Захиалга цуцлах'));
    await _tap(tester, find.widgetWithText(FilledButton, 'Тийм, цуцлах'));
    expect(writes, 1);
    expect(detailReads, 2);
    expect(find.byType(AppointmentDetailScreen), findsOneWidget);
    expect(find.text('Цуцалсан захиалга'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Захиалга цуцлах'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
