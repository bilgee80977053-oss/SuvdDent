import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexora_dental_mobile/app/clinical_widgets.dart';
import 'package:nexora_dental_mobile/functional_main.dart';
import 'package:nexora_dental_mobile/live/live_patient_flow.dart';

import 'live_api_test.dart' as fixture;

void main() {
  testWidgets('opt-in functional Home waits for verified identity', (
    tester,
  ) async {
    final settings = FunctionalLocalApiSettings.fromBrowserUri(
      Uri.parse('https://localhost:7235/'),
    )!;
    final identity = Completer<Map<String, Object>>();
    var profileReads = 0;
    final api = fixture.makeApi((request) async {
      if (request.url.path == '/api/Auth/login') {
        return fixture.response({...fixture.authJson, 'clinicId': 1});
      }
      if (request.url.path == '/api/Auth/me') {
        return fixture.response(await identity.future);
      }
      if (request.url.path == '/api/Patients/me') profileReads++;
      return fixture.standard(request);
    }, apiSettings: settings);
    await tester.pumpWidget(
      MaterialApp(
        home: LivePatientFlow(
          settings: settings,
          api: api,
          landOnHomeAfterLogin: true,
        ),
      ),
    );

    Future<void> press(String label) async {
      final target = find.widgetWithText(FilledButton, label);
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    int tab() => tester
        .widget<ClinicalNavigation>(find.byType(ClinicalNavigation))
        .activeIndex;

    await press('Үргэлжлүүлэх');
    await press('Эхлэх');
    await tester.enterText(
      find.byType(TextFormField).at(0),
      'synthetic@example.invalid',
    );
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'synthetic-password',
    );
    final submit = find.widgetWithText(FilledButton, 'Нэвтрэх');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pump(const Duration(milliseconds: 50));
    expect(tab(), 1);
    expect(profileReads, 0);
    identity.complete({
      'userId': '9',
      'name': 'Тест',
      'role': 'Patient',
      'clinicId': '1',
    });
    await tester.pumpAndSettle();
    expect(tab(), 0);
    expect(api.authenticated, isTrue);
    expect(profileReads, 0);
    await press('Цаг сонгох');
    expect(tab(), 1);
    expect(find.text('Профайлын мэдээлэл засах'), findsOneWidget);
    expect(profileReads, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Midnight onboarding preserves back at 320px / 200% text', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(320, 540)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final settings = FunctionalLocalApiSettings.fromBrowserUri(
      Uri.parse('https://localhost:7235/'),
    )!;
    var requests = 0;
    final api = fixture.makeApi((request) {
      requests++;
      return fixture.standard(request);
    }, apiSettings: settings);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(2),
            disableAnimations: true,
          ),
          child: child!,
        ),
        home: LivePatientFlow(settings: settings, api: api),
      ),
    );

    Future<void> press(String label, {bool repeat = false}) async {
      final target = find.widgetWithText(FilledButton, label);
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      if (repeat) await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await press('Үргэлжлүүлэх', repeat: true);
    expect(find.text('Цаг захиалах амархан'), findsOneWidget);
    expect(
      find.widgetWithText(FilledButton, 'Эхлэх').hitTestable(),
      findsOneWidget,
    );
    expect(find.byType(TextFormField), findsNothing);
    await tester.tap(find.byKey(const ValueKey('back-button')));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilledButton, 'Үргэлжлүүлэх'), findsOneWidget);
    await press('Үргэлжлүүлэх');
    await press('Эхлэх', repeat: true);
    expect(find.text('Эргээд тавтай морил'), findsOneWidget);
    expect(find.byType(TextFormField), findsNWidgets(2));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Цаг захиалах амархан'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilledButton, 'Үргэлжлүүлэх'), findsOneWidget);
    expect(requests, 0);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  for (final initiallyUncertain in [false, true]) {
    testWidgets(
      'functional tabs preserve draft, recovery key and successful booking '
      '(uncertain response: $initiallyUncertain)',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final settings = FunctionalLocalApiSettings.fromBrowserUri(
          Uri.parse('https://localhost:7235/'),
        )!;
        final requests = <String>[];
        final api = fixture.makeApi((request) {
          expect(request.url.origin, 'https://localhost:7235');
          return switch (request.url.path) {
            '/api/Auth/login' => fixture.response({
              ...fixture.authJson,
              'clinicId': 1,
            }),
            '/api/Auth/me' => fixture.response({
              'userId': '9',
              'name': 'Тест',
              'role': 'Patient',
              'clinicId': '1',
            }),
            '/api/appointments/slots' => fixture.response({
              'date': request.url.queryParameters['date'],
              'timeZoneId': 'Asia/Ulaanbaatar',
              'slots': [fixture.slotJson],
            }),
            '/api/appointments' => (() {
              requests.add(request.body);
              return fixture.response(
                initiallyUncertain && requests.length == 1
                    ? {}
                    : fixture.appointmentJson,
                201,
              );
            })(),
            _ => fixture.standard(request),
          };
        }, apiSettings: settings);
        await tester.pumpWidget(
          MaterialApp(
            home: LivePatientFlow(settings: settings, api: api),
          ),
        );

        Future<void> tap(Finder finder) async {
          await tester.ensureVisible(finder);
          await tester.pumpAndSettle();
          await tester.tap(finder);
          await tester.pumpAndSettle();
        }

        Future<void> press(String label) =>
            tap(find.widgetWithText(FilledButton, label));
        Future<void> tab(String label) => tap(
          find.descendant(
            of: find.byType(ClinicalNavigation),
            matching: find.text(label),
          ),
        );
        int activeTab() => tester
            .widget<ClinicalNavigation>(find.byType(ClinicalNavigation))
            .activeIndex;

        final nav = tester.widget<ClinicalNavigation>(
          find.byType(ClinicalNavigation),
        );
        expect(nav.onAppointments, isNull);
        expect(nav.onProfile, isNull);
        expect(activeTab(), 0);
        await press('Үргэлжлүүлэх');
        await press('Эхлэх');
        await tester.enterText(
          find.byType(TextFormField).at(0),
          'synthetic@example.invalid',
        );
        await tester.enterText(
          find.byType(TextFormField).at(1),
          'synthetic-password',
        );
        await press('Нэвтрэх');
        await press('Миний профайлыг авах');
        await press('Үйлчилгээ авах');
        await tap(find.text('Тест үйлчилгээ'));
        await press('Эмчилгээний цаг захиалах');
        await tap(find.text('Тест эмч'));
        await press('Огноо, цаг сонгох');
        await tap(find.text('09:00'));
        await press('Захиалгыг хянах');
        await tab('Профайл');
        expect(activeTab(), 3);
        expect(find.text('Миний мэдээлэл'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(activeTab(), 1);
        expect(find.text('Захиалгын дэлгэрэнгүй'), findsOneWidget);
        await tab('Нүүр');
        expect(activeTab(), 0);
        await tab('Захиалга');
        expect(activeTab(), 1);
        expect(find.text('Захиалгын дэлгэрэнгүй'), findsOneWidget);
        expect(requests, isEmpty);

        await press('Захиалга баталгаажуулах');
        if (initiallyUncertain) {
          expect(find.text('Таны захиалга баталгаажлаа!'), findsNothing);
          await tab('Нүүр');
          await tab('Захиалга');
          expect(requests, hasLength(1));
          await press('Ижил хүсэлтээр дахин оролдох');
          expect(requests, hasLength(2));
          expect(jsonDecode(requests[0]), jsonDecode(requests[1]));
        } else {
          expect(requests, hasLength(1));
        }

        expect(find.text('Таны захиалга баталгаажлаа!'), findsOneWidget);
        expect(find.text('Та нүүр хэсэг рүү буцах уу?'), findsOneWidget);
        await tap(find.widgetWithText(OutlinedButton, 'Миний цагуудыг харах'));
        expect(activeTab(), 2);
        expect(find.text('Захиалгын дугаар: №41'), findsOneWidget);
        await tap(find.byTooltip('Буцах'));
        expect(activeTab(), 1);
        expect(find.text('Таны захиалга баталгаажлаа!'), findsOneWidget);
        await press('Нүүр хэсэг рүү буцах');
        expect(activeTab(), 0);
        expect(find.text('Таны захиалга баталгаажсан'), findsOneWidget);
        await tap(find.byTooltip('Гарах / Эмнэлэг дахин сонгох'));
        expect(api.authenticated, isFalse);
        expect(find.text('Таны захиалга баталгаажсан'), findsNothing);
        expect(requests, hasLength(initiallyUncertain ? 2 : 1));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
