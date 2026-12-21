import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:nexora_dental_mobile/app/app_theme.dart';
import 'package:nexora_dental_mobile/app/clinical_widgets.dart' show ClinicalCalendarPicker;
import 'package:nexora_dental_mobile/app/nexora_app.dart';
import 'package:nexora_dental_mobile/live/dental_api.dart' show DentalApi, calendarDate;
import 'package:nexora_dental_mobile/live/live_patient_flow.dart';
import 'package:nexora_dental_mobile/live/live_presentation.dart';
import 'package:nexora_dental_mobile/live/models.dart';

import 'cancellation_test.dart' show openHistory;
import 'live_api_test.dart' as fixtures;

Future<void> press(WidgetTester tester, String label) async {
  final target = find.widgetWithText(FilledButton, label);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> login(WidgetTester tester, {DentalApi? api}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light,
      home: LivePatientFlow(
        settings: fixtures.settings,
        api: api ?? fixtures.makeApi(fixtures.standard),
      ),
    ),
  );
  await press(tester, 'Цаг сонгох');
  await tester.enterText(
    find.byType(TextFormField).at(0),
    'synthetic@example.invalid',
  );
  await tester.enterText(
    find.byType(TextFormField).at(1),
    'synthetic-password',
  );
  await press(tester, 'Нэвтрэх');
}

String title(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const ValueKey('screen-title'))).data!;

