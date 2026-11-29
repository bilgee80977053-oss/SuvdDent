import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexora_dental_mobile/functional_main.dart';
import 'package:nexora_dental_mobile/live/live_flow_controller.dart';
import 'package:nexora_dental_mobile/live/live_patient_flow.dart';
import 'package:nexora_dental_mobile/live/profile_settings_screen.dart';

import 'live_api_test.dart' as fixture;

void main() {
  final settings = FunctionalLocalApiSettings.fromBrowserUri(
    Uri.parse('https://localhost:7235/'),
  )!;

  void compactViewport(WidgetTester tester) {
    tester.view
      ..physicalSize = const Size(320, 640)
      ..devicePixelRatio = 1
      ..padding = const FakeViewPadding(top: 30, bottom: 20);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewInsets);
  }

  Widget scaledApp(Widget home) => MaterialApp(
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: const TextScaler.linear(2),
        disableAnimations: true,
      ),
      child: child!,
    ),
    home: home,
  );

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Finder button(String label) => find.widgetWithText(FilledButton, label);

  EditableText control(WidgetTester tester, int index) =>
      tester.widget<EditableText>(find.byType(EditableText).at(index));

  testWidgets(
    '320px login supports username/password autofill and keyboard submit',
    (tester) async {
      compactViewport(tester);
      var loginCalls = 0;
      final api = fixture.makeApi((r) {
        switch (r.url.path) {
          case '/api/Auth/login':
            loginCalls++;
            expect(r.url.origin, 'https://localhost:7235');
            expect(jsonDecode(r.body)['identifier'], 'sample@example.invalid');
            expect(jsonDecode(r.body)['password'], 'synthetic-password');
            return fixture.response({...fixture.authJson, 'clinicId': 1});
          case '/api/Auth/me':
            return fixture.response({
              'userId': '9',
              'name': 'Тест',
              'role': 'Patient',
              'clinicId': '1',
            });
          default:
            return fixture.standard(r);
        }
      }, apiSettings: settings);
      await tester.pumpWidget(
        scaledApp(
          LivePatientFlow(
            settings: settings,
            api: api,
            landOnHomeAfterLogin: true,
          ),
        ),
      );
      await tap(tester, button('Үргэлжлүүлэх'));
      await tap(tester, button('Эхлэх'));

      expect(control(tester, 0).autofillHints, [AutofillHints.username]);
      expect(control(tester, 1).autofillHints, [AutofillHints.password]);
      expect(control(tester, 0).textInputAction, TextInputAction.next);
      expect(control(tester, 1).textInputAction, TextInputAction.done);
      await tap(tester, button('Нэвтрэх'));
      expect(control(tester, 0).focusNode.hasFocus, isTrue);
      expect(loginCalls, 0);

      tester.view.viewInsets = const FakeViewPadding(bottom: 210);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(EditableText).at(0),
        'sample@example.invalid',
      );
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      expect(control(tester, 1).focusNode.hasFocus, isTrue);
      await tester.enterText(
        find.byType(EditableText).at(1),
        'synthetic-password',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(loginCalls, 1);
      expect(api.authenticated, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Password Next skips visibility control and registration opens email review only',
    (tester) async {
      compactViewport(tester);
      var requests = 0;
      final api = fixture.makeApi((r) {
        requests++;
        return fixture.standard(r);
      }, apiSettings: settings);
      await tester.pumpWidget(
        scaledApp(LivePatientFlow(settings: settings, api: api)),
      );
      await tap(tester, button('Үргэлжлүүлэх'));
      await tap(tester, button('Эхлэх'));
      await tap(tester, find.text('Бүртгүүлэх'));

      expect(control(tester, 0).autofillHints, [AutofillHints.name]);
      expect(control(tester, 1).autofillHints, [
        AutofillHints.telephoneNumberNational,
      ]);
      expect(control(tester, 2).autofillHints, [AutofillHints.email]);
      expect(control(tester, 3).autofillHints, [AutofillHints.newPassword]);
      expect(control(tester, 4).autofillHints, [AutofillHints.newPassword]);
      for (final (index, value) in [
        (0, 'А. Тест'),
        (1, '99112233'),
        (2, 'sample@example.invalid'),
        (3, 'synthetic-password'),
      ]) {
        final field = find.byType(EditableText).at(index);
        await tester.ensureVisible(field);
        await tester.pumpAndSettle();
        await tester.enterText(field, value);
        await tester.testTextInput.receiveAction(TextInputAction.next);
        await tester.pumpAndSettle();
        expect(control(tester, index + 1).focusNode.hasFocus, isTrue);
      }
      await tester.enterText(
        find.byType(EditableText).at(4),
        'synthetic-password',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('Имэйл хаягаа баталгаажуулна уу'), findsOneWidget);
      expect(requests, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Profile editor retains on failure and returns on acknowledged save',
    (tester) async {
      compactViewport(tester);
      var writes = 0;
      final api = fixture.makeApi((r) {
        if (r.url.path == '/api/Auth/login') {
          return fixture.response({...fixture.authJson, 'clinicId': 1});
        }
        if (r.url.path == '/api/Patients/me' && r.method == 'PUT') {
          writes++;
          final payload = jsonDecode(r.body) as Map<String, dynamic>;
          return writes == 1
              ? fixture.response({'error': 'Хадгалж чадсангүй.'}, 500)
              : fixture.response({'id': 11, ...payload});
        }
        return fixture.standard(r);
      }, apiSettings: settings);
      final flow = LiveFlowController(api);
      addTearDown(flow.dispose);
      await flow.login('sample@example.invalid', 'synthetic-password');
      await flow.loadProfile();
      expect(flow.patient, isNotNull);
      await tester.pumpWidget(
        scaledApp(
          Scaffold(
            body: Builder(
              builder: (context) => FilledButton(
                child: const Text('Миний мэдээлэл'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ProfileSettingsScreen(flow: flow),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tap(tester, button('Миний мэдээлэл'));
      expect(find.byType(ProfileSettingsScreen), findsOneWidget);
      await tester.scrollUntilVisible(
        find.widgetWithText(TextFormField, 'Овог, нэр'),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(control(tester, 0).autofillHints, [AutofillHints.name]);
      expect(control(tester, 1).autofillHints, [
        AutofillHints.telephoneNumberNational,
      ]);
      expect(control(tester, 2).autofillHints, [
        AutofillHints.streetAddressLine1,
      ]);
      final save = button('Өөрчлөлт хадгалах');
      final phone = find.byType(EditableText).at(1);
      await tester.ensureVisible(phone);
      await tester.enterText(phone, '123');
      await tap(tester, save);
      expect(control(tester, 1).focusNode.hasFocus, isTrue);
      expect(writes, 0);
      await tester.enterText(phone, '12345678');
      await tap(tester, save);
      expect(writes, 1);
      expect(find.byType(ProfileSettingsScreen), findsOneWidget);
      expect(find.text('Хадгалж чадсангүй.'), findsOneWidget);
      await tap(tester, save);
      expect(writes, 2);
      expect(find.byType(ProfileSettingsScreen), findsNothing);
      expect(find.text('Миний мэдээлэл'), findsOneWidget);
      expect(flow.patient?.phone, '12345678');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
