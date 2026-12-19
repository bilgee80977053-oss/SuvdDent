import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:nexora_dental_mobile/functional_main.dart';
import 'package:nexora_dental_mobile/live/appointment_detail_screen.dart';
import 'package:nexora_dental_mobile/live/live_flow_controller.dart';
import 'package:nexora_dental_mobile/live/live_patient_flow.dart';
import 'package:nexora_dental_mobile/live/payment_estimate_screen.dart';

import 'live_api_test.dart' as fixture;
import 'payment_estimate_boundary_test.dart' as estimates;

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

  testWidgets('fresh cancelled detail updates page two on return', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var reads = 0, writes = 0;
    final pages = <int>[];
    final api = fixture.makeApi((request) {
      if (request.method != 'GET' && request.url.path != '/api/Auth/login') {
        writes++;
      }
      if (request.url.path == '/api/appointments/me') {
        final page = int.parse(request.url.queryParameters['page']!);
        pages.add(page);
        if (page == 1) {
          return fixture.response({
            'page': 1,
            'pageSize': 20,
            'items': [
              for (var day = 29; day >= 10; day--)
                {
                  ...fixture.appointmentJson,
                  'id': 41 + day,
                  'startUtc': '2030-01-${day}T01:00:00Z',
                  'endUtc': '2030-01-${day}T01:30:00Z',
                  'occupiedStartUtc': '2030-01-${day}T01:00:00Z',
                  'occupiedEndUtc': '2030-01-${day}T01:30:00Z',
                },
            ],
          });
        }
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
    await tap(find.text('Дараагийн хуудас'));
    expect(find.text('Хуудас 2'), findsOneWidget);
    expect(find.text('Захиалга цуцлах'), findsOneWidget);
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
    expect(find.text('Хуудас 2'), findsOneWidget);
    expect(find.text('Цуцалсан захиалга'), findsOneWidget);
    expect(find.text('Захиалга цуцлах'), findsNothing);
    expect(find.text('Захиалгын цаг шилжүүлэх'), findsNothing);
    expect(pages, [1, 2]);
    expect(writes, 0);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('late cancellation updates detail and history without repost', (
    tester,
  ) async {
    var reads = 0, posts = 0;
    final api = fixture.makeApi((request) {
      if (request.url.path == '/api/appointments/41/cancel') {
        posts++;
        throw TimeoutException('lost response');
      }
      if (request.url.path == '/api/appointments/41') {
        // Open detail, reconcile the timeout, then refresh detail.
        reads++;
        return fixture.response(reads < 3 ? fixture.appointmentJson : updated);
      }
      return functional(request);
    }, apiSettings: settings);
    await tester.pumpWidget(
      MaterialApp(home: LivePatientFlow(settings: settings, api: api)),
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
    await tap(find.text('Захиалгын дэлгэрэнгүй харах'));
    final cancel = find.widgetWithText(TextButton, 'Захиалга цуцлах');
    await tester.scrollUntilVisible(
      cancel,
      200,
      scrollable: find.descendant(
        of: find.byType(AppointmentDetailScreen),
        matching: find.byType(Scrollable),
      ),
    );
    await tap(cancel);
    await tap(find.text('Тийм, цуцлах'));
    expect(reads, 3);
    expect(find.text('Цуцалсан захиалга'), findsOneWidget);
    expect(find.text('Цуцлалтын төлөв шалгах'), findsNothing);
    expect(find.textContaining('Цуцлалт баталгаажаагүй'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Цуцалсан захиалга'), findsOneWidget);
    expect(find.text('Цуцлахыг дахин оролдох'), findsNothing);
    expect(find.textContaining('Цуцлалт баталгаажаагүй'), findsNothing);
    expect(posts, 1);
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
  testWidgets('payment Back restores fresh detail and retains nested choices', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var detailReads = 0, estimateReads = 0, writes = 0;
    final api = fixture.makeApi((request) {
      if (request.url.path == '/api/appointments/41') {
        detailReads++;
        return fixture.response(updated);
      }
      if (request.url.path == '/api/appointments/41/payment-estimate') {
        estimateReads++;
        expect(request.method, 'GET');
        expect(request.headers['authorization'], 'Bearer synthetic-test-token');
        expect(request.headers['cache-control'], 'no-store');
        return fixture.response(
          estimates.quote(service: fixture.appointmentJson['serviceId'] as int),
        );
      }
      if (request.method != 'GET' && request.url.path != '/api/Auth/login') {
        writes++;
      }
      return functional(request);
    }, apiSettings: settings);
    final flow = LiveFlowController(api);
    await flow.login('synthetic@example.invalid', 'synthetic-password');
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: AppointmentDetailScreen(flow: flow, appointmentId: 41),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> scrollTap(String text) async {
      final textFinder = find.text(text);
      await tester.scrollUntilVisible(
        textFinder,
        240,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 40,
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(textFinder);
      await tester.pumpAndSettle();
      await tester.tap(textFinder);
      await tester.pumpAndSettle();
    }

    await scrollTap('Төлбөр / үнийн мэдээлэл');
    expect(find.byTooltip('Буцах'), findsOneWidget);
    expect(estimateReads, 1);
    expect(find.text('Төлбөрийн дэлгэрэнгүй'), findsOneWidget);
    await scrollTap('Банкны карт / POS');
    await scrollTap('Сонгосон аргын мэдээлэл');
    expect(find.text('ЗӨВХӨН МЭДЭЭЛЭЛ'), findsOneWidget);
    expect(find.text('Банкны карт / POS'), findsOneWidget);
    await tester.tap(find.byTooltip('Буцах'));
    await tester.pumpAndSettle();
    expect(estimateReads, 1);
    // Reopening the method info reads the in-screen selection, not a default.
    await scrollTap('Сонгосон аргын мэдээлэл');
    expect(find.text('Банкны карт / POS'), findsOneWidget);
    await tester.tap(find.byTooltip('Буцах'));
    await tester.pumpAndSettle();
    await scrollTap('Баримтын мэдээлэл');
    expect(find.text('ЗӨВХӨН МЭДЭЭЛЭЛ'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(estimateReads, 1);
    await tester.tap(find.byTooltip('Буцах'));
    await tester.pumpAndSettle();
    expect(find.byType(AppointmentDetailScreen), findsOneWidget);
    expect(find.text('Шинэчилсэн тест үйлчилгээ'), findsOneWidget);
    expect(find.text('Цуцалсан захиалга'), findsOneWidget);
    expect(detailReads, 1);
    expect(writes, 0);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    flow.dispose();
  });

  testWidgets('revoked session hides and discards a pending payment estimate', (
    tester,
  ) async {
    final pending = Completer<http.Response>();
    final api = fixture.makeApi((request) {
      if (request.url.path == '/api/appointments/41/payment-estimate') {
        return pending.future;
      }
      return functional(request);
    }, apiSettings: settings);
    final flow = LiveFlowController(api);
    await flow.login('synthetic@example.invalid', 'synthetic-password');
    await tester.pumpWidget(
      MaterialApp(
        home: PaymentEstimateScreen(
          api: api,
          appointment: estimates.appointment(41, 5),
          sessionFlow: flow,
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    flow.logout();
    pending.complete(estimates.jsonReply(estimates.quote()));
    await tester.pumpAndSettle();
    expect(find.text('Synthetic treatment 41'), findsNothing);
    expect(
      find.text('Үнийн мэдээлэл харах боломжгүй. Дахин нэвтэрнэ үү.'),
      findsOneWidget,
    );
    expect(find.byTooltip('Буцах'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    flow.dispose();
  });
}
