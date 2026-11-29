import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexora_dental_mobile/app/midnight_auth.dart';

void main() {
  testWidgets('Midnight welcome fits 320px text scale 2 and continues', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(320, 540)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          backgroundColor: MidnightAuthColors.canvas,
          body: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 540),
              textScaler: TextScaler.linear(2),
              disableAnimations: true,
            ),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [MidnightWelcome(onContinue: () => calls++)],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('SuvdDent'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    expect(find.byType(AnimatedScale), findsNothing);
    final button = find.byKey(const ValueKey('midnight-welcome-continue'));
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Midnight auth titles cover review and OTP without overflow', (
    tester,
  ) async {
    for (final (stage, title) in [
      (MidnightAuthStage.login, 'Эргээд тавтай морил'),
      (MidnightAuthStage.registration, 'Бүртгэл үүсгэх'),
      (MidnightAuthStage.emailReview, 'Имэйл хаягаа баталгаажуулна уу'),
      (MidnightAuthStage.otp, 'Зургаан оронтой код'),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: MidnightAuthColors.canvas,
            body: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 288,
                  child: ListView(children: [MidnightAuthIntro(stage: stage)]),
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text(title), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('Press motion releases on cancellation and sends no gesture', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: MidnightPressFeedback(
              child: FilledButton(
                onPressed: () => calls++,
                child: const Text('Үргэлжлүүлэх'),
              ),
            ),
          ),
        ),
      ),
    );
    final button = find.byType(FilledButton);
    final start = await tester.startGesture(tester.getCenter(button));
    await tester.pump(const Duration(milliseconds: 65));
    final motion = find.byType(AnimatedScale);
    expect(tester.widget<AnimatedScale>(motion).scale, lessThan(1));
    await start.cancel();
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedScale>(motion).scale, 1);
    expect(calls, 0);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(calls, 1);
  });
}
