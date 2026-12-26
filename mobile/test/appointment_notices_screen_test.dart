import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:nexora_dental_mobile/functional_main.dart';
import 'package:nexora_dental_mobile/live/appointment_notices_screen.dart';
import 'package:nexora_dental_mobile/live/live_flow_controller.dart';
import 'package:nexora_dental_mobile/live/live_patient_flow.dart';
import 'package:nexora_dental_mobile/live/notification_settings_screen.dart';

import 'live_api_test.dart' as fixture;

final settings = FunctionalLocalApiSettings.fromBrowserUri(
  Uri.parse('https://localhost:7235/'),
)!;
const path = '/api/appointment-notifications/me';
const item = {
  'appointmentId': 42,
  'kind': 'Rescheduled',
  'appointmentStartUtc': '2026-11-30T01:15:00Z',
  'clinicTimeZoneId': 'Asia/Ulaanbaatar',
};

http.Response functional(http.Request request) => switch (request.url.path) {
  '/api/Auth/login' => fixture.response({...fixture.authJson, 'clinicId': 1}),
  '/api/Auth/me' => fixture.response({
    'userId': '9',
    'name': 'Тест',
    'role': 'Patient',
    'clinicId': '1',
  }),
  _ => fixture.standard(request),
};

void main() {
  testWidgets(
    'functional bell opens read-only notices and Back preserves origin',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var reads = 0;
      final api = fixture.makeApi((r) {
        if (r.url.path != path) return functional(r);
        reads++;
        expect(r.method, 'GET');
        expect(r.url.query, isEmpty);
        expect(r.headers['authorization'], 'Bearer synthetic-test-token');
        expect(r.headers['cache-control'], 'no-store');
        expect(r.followRedirects, isFalse);
        return fixture.response({
          'items': [item],
        });
      }, apiSettings: settings);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: LivePatientFlow(
            settings: settings,
            api: api,
            landOnHomeAfterLogin: true,
          ),
        ),
      );
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.text('Үргэлжлүүлэх'));
      await tap(find.text('Эхлэх'));
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'synthetic@example.invalid');
      await tester.enterText(fields.at(1), 'synthetic-password');
      await tap(find.widgetWithText(FilledButton, 'Нэвтрэх'));
      final home = find.text('Сайн байна уу!');
      expect(home, findsOneWidget);
      await tap(find.byTooltip('Мэдэгдэл'));
      expect(find.byType(AppointmentNoticesScreen), findsOneWidget);
      final list = find.descendant(
        of: find.byType(AppointmentNoticesScreen),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        find.textContaining('Захиалгын эхлэх цаг:'),
        120,
        scrollable: list,
      );
      await tester.pumpAndSettle();
      expect(find.text('Захиалгын цаг шилжсэн'), findsOneWidget);
      expect(find.textContaining('Захиалгын эхлэх цаг:'), findsOneWidget);
      expect(find.textContaining('09:15'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Мэдэгдлийн тохиргоо'),
        -120,
        scrollable: list,
      );
      await tap(find.text('Мэдэгдлийн тохиргоо'));
      expect(find.byType(NotificationSettingsScreen), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tap(find.byTooltip('Буцах'));
      expect(home, findsOneWidget);
      expect(reads, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('loading, sanitized failed response then retry yields empty', (
    tester,
  ) async {
    final pending = Completer<http.Response>();
    var reads = 0;
    final api = fixture.makeApi((r) async {
      if (r.url.path != path) return functional(r);
      if (++reads == 1) return pending.future;
      return fixture.response({'items': []});
    }, apiSettings: settings);
    final flow = LiveFlowController(api);
    await flow.login('synthetic@example.invalid', 'synthetic-password');
    await tester.pumpWidget(
      MaterialApp(home: AppointmentNoticesScreen(flow: flow)),
    );
    await tester.pump();
    expect(find.byTooltip('Буцах'), findsOneWidget);
    expect(find.text('Мэдэгдлийг ачаалж байна…'), findsOneWidget);
    pending.complete(
      fixture.response({
        'items': [
          {...item, 'kind': 'Unexpected raw response text'},
        ],
      }),
    );
    await tester.pumpAndSettle();
    expect(find.text('Unexpected raw response text'), findsNothing);
    expect(find.text('Мэдэгдлийг ачаалж чадсангүй.'), findsOneWidget);
    await tester.tap(find.text('Дахин оролдох'));
    await tester.pumpAndSettle();
    expect(find.text('Одоогоор захиалгын мэдэгдэл алга.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    flow.dispose();
  });

  testWidgets('empty notices refresh once on demand and show new status', (
    tester,
  ) async {
    final pending = Completer<http.Response>();
    final calls = <String>[];
    final api = fixture.makeApi((r) async {
      calls.add('${r.method} ${r.url.path}');
      if (r.url.path != path) return functional(r);
      if (calls.length == 1) return fixture.response({'items': []});
      return pending.future;
    }, apiSettings: settings);
    final flow = LiveFlowController(api);
    await flow.login('synthetic@example.invalid', 'synthetic-password');
    calls.clear();
    await tester.pumpWidget(
      MaterialApp(home: AppointmentNoticesScreen(flow: flow)),
    );
    await tester.pumpAndSettle();
    final empty = find.text('Одоогоор захиалгын мэдэгдэл алга.');
    expect(empty, findsOneWidget);
    expect(calls, ['GET $path']);

    final refresh = find.text('Мэдэгдлээ шинэчлэх');
    await tester.tap(refresh);
    await tester.pump();
    expect(refresh, findsNothing);
    expect(empty, findsNothing);
    expect(find.text('Мэдэгдлийг ачаалж байна…'), findsOneWidget);
    pending.complete(fixture.response({'items': [item]}));
    await tester.pumpAndSettle();
    expect(find.text('№42 захиалгыг харах'), findsOneWidget);
    expect(empty, findsNothing);
    expect(calls, ['GET $path', 'GET $path']);
    await tester.pumpWidget(const SizedBox());
    flow.dispose();
  });

  testWidgets('logout discards loaded and delayed notice results', (
    tester,
  ) async {
    for (final delayed in [false, true]) {
      final pending = Completer<http.Response>();
      final response = fixture.response({
        'items': [item],
      });
      final api = fixture.makeApi((r) async {
        if (r.url.path != path) return functional(r);
        return delayed ? pending.future : response;
      }, apiSettings: settings);
      final flow = LiveFlowController(api);
      await flow.login('synthetic@example.invalid', 'synthetic-password');
      await tester.pumpWidget(
        MaterialApp(home: AppointmentNoticesScreen(flow: flow)),
      );
      await tester.pump();
      if (!delayed) {
        await tester.pumpAndSettle();
        expect(find.text('Захиалгын дугаар: №42'), findsOneWidget);
      }
      flow.logout();
      if (delayed) pending.complete(response);
      await tester.pumpAndSettle();
      expect(find.text('Захиалгын дугаар: №42'), findsNothing);
      expect(find.text('Мэдэгдлийн тохиргоо'), findsNothing);
      expect(find.byTooltip('Буцах'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      flow.dispose();
    }
  });

  testWidgets('Notice reads the selected appointment and refreshes on return',
      (tester) async {
    var reads = 0;
    final calls = <String>[];
    final api = fixture.makeApi((r) {
      calls.add('${r.method} ${r.url.path}');
      if (r.url.path == path) {
        reads++;
        return fixture.response({
          'items': [
            {...item, 'appointmentId': 41},
            {...item, 'kind': reads == 1 ? 'Rescheduled' : 'Cancelled'},
          ],
        });
      }
      if (r.url.path == '/api/appointments/42') {
        expect(r.headers['authorization'], 'Bearer synthetic-test-token');
        expect(r.headers['cache-control'], 'no-store');
        expect(r.url.query, isEmpty);
        return fixture.response({
          ...fixture.appointmentJson,
          'id': 42,
          'status': 'Cancelled',
          'serviceName': 'Туршилтын үзлэг',
        });
      }
      return functional(r);
    }, apiSettings: settings);
    final flow = LiveFlowController(api);
    await flow.login('synthetic@example.invalid', 'synthetic-password');
    calls.clear();
    await tester.pumpWidget(
      MaterialApp(home: AppointmentNoticesScreen(flow: flow)),
    );
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      final target = find.text(label);
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap('№42 захиалгыг харах');
    expect(find.text('Цуцалсан захиалга'), findsOneWidget);
    expect(find.text('Туршилтын үзлэг'), findsOneWidget);
    expect(find.text('Захиалга цуцлах'), findsNothing);
    await tap('Мэдэгдэл рүү буцах');
    expect(find.text('Захиалга цуцлагдсан'), findsOneWidget);
    expect(calls, ['GET $path', 'GET /api/appointments/42', 'GET $path']);
    await tester.pumpWidget(const SizedBox());
    flow.dispose();
  });
}
