import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:nexora_dental_mobile/live/live_flow_controller.dart';
import 'package:nexora_dental_mobile/live/live_presentation.dart' show LiveLabels;
import 'package:nexora_dental_mobile/live/models.dart';
import 'package:nexora_dental_mobile/live/reschedule_appointment_screen.dart';

import 'cancellation_test.dart' show openHistory;
import 'live_api_test.dart' as fixture;

const firstKey = '10a0a1e8-8bb1-4c04-8d66-864a64a31d83';
const nextKey = 'f370df99-5564-49ab-b14c-c69dfb428481';
const replacementStart = '2030-01-02T01:30:00Z';
const replacementEnd = '2030-01-02T02:00:00Z';
const original = fixture.appointmentJson;
final replacement = {
  ...original,
  'id': 42,
  'startUtc': replacementStart,
  'endUtc': replacementEnd,
  'occupiedStartUtc': replacementStart,
  'occupiedEndUtc': replacementEnd,
};

http.Response options(http.Request r, {bool empty = false}) =>
    fixture.response({
      'date': r.url.queryParameters['date'],
      'timeZoneId': 'Asia/Ulaanbaatar',
      'slots': [
        if (!empty) {'startUtc': replacementStart, 'endUtc': replacementEnd},
      ],
    });

http.Response movedPage() => fixture.response({
  'page': 1,
  'pageSize': 20,
  'items': [
    replacement,
    {...original, 'status': 'Cancelled'},
  ],
});

Future<LiveFlowController> setup(
  FutureOr<http.Response> Function(http.Request) handler, {
  Duration timeout = const Duration(seconds: 1),
}) async {
  final keys = [firstKey, nextKey].iterator;
  final flow = LiveFlowController(
    fixture.makeApi(handler, timeout: timeout),
    requestIdFactory: () {
      expect(keys.moveNext(), true);
      return keys.current;
    },
  );
  addTearDown(flow.dispose);
  await flow.login('synthetic@example.invalid', 'synthetic-password');
  await flow.loadAppointments(1);
  expect(flow.beginReschedule(flow.history!.items.single), isTrue);
  await flow.loadRescheduleSlots(onDate: '2030-01-02');
  flow.selectRescheduleSlot(flow.reschedule!.availability!.slots.single);
  return flow;
}