void main() {
  for (final width in [320.0, 1280.0]) {
    testWidgets('DEMO complete walkthrough fits at $width', (tester) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(const NexoraDentalApp());
      Future<void> tapKey(String key) async {
        final target = find.byKey(ValueKey(key));
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      await tapKey('clinic-101');
      await tapKey('continue-button');
      await tapKey('continue-button');
      await tapKey('continue-button');
      await tapKey('continue-button');
      await tapKey('service-51');
      await tapKey('continue-button');
      await tapKey('doctor-31');
      await tapKey('continue-button');
      await tapKey('slot-1');
      await tapKey('continue-button');
      await tapKey('continue-button');
      expect(
        find.text('Цаг захиалга үүсгээгүй. Имэйл илгээгээгүй.'),
        findsOneWidget,
      );
    });
  }

  for (final width in [320.0, 390.0, 1280.0]) {
    testWidgets(
      'History is separate and back preserves booking stage at $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await login(tester);
        expect(title(tester), 'Нэвтрэлт амжилттай');
        await tester.tap(find.byTooltip('Миний захиалгууд'));
        await tester.pumpAndSettle();
        expect(title(tester), 'Миний захиалгууд');
        expect(find.textContaining('АЛХАМ'), findsNothing);
        expect(find.text('Имэйл баталгаажуулалт'), findsNothing);
        for (final label in [
          'Захиалгын дугаар: №41',
          'Захиалгын төлөв',
          'Эмч',
          'Үйлчилгээ',
          'Огноо',
          'Эхлэх цаг',
          'Дуусах цаг',
        ]) {
          expect(find.text(label), findsOneWidget);
        }
        expect(
          find.text('Эмчийн нэр ирээгүй. Эмнэлгээс лавлана уу.'),
          findsOneWidget,
        );
        expect(
          find.text('Үйлчилгээний нэр ирээгүй. Эмнэлгээс лавлана уу.'),
          findsOneWidget,
        );
        expect(find.text('09:00'), findsOneWidget);
        expect(find.text('09:30'), findsOneWidget);
        expect(find.textContaining('2030 он'), findsOneWidget);
        expect(find.textContaining('T01:00'), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.tap(find.byTooltip('Буцах'));
        await tester.pumpAndSettle();
        expect(title(tester), 'Нэвтрэлт амжилттай');
        await press(tester, 'Миний профайлыг авах');
        await press(tester, 'Үйлчилгээ авах');
        await tester.tap(find.text('Тест үйлчилгээ'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Энэ үйлчилгээгээр цаг захиалах'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Миний захиалгууд'));
        await tester.pumpAndSettle();
        expect(title(tester), 'Миний захиалгууд');
        expect(find.text('Үйлчилгээ сонгох'), findsNothing);
        expect(find.text('Тест үйлчилгээ'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(title(tester), 'Эмч сонгох');
        expect(find.text('Сонгосон үйлчилгээ: Тест үйлчилгээ'), findsOneWidget);
        await tester.tap(find.byTooltip('Миний захиалгууд'));
        await tester.pumpAndSettle();
        await press(tester, 'Захиалгын алхам руу буцах');
        expect(title(tester), 'Эмч сонгох');
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Slot read failures keep the chosen day until a successful empty retry',
    (tester) async {
      final reads = <Uri>[];
      var writes = 0;
      final api = fixtures.makeApi((request) {
        if (request.method != 'GET' && request.url.path != '/api/Auth/login') {
          writes++;
        }
        if (request.url.path == '/api/appointments/slots') {
          reads.add(request.url);
          if (reads.length == 2) throw TimeoutException('synthetic');
          if (reads.length == 3) return fixtures.response({}, 503);
          if (reads.length == 4) {
            return fixtures.response({
              'date': request.url.queryParameters['date'],
              'timeZoneId': 'Asia/Ulaanbaatar',
              'slots': [],
            });
          }
        }
        return fixtures.standard(request);
      });
      await login(tester, api: api);
      await press(tester, 'Миний профайлыг авах');
      await press(tester, 'Үйлчилгээ авах');
      await tester.tap(find.text('Тест үйлчилгээ'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Энэ үйлчилгээгээр цаг захиалах'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Тест эмч'));
      await tester.pumpAndSettle();
      await press(tester, 'Огноо, цаг сонгох');
      expect(find.text('09:00'), findsOneWidget);
      final calendar = find.byType(ClinicalCalendarPicker);
      final today = tester.widget<ClinicalCalendarPicker>(calendar).currentDay;
      final next = DateTime.utc(today.year, today.month, today.day + 2);
      final day = find.descendant(of: calendar, matching: find.text('${next.day}'));
      await tester.ensureVisible(day);
      await tester.pumpAndSettle();
      await tester.tap(day);
      await tester.pumpAndSettle();

      final error = find.textContaining('Боломжит цагийг ачаалж чадсангүй');
      final empty = find.text('Энэ өдөр боломжит цаг алга. Өөр огноо сонгоно уу.');
      for (final count in [2, 3]) {
        expect(reads, hasLength(count));
        expect(reads.last.queryParameters['date'], calendarDate(next));
        expect(find.text(LiveLabels.date(calendarDate(next))), findsOneWidget);
        expect(error, findsOneWidget);
        expect(empty, findsNothing);
        expect(find.text('09:00'), findsNothing);
        final review = find.widgetWithText(FilledButton, 'Захиалгыг хянах');
        expect(tester.widget<FilledButton>(review).onPressed, isNull);
        await press(tester, 'Боломжит цагийг шинэчлэх');
      }
      expect(reads.skip(1), List.filled(3, reads[1]));
      expect(writes, 0);
      expect(error, findsNothing);
      expect(empty, findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Catalog retries keep the chosen service after offline and doctor 503',
    (tester) async {
      var serviceReads = 0, writes = 0;
      final doctorQueries = <String?>[];
      final api = fixtures.makeApi((request) {
        if (request.method != 'GET' && request.url.path != '/api/Auth/login') {
          writes++;
        }
        if (request.url.path == '/api/appointments/services') {
          serviceReads++;
          if (serviceReads == 1) throw http.ClientException('synthetic');
        }
        if (request.url.path == '/api/appointments/doctors') {
          doctorQueries.add(request.url.queryParameters['serviceId']);
          if (doctorQueries.length == 1) return fixtures.response({}, 503);
        }
        return fixtures.standard(request);
      });
      await login(tester, api: api);
      await press(tester, 'Миний профайлыг авах');
      await press(tester, 'Үйлчилгээ авах');
      expect(serviceReads, 1);
      expect(doctorQueries, isEmpty);
      expect(find.textContaining('Интернэт холболтоо шалгаад'), findsOneWidget);
      expect(find.textContaining('CORS'), findsNothing);

      await press(tester, 'Үйлчилгээ авах');
      expect(serviceReads, 2);
      expect(find.textContaining('Интернэт холболтоо шалгаад'), findsNothing);
      await tester.tap(find.text('Тест үйлчилгээ'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Энэ үйлчилгээгээр цаг захиалах'));
      await tester.pumpAndSettle();
      final selected = find.text('Сонгосон үйлчилгээ: Тест үйлчилгээ');
      final error = find.textContaining('Эмчийн жагсаалтыг ачаалж чадсангүй');
      expect(selected, findsOneWidget);
      expect(error, findsOneWidget);
      expect(find.textContaining('Имэйл илгээх тохиргоог'), findsNothing);
      expect(doctorQueries, ['3']);

      await press(tester, 'Сонгосон үйлчилгээгээр үргэлжлүүлэх');
      expect(doctorQueries, ['3', '3']);
      expect(serviceReads, 2);
      expect(writes, 0);
      expect(selected, findsOneWidget);
      expect(error, findsNothing);
      expect(find.text('Тест эмч'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'History shows a failed previous page and keeps page two until retry',
    (tester) async {
      Json appointment(int day) {
        final date = calendarDate(DateTime.utc(2030, 1, day));
        return {
          ...fixtures.appointmentJson,
          'id': 40 + day,
          'startUtc': '${date}T01:00:00Z',
          'endUtc': '${date}T01:30:00Z',
          'occupiedStartUtc': '${date}T01:00:00Z',
          'occupiedEndUtc': '${date}T01:30:00Z',
        };
      }

      final pages = <int>[];
      var writes = 0;
      await openHistory(tester, (request) {
        if (request.method != 'GET' && request.url.path != '/api/Auth/login') {
          writes++;
        }
        if (request.url.path != '/api/appointments/me') {
          return fixtures.standard(request);
        }
        final page = int.parse(request.url.queryParameters['page']!);
        pages.add(page);
        if (pages.length == 3) return fixtures.response({}, 503);
        return fixtures.response({
          'page': page,
          'pageSize': 20,
          'items': page == 1
              ? List.generate(20, (index) => appointment(22 - index))
              : [appointment(2), appointment(1)],
        });
      });

      await press(tester, 'Дараагийн хуудас');
      expect(find.text('Хуудас 2').hitTestable(), findsOneWidget);
      await press(tester, 'Өмнөх хуудас');
      final error = find.textContaining('Захиалгын жагсаалтыг ачаалж чадсангүй');
      expect(error.hitTestable(), findsOneWidget);
      expect(find.text('Хуудас 2'), findsOneWidget);
      expect(find.text('Захиалгын дугаар: №42'), findsOneWidget);
      expect(find.text('Энэ хуудсанд захиалга алга.'), findsNothing);
      expect(pages, [1, 2, 1]);

      await press(tester, 'Өмнөх хуудас');
      expect(pages, [1, 2, 1, 1]);
      expect(writes, 0);
      expect(error, findsNothing);
      expect(find.text('Хуудас 1').hitTestable(), findsOneWidget);
      expect(find.text('Захиалгын дугаар: №62'), findsOneWidget);
      expect(find.text('Захиалгын дугаар: №42'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'History pagination keeps server page size and requests next/previous pages',
    (tester) async {
      final pages = <int>[];
      final api = fixtures.makeApi((request) {
        if (request.url.path == '/api/appointments/me') {
          final page = int.parse(request.url.queryParameters['page']!);
          pages.add(page);
          return fixtures.response({
            'page': page,
            'pageSize': 1,
            'items': [fixtures.appointmentJson],
          });
        }
        return fixtures.standard(request);
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: LivePatientFlow(settings: fixtures.settings, api: api),
        ),
      );
      await press(tester, 'Цаг сонгох');
      await tester.enterText(
        find.byType(TextFormField).at(0),
        'synthetic@example.invalid',
      );
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'synthetic-password',
      );
      await press(tester, 'Нэвтрэх');
      await tester.tap(find.byTooltip('Миний захиалгууд'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Өмнөх хуудас'),
            )
            .onPressed,
        isNull,
      );
      await press(tester, 'Дараагийн хуудас');
      expect(find.text('Хуудас 2'), findsOneWidget);
      await press(tester, 'Өмнөх хуудас');
      expect(pages, [1, 2, 1]);
      expect(tester.takeException(), isNull);
    },
  );

  for (final width in [320.0, 1280.0]) {
    testWidgets('Large text cards and time summary fit at $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: MediaQuery(
            data: MediaQueryData(
              size: Size(width, 800),
              textScaler: const TextScaler.linear(1.6),
            ),
            child: Scaffold(
              body: SingleChildScrollView(
                child: Column(
                  children: [
                    AppointmentDetailsCard(
                      appointment: Appointment.fromJson(
                        fixtures.appointmentJson,
                      ),
                      doctorName: 'Туршилтын урт нэртэй эмч',
                      serviceName: 'Туршилтын урт нэртэй үйлчилгээ',
                    ),
                    BookingTimeSummary(
                      slot: BookingSlot.fromJson(fixtures.slotJson),
                      date: '2030-01-02',
                      timeZoneId: 'Asia/Ulaanbaatar',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Туршилтын урт нэртэй эмч'), findsOneWidget);
      expect(find.text('30 минут'), findsOneWidget);
      expect(find.text('Сонгосон огноо'), findsOneWidget);
      expect(find.text('09:00'), findsNWidgets(2));
      expect(find.text('09:30'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'Unknown timezone is explicitly UTC and unknown status never leaks raw values',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(
              child: AppointmentDetailsCard(
                appointment: Appointment.fromJson({
                  ...fixtures.appointmentJson,
                  'clinicTimeZoneId': 'Invalid/Zone',
                  'status': 'InternalValue',
                }),
              ),
            ),
          ),
        ),
      );
      expect(find.textContaining('UTC цагаар'), findsOneWidget);
      expect(find.text('01:00'), findsOneWidget);
      expect(find.text('InternalValue'), findsNothing);
      expect(
        find.text('Захиалгын төлөвийг эмнэлгээс лавлана уу'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
