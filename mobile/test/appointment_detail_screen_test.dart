import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:nexora_dental_mobile/functional_main.dart';
import 'package:nexora_dental_mobile/live/appointment_detail_screen.dart';
import 'package:nexora_dental_mobile/live/live_flow_controller.dart';
import 'package:nexora_dental_mobile/live/live_patient_flow.dart';

import 'live_api_test.dart' as fixture;

void main() {
  final settings = FunctionalLocalApiSettings.fromBrowserUri(
    Uri.parse('https://localhost:7235/'),
  )!;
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
  final updated = {
    ...fixture.appointmentJson,
    'doctorName': 'Шинэчилсэн тест эмч',
    'serviceName': 'Шинэчилсэн тест үйлчилгээ',
    'status': 'Cancelled',
  };

  testWidgets('functional history opens fresh private detail and returns', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var reads = 0, writes = 0;
    final api = fixture.makeApi((request) {
      if (request.method != 'GET' && request.url.path != '/api/Auth/login') {
        writes++;
      }
      if (request.url.path != '/api/appointments/41') {
        return functional(request);
      }
      reads++;
      expect(request.method, 'GET');
      expect(request.headers['authorization'], 'Bearer synthetic-test-token');
      expect(request.headers['cache-control'], 'no-store');
      expect(request.followRedirects, isFalse);
      return fixture.response(updated);
    }, apiSettings: settings);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: LivePatientFlow(settings: settings, api: api),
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
    await tap(find.byTooltip('Миний захиалгууд'));
    expect(reads, 0);
    await tap(find.text('Захиалгын дэлгэрэнгүй харах'));
    expect(reads, 1);
    expect(find.byType(AppointmentDetailScreen), findsOneWidget);
    expect(find.text('Шинэчилсэн тест үйлчилгээ'), findsOneWidget);
    expect(find.text('Цуцалсан захиалга'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AppointmentDetailScreen), findsNothing);
    expect(find.byKey(const ValueKey('screen-title')), findsOneWidget);
    expect(find.text('Захиалгын дэлгэрэнгүй харах'), findsOneWidget);
    expect(writes, 0);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('logout hides loaded detail and ignores a late reply', (
    tester,
  ) async {
    for (final delayed in [false, true]) {
      final reply = Completer<http.Response>();
      final api = fixture.makeApi((request) async {
        if (request.url.path != '/api/appointments/41') {
          return functional(request);
        }
        return delayed ? await reply.future : fixture.response(updated);
      }, apiSettings: settings);
      final flow = LiveFlowController(api);
      await flow.login('synthetic@example.invalid', 'synthetic-password');
      await tester.pumpWidget(
        MaterialApp(
          home: AppointmentDetailScreen(
            key: ValueKey(delayed),
            flow: flow,
            appointmentId: 41,
          ),
        ),
      );
      await tester.pump();
      if (!delayed) {
        await tester.pumpAndSettle();
        expect(find.text('Шинэчилсэн тест үйлчилгээ'), findsOneWidget);
      }
      flow.logout();
      if (delayed) reply.complete(fixture.response(updated));
      await tester.pumpAndSettle();
      expect(find.text('Шинэчилсэн тест үйлчилгээ'), findsNothing);
      expect(find.text('Захиалгын мэдээлэл харах боломжгүй.'), findsOneWidget);
      expect(find.text('Дахин оролдох'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      flow.dispose();
    }
  });

  testWidgets('401 removes loading even without a flow notification', (
    tester,
  ) async {
    final reply = Completer<http.Response>();
    final api = fixture.makeApi((request) async {
      if (request.url.path != '/api/appointments/41') {
        return functional(request);
      }
      return reply.future;
    }, apiSettings: settings);
    final flow = LiveFlowController(api);
    await flow.login('synthetic@example.invalid', 'synthetic-password');
    api.onUnauthorized = null;
    await tester.pumpWidget(
      MaterialApp(home: AppointmentDetailScreen(flow: flow, appointmentId: 41)),
    );
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    reply.complete(fixture.response({'error': 'Дотоод өгөгдөл'}, 401));
    await tester.pumpAndSettle();
    expect(api.authenticated, isFalse);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.text('Захиалгын мэдээлэл харах боломжгүй.'), findsOneWidget);
    expect(find.text('Дотоод өгөгдөл'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    flow.dispose();
  });

  testWidgets('mismatched ID is not rendered and 404 stays neutral', (
    tester,
  ) async {
    var reads = 0;
    final api = fixture.makeApi((request) {
      if (request.url.path != '/api/appointments/41') {
        return functional(request);
      }
      reads++;
      return reads == 1
          ? fixture.response({...updated, 'id': 42})
          : fixture.response({'error': 'Дотоод өгөгдөл'}, 404);
    }, apiSettings: settings);
    final flow = LiveFlowController(api);
    await flow.login('synthetic@example.invalid', 'synthetic-password');
    await tester.pumpWidget(
      MaterialApp(home: AppointmentDetailScreen(flow: flow, appointmentId: 41)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Мэдээллийг ачаалж чадсангүй.'), findsOneWidget);
    expect(find.text('Шинэчилсэн тест үйлчилгээ'), findsNothing);
    await tester.tap(find.text('Дахин оролдох'));
    await tester.pumpAndSettle();
    expect(reads, 2);
    expect(find.text('Захиалгын мэдээлэл харах боломжгүй.'), findsOneWidget);
    expect(find.text('Дотоод өгөгдөл'), findsNothing);
    expect(find.text('Дахин оролдох'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    flow.dispose();
  });
}