Future<void> tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  test(
    'POST uses owned id, auth, selected UTC and stable request key',
    () async {
      int historyReads = 0;
      final flow = await setup((r) {
        if (r.url.path.endsWith('/reschedule-slots')) return options(r);
        if (r.url.path.endsWith('/reschedule')) {
          expect(r.method, 'POST');
          expect(r.url.path, '/api/appointments/41/reschedule');
          expect(r.headers['Authorization'], 'Bearer synthetic-test-token');
          expect(r.url.query, isEmpty);
          expect(jsonDecode(r.body), {
            'startUtc': DateTime.parse(replacementStart).toIso8601String(),
            'requestId': firstKey,
          });
          return fixture.response(replacement);
        }
        if (r.url.path == '/api/appointments/me' && ++historyReads == 2) {
          expect(r.url.queryParameters['page'], '1');
          return movedPage();
        }
        return fixture.standard(r);
      });

      expect(flow.history!.items.single.status, 'Confirmed');
      await flow.submitReschedule();
      expect(flow.reschedule!.replacement!.id, 42);
      expect(flow.history!.items.map((a) => a.status), [
        'Confirmed',
        'Cancelled',
      ]);
      expect(flow.notice, 'Шинэ цаг баталгаажлаа.');
      expect(historyReads, 2);
    },
  );

  test(
    'a conflict refreshes slots but never auto-submits or changes history',
    () async {
      var reads = 0;
      final postKeys = <String>[];
      final flow = await setup((r) {
        if (r.url.path.endsWith('/reschedule-slots')) {
          reads++;
          return options(r);
        }
        if (r.url.path.endsWith('/reschedule')) {
          postKeys.add(jsonDecode(r.body)['requestId'] as String);
          return postKeys.length == 1
              ? fixture.response({}, 409)
              : fixture.response(replacement);
        }
        return fixture.standard(r);
      });
      await flow.submitReschedule();
      expect(postKeys, [firstKey]);
      expect(reads, 2);
      expect(flow.reschedule!.selection, isNull);
      expect(flow.reschedule!.uncertain, isFalse);
      expect(flow.history!.items.single.status, 'Confirmed');
      expect(flow.reschedule!.replacement, isNull);
      flow.selectRescheduleSlot(flow.reschedule!.availability!.slots.single);
      await flow.submitReschedule();
      expect(postKeys, [firstKey, nextKey]);
    },
  );

  test(
    'lost response preserves source and retries exactly the same request',
    () async {
      final requests = <String>[];
      final never = Completer<http.Response>();
      final entered = Completer<void>();
      var reads = 0;
      final flow = await setup((r) {
        if (r.url.path.endsWith('/reschedule-slots')) {
          reads++;
          return options(r);
        }
        if (r.url.path.endsWith('/reschedule')) {
          requests.add(r.body);
          if (requests.length == 1) {
            entered.complete();
            return never.future;
          }
          return fixture.response(replacement);
        }
        return fixture.standard(r);
      }, timeout: const Duration(milliseconds: 50));

      final first = flow.submitReschedule();
      await entered.future;
      await flow.submitReschedule();
      expect(requests, hasLength(1));
      await first;
      expect(flow.reschedule!.uncertain, isTrue);
      expect(flow.canCancel(flow.reschedule!.source), isFalse);
      expect(flow.history!.items.single.status, 'Confirmed');
      expect(flow.reschedule!.replacement, isNull);
      await flow.loadRescheduleSlots(onDate: '2030-01-03');
      expect(reads, 1);
      expect(flow.reschedule!.date, '2030-01-02');
      await flow.submitReschedule();
      expect(requests, [requests.first, requests.first]);
      expect(flow.reschedule!.uncertain, isFalse);
      expect(flow.reschedule!.replacement!.id, 42);
      never.complete(fixture.response(replacement));
    },
  );

  test(
    'definitive conflict after an ambiguous retry permits a fresh choice',
    () async {
      final requests = <String>[];
      var reads = 0;
      final flow = await setup((r) {
        if (r.url.path.endsWith('/reschedule-slots')) {
          reads++;
          return options(r);
        }
        if (r.url.path.endsWith('/reschedule')) {
          requests.add(r.body);
          return switch (requests.length) {
            1 => fixture.response({}, 503),
            2 => fixture.response({}, 409),
            _ => fixture.response(replacement),
          };
        }
        return fixture.standard(r);
      });
      await flow.submitReschedule();
      expect(flow.reschedule!.uncertain, isTrue);
      await flow.submitReschedule();
      expect(requests, [requests.first, requests.first]);
      expect(flow.reschedule!.uncertain, isFalse);
      expect(flow.reschedule!.selection, isNull);
      expect(flow.canCancel(flow.reschedule!.source), isTrue);
      expect(reads, 2);
      flow.selectRescheduleSlot(flow.reschedule!.availability!.slots.single);
      await flow.submitReschedule();
      expect(jsonDecode(requests.last)['requestId'], nextKey);
      expect(flow.reschedule!.replacement!.id, 42);
    },
  );

  test(
    'cancelled replay reports inactive and preserves retry identity',
    () async {
      final requests = <String>[];
      final flow = await setup((r) {
        if (r.url.path.endsWith('/reschedule-slots')) return options(r);
        if (r.url.path.endsWith('/reschedule')) {
          requests.add(r.body);
          return requests.length == 1
              ? fixture.response({}, 503)
              : fixture.response({...replacement, 'status': 'Cancelled'});
        }
        return fixture.standard(r);
      });
      await flow.submitReschedule();
      expect(flow.reschedule!.uncertain, isTrue);
      await flow.submitReschedule();
      expect(requests, [requests.first, requests.first]);
      expect(flow.reschedule!.uncertain, isFalse);
      expect(flow.reschedule!.replacement!.status, 'Cancelled');
      expect(flow.notice, contains('идэвхгүй'));
    },
  );

  test(
    'a definitive rejection with unavailable slots requests history refresh',
    () async {
      var slotReads = 0;
      final flow = await setup((r) {
        if (r.url.path.endsWith('/reschedule-slots')) {
          return ++slotReads == 1 ? options(r) : fixture.response({}, 409);
        }
        if (r.url.path.endsWith('/reschedule')) {
          return fixture.response({}, 409);
        }
        return fixture.standard(r);
      });
      await flow.submitReschedule();
      expect(flow.reschedule!.uncertain, isFalse);
      expect(flow.reschedule!.availability, isNull);
      expect(flow.reschedule!.selection, isNull);
      expect(flow.error, contains('Захиалгын төлөвөө шинэчилж шалгана уу'));
      expect(flow.notice, isNull);
    },
  );

  test('malformed success does not report a completed move', () async {
    final flow = await setup((r) {
      if (r.url.path.endsWith('/reschedule-slots')) return options(r);
      if (r.url.path.endsWith('/reschedule')) {
        return fixture.response({...replacement, 'id': 41});
      }
      return fixture.standard(r);
    });
    await flow.submitReschedule();
    expect(flow.reschedule!.uncertain, isTrue);
    expect(flow.history!.items.single.id, 41);
    expect(flow.reschedule!.replacement, isNull);
    expect(flow.notice, isNull);
  });

  test('confirmed replacement survives a failed history refresh', () async {
    var reads = 0;
    final flow = await setup((r) {
      if (r.url.path.endsWith('/reschedule-slots')) return options(r);
      if (r.url.path.endsWith('/reschedule')) {
        return fixture.response(replacement);
      }
      if (r.url.path == '/api/appointments/me' && ++reads == 2) {
        return fixture.response({}, 503);
      }
      return fixture.standard(r);
    });
    await flow.submitReschedule();
    expect(flow.reschedule!.uncertain, isFalse);
    expect(flow.reschedule!.replacement!.id, 42);
    expect(flow.history, isNull);
    expect(flow.error, contains('Шинэ цаг баталгаажсан'));
  });

  test(
    'logout discards an in-flight replacement and clears patient data',
    () async {
      final pending = Completer<http.Response>();
      final entered = Completer<void>();
      final flow = await setup((r) {
        if (r.url.path.endsWith('/reschedule-slots')) return options(r);
        if (r.url.path.endsWith('/reschedule')) {
          entered.complete();
          return pending.future;
        }
        return fixture.standard(r);
      });
      final operation = flow.submitReschedule();
      await entered.future;
      flow.logout();
      pending.complete(fixture.response(replacement));
      await operation;
      expect(flow.reschedule, isNull);
      expect(flow.history, isNull);
      expect(flow.notice, isNull);
    },
  );

  test(
    'cancelled and started appointments cannot open the move flow',
    () async {
      final flow = LiveFlowController(fixture.makeApi(fixture.standard));
      addTearDown(flow.dispose);
      expect(flow.beginReschedule(Appointment.fromJson(original)), isFalse);
      await flow.login('synthetic@example.invalid', 'synthetic-password');
      for (final value in [
        {...original, 'status': 'Cancelled'},
        {...original, 'startUtc': '2000-01-01T00:00:00Z'},
      ]) {
        expect(flow.beginReschedule(Appointment.fromJson(value)), isFalse);
      }
      expect(flow.reschedule, isNull);
    },
  );

  test(
    'optional booking labels are trimmed and discard untrusted formatting',
    () {
      final named = Appointment.fromJson({
        ...original,
        'doctorName': '  Өлзий эмч  ',
        'serviceName': 'Шүдний үзлэг',
      });
      expect(named.doctorName, 'Өлзий эмч');
      expect(named.serviceName, 'Шүдний үзлэг');
      expect(Appointment.fromJson(original).doctorName, isNull);
      for (final malformed in <Object>[
        '',
        42,
        'Name\nSecond line',
        'Name\u202E',
        List.filled(201, 'X').join(),
      ]) {
        final a = Appointment.fromJson({
          ...original,
          'doctorName': malformed,
          'serviceName': malformed,
        });
        expect(a.doctorName, isNull);
        expect(a.serviceName, isNull);
      }
    },
  );

  testWidgets(
    'Late reschedule availability cannot replace a newer day and selection',
    (tester) async {
      final delayed = Completer<http.Response>();
      final days = <String>[];
      var writes = 0;
      await openHistory(tester, (r) {
        if (r.method != 'GET' && r.url.path != '/api/Auth/login') writes++;
        if (r.url.path != '/api/appointments/41/reschedule-slots') {
          return fixture.standard(r);
        }
        final day = r.url.queryParameters['date']!;
        days.add(day);
        if (days.length == 1) return delayed.future;
        return fixture.response({
          'date': day,
          'timeZoneId': 'Asia/Ulaanbaatar',
          'slots': [
            {'startUtc': '${day}T01:30:00Z', 'endUtc': '${day}T02:00:00Z'},
          ],
        });
      });
      final move = find.widgetWithText(
        OutlinedButton,
        'Захиалгын цаг шилжүүлэх',
      );
      await tester.ensureVisible(move);
      await tester.pumpAndSettle();
      await tester.tap(move);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final screen = find.byType(RescheduleAppointmentScreen);
      RescheduleDraft draft() =>
          tester.widget<RescheduleAppointmentScreen>(screen).draft;
      final flow = tester.widget<RescheduleAppointmentScreen>(screen).flow;
      expect(flow.busy, isTrue);
      final first = days.single;

      // Let the fixture timeout expire while the first response is pending.
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(flow.busy, isFalse);
      expect(
        find.textContaining('Боломжит цагийг ачаалж чадсангүй'),
        findsOneWidget,
      );
      final change = find.widgetWithText(OutlinedButton, 'Өөр огноо сонгох');
      await tester.scrollUntilVisible(change, 180);
      await tap(tester, change);
      final next = DateTime.parse(
        '${first}T00:00:00Z',
      ).add(const Duration(days: 1));
      final date = next.toIso8601String().split('T').first;
      final label = LiveLabels.date(date);
      await tap(tester, find.byType(DropdownButtonFormField<DateTime>));
      await tap(tester, find.text('${next.year} · $label').last);
      await tap(tester, find.widgetWithText(FilledButton, 'Сонгох'));
      final slot = find.widgetWithText(OutlinedButton, '09:30');
      await tester.scrollUntilVisible(slot, 180);
      await tap(tester, slot);
      final selected = DateTime.parse('${date}T01:30:00Z');
      expect(draft().selection?.startUtc, selected);

      delayed.complete(
        fixture.response({
          'date': first,
          'timeZoneId': 'Asia/Ulaanbaatar',
          'slots': [],
        }),
      );
      await tester.pumpAndSettle();
      expect(days, [first, date]);
      expect(draft().date, date);
      expect(draft().availability?.date, date);
      expect(draft().selection?.startUtc, selected);
      expect(find.text('Сонгосон'), findsOneWidget);
      expect(find.text('Энэ өдөр боломжит цаг алга.'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Захиалгын дугаар: №41'), findsOneWidget);
      expect(find.text('Баталгаажсан захиалга'), findsOneWidget);
      expect(writes, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Reschedule retries the chosen day after 503 and offline without moving',
    (tester) async {
      final reads = <Uri>[];
      var writes = 0;
      await openHistory(tester, (r) {
        if (r.method != 'GET' && r.url.path != '/api/Auth/login') writes++;
        if (r.url.path != '/api/appointments/41/reschedule-slots') {
          return fixture.standard(r);
        }
        reads.add(r.url);
        if (reads.length == 2) return fixture.response({}, 503);
        if (reads.length == 3) throw http.ClientException('synthetic');
        return options(r, empty: true);
      });
      await tap(
        tester,
        find.widgetWithText(OutlinedButton, 'Захиалгын цаг шилжүүлэх'),
      );
      final change = find.widgetWithText(OutlinedButton, 'Өөр огноо сонгох');
      await tester.scrollUntilVisible(change, 180);
      await tap(tester, change);
      final picker = find.byType(DropdownButtonFormField<DateTime>);
      final tomorrow = DateTime.parse(
        "${reads.single.queryParameters['date']}T00:00:00Z",
      ).add(const Duration(days: 1));
      final date = tomorrow.toIso8601String().split('T').first;
      final label = LiveLabels.date(date);
      await tap(tester, picker);
      await tap(tester, find.text('${tomorrow.year} · $label').last);
      await tap(tester, find.widgetWithText(FilledButton, 'Сонгох'));

      final error = find.textContaining('Боломжит цагийг ачаалж чадсангүй');
      final empty = find.text('Энэ өдөр боломжит цаг алга.');
      final refresh = find.widgetWithText(
        OutlinedButton,
        'Боломжит цагийг шинэчлэх',
      );
      final confirm = find.widgetWithText(
        FilledButton,
        'Шинэ цаг баталгаажуулах',
      );
      for (final count in [2, 3]) {
        expect(reads, hasLength(count));
        expect(reads.last.queryParameters['date'], date);
        await tester.scrollUntilVisible(error, -180);
        expect(find.text('Захиалгын дугаар: №41'), findsOneWidget);
        expect(find.text('Баталгаажсан захиалга'), findsOneWidget);
        expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
        await tester.scrollUntilVisible(refresh, 180);
        expect(find.text(label), findsOneWidget);
        expect(empty, findsNothing);
        await tap(tester, refresh);
      }
      await tester.scrollUntilVisible(empty, 180);
      expect(reads.skip(1), List.filled(3, reads[1]));
      expect(find.text(label), findsOneWidget);
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Захиалгын дугаар: №41'), findsOneWidget);
      expect(find.text('Баталгаажсан захиалга'), findsOneWidget);
      expect(writes, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('lost move survives throttling and resumes from history', (
    tester,
  ) async {
    final bodies = <String>[];
    late DateTime start;
    late Map<String, dynamic> moved;
    await openHistory(tester, (r) {
      if (r.url.path.endsWith('/reschedule-slots')) {
        final day = r.url.queryParameters['date']!;
        start = DateTime.parse('${day}T01:30:00Z');
        final end = start.add(const Duration(minutes: 30)).toIso8601String();
        moved = {
          ...replacement,
          'startUtc': start.toIso8601String(),
          'endUtc': end,
          'occupiedStartUtc': start.toIso8601String(),
          'occupiedEndUtc': end,
        };
        return fixture.response({
          'date': day,
          'timeZoneId': 'Asia/Ulaanbaatar',
          'slots': [
            {'startUtc': moved['startUtc'], 'endUtc': end},
          ],
        });
      }
      if (r.url.path.endsWith('/reschedule')) {
        expect(r.method, 'POST');
        expect(r.url.path, '/api/appointments/41/reschedule');
        bodies.add(r.body);
        if (bodies.length == 1) throw TimeoutException('Lost move response');
        if (bodies.length == 2) return fixture.response({}, 429);
        return fixture.response(moved);
      }
      if (r.url.path == '/api/appointments/me' && bodies.length >= 3) {
        return fixture.response({
          'page': 1,
          'pageSize': 20,
          'items': [
            moved,
            {...original, 'status': 'Cancelled'},
          ],
        });
      }
      return fixture.standard(r);
    });
    expect(find.text('Баталгаажсан захиалга'), findsOneWidget);
    await tap(
      tester,
      find.widgetWithText(OutlinedButton, 'Захиалгын цаг шилжүүлэх'),
    );
    final slot = find.widgetWithText(OutlinedButton, '09:30');
    await tester.scrollUntilVisible(slot, 180);
    await tap(tester, slot);
    expect(bodies, isEmpty);
    final retry = find.widgetWithText(
      FilledButton,
      'Ижил хүсэлтээр дахин шалгах',
    );
    final screen = find.byType(RescheduleAppointmentScreen);
    void expectPending(int attempts) {
      expect(bodies, List.filled(attempts, bodies.first));
      final draft = tester.widget<RescheduleAppointmentScreen>(screen).draft;
      expect(draft.source.id, 41);
      expect(draft.source.status, 'Confirmed');
      expect(draft.selection!.startUtc, start);
      expect(draft.uncertain, isTrue);
      expect(draft.replacement, isNull);
      expect(retry, findsOneWidget);
      expect(find.text('Шинэ цаг баталгаажлаа.'), findsNothing);
    }

    await tap(
      tester,
      find.widgetWithText(FilledButton, 'Шинэ цаг баталгаажуулах'),
    );
    expectPending(1);
    final payload = jsonDecode(bodies.single) as Map<String, dynamic>;
    expect(payload['requestId'] as String, isNotEmpty);
    expect(payload['startUtc'], start.toIso8601String());
    await tap(tester, retry);
    expectPending(2);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(screen, findsNothing);
    expect(bodies, hasLength(2));
    expect(find.text('Баталгаажсан захиалга'), findsOneWidget);
    await tap(tester, find.text('Хүлээгдэж буй цаг шилжүүлэлтийг шалгах'));
    expectPending(2);
    await tap(tester, retry);
    expect(bodies, List.filled(3, bodies.first));
    expect(find.text('Шинэ цаг баталгаажлаа.'), findsOneWidget);
    final result = tester.widget<RescheduleAppointmentScreen>(screen);
    expect(result.draft.replacement!.id, 42);
    expect(result.draft.replacement!.startUtc, start);
    final items = result.flow.history!.items;
    expect(items.map((a) => a.id), [42, 41]);
    expect(items.map((a) => a.status), ['Confirmed', 'Cancelled']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('confirmed move recovers history after 503 without resubmitting', (
    tester,
  ) async {
    var reads = 0, posts = 0;
    late Map<String, dynamic> moved;
    await openHistory(tester, (r) {
      if (r.url.path.endsWith('/reschedule-slots')) {
        final day = r.url.queryParameters['date']!;
        return fixture.response({
          'date': day,
          'timeZoneId': 'Asia/Ulaanbaatar',
          'slots': [
            {'startUtc': '${day}T01:30:00Z', 'endUtc': '${day}T02:00:00Z'},
          ],
        });
      }
      if (r.url.path.endsWith('/reschedule')) {
        expect(r.method, 'POST');
        posts++;
        final start = DateTime.parse(jsonDecode(r.body)['startUtc'] as String);
        final end = start.add(const Duration(minutes: 30)).toIso8601String();
        moved = {
          ...replacement,
          'startUtc': start.toIso8601String(),
          'endUtc': end,
          'occupiedStartUtc': start.toIso8601String(),
          'occupiedEndUtc': end,
        };
        return fixture.response(moved);
      }
      if (r.url.path == '/api/appointments/me') {
        expect(r.method, 'GET');
        reads++;
        if (reads == 2) return fixture.response({}, 503);
        if (reads == 3) {
          return fixture.response({
            'page': 1,
            'pageSize': 20,
            'items': [
              moved,
              {...original, 'status': 'Cancelled'},
            ],
          });
        }
      }
      return fixture.standard(r);
    });

    await tap(
      tester,
      find.widgetWithText(OutlinedButton, 'Захиалгын цаг шилжүүлэх'),
    );
    final slot = find.widgetWithText(OutlinedButton, '09:30');
    await tester.scrollUntilVisible(slot, 180);
    await tap(tester, slot);
    await tap(
      tester,
      find.widgetWithText(FilledButton, 'Шинэ цаг баталгаажуулах'),
    );
    expect(posts, 1);
    expect(reads, 2);
    expect(find.text('Шинэ цаг баталгаажлаа.'), findsOneWidget);
    expect(find.text('Захиалгын дугаар: №42'), findsOneWidget);
    expect(find.text('Ижил хүсэлтээр дахин шалгах'), findsNothing);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    final warning = find.textContaining('Захиалгын жагсаалтыг дахин шинэчилнэ үү.');
    expect(warning, findsOneWidget);
    expect(find.text('Захиалгын дугаар: №41'), findsNothing);
    expect(find.text('Хүлээгдэж буй цаг шилжүүлэлтийг шалгах'), findsNothing);
    expect(reads, 2);
    await tap(tester, find.widgetWithText(OutlinedButton, 'Хуудсыг шинэчлэх'));
    expect(reads, 3);
    expect(posts, 1);
    expect(warning, findsNothing);
    expect(find.text('Захиалгын дугаар: №42'), findsOneWidget);
    expect(find.text('Баталгаажсан захиалга'), findsOneWidget);
    expect(find.text('Цуцалсан захиалга'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('LIVE history can select and confirm a real API slot', (
    tester,
  ) async {
    var moved = false;
    var posts = 0;
    await openHistory(tester, (r) {
      if (r.url.path.endsWith('/reschedule-slots')) {
        // Build a slot on the date requested by the automatically loaded
        // first screen and return the same instant when the POST is confirmed.
        final day = r.url.queryParameters['date']!;
        return fixture.response({
          'date': day,
          'timeZoneId': 'Asia/Ulaanbaatar',
          'slots': [
            {'startUtc': '${day}T01:30:00Z', 'endUtc': '${day}T02:00:00Z'},
          ],
        });
      }
      if (r.url.path.endsWith('/reschedule')) {
        posts++;
        moved = true;
        final start = DateTime.parse(jsonDecode(r.body)['startUtc'] as String);
        final end = start.add(const Duration(minutes: 30));
        return fixture.response({
          ...replacement,
          'startUtc': start.toIso8601String(),
          'endUtc': end.toIso8601String(),
          'occupiedStartUtc': start.toIso8601String(),
          'occupiedEndUtc': end.toIso8601String(),
        });
      }
      if (r.url.path == '/api/appointments/me') {
        if (moved) return movedPage();
        return fixture.response({
          'page': 1,
          'pageSize': 20,
          'items': [
            {
              ...original,
              'doctorName': 'Өлзий эмч',
              'serviceName': 'Шүдний үзлэг',
            },
          ],
        });
      }
      return fixture.standard(r);
    });
    expect(find.text('Өлзий эмч'), findsOneWidget);
    expect(find.text('Шүдний үзлэг'), findsOneWidget);
    await tap(
      tester,
      find.widgetWithText(OutlinedButton, 'Захиалгын цаг шилжүүлэх'),
    );
    expect(find.text('Анхны захиалгын мэдээлэл'), findsOneWidget);
    expect(find.text('Өлзий эмч'), findsOneWidget);
    expect(find.text('Шүдний үзлэг'), findsOneWidget);
    expect(posts, 0);
    final slots = find.widgetWithText(OutlinedButton, '09:30');
    await tester.scrollUntilVisible(slots, 180);
    await tap(tester, slots);
    final confirm = find.widgetWithText(
      FilledButton,
      'Шинэ цаг баталгаажуулах',
    );
    await tester.scrollUntilVisible(confirm, 180);
    await tap(tester, confirm);
    expect(posts, 1);
    expect(find.text('Шинэ цаг баталгаажлаа.'), findsOneWidget);
    expect(find.text('Өлзий эмч'), findsOneWidget);
    expect(find.text('Шүдний үзлэг'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
