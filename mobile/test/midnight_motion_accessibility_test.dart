import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexora_dental_mobile/app/app_theme.dart';
import 'package:nexora_dental_mobile/app/clinical_widgets.dart';
import 'package:nexora_dental_mobile/app/midnight_motion.dart';

double contrast(Color first, Color second) {
  final a = first.computeLuminance();
  final b = second.computeLuminance();
  return a > b ? (a + .05) / (b + .05) : (b + .05) / (a + .05);
}

void main() {
  test('approved Midnight semantic color pairs meet WCAG AA text contrast', () {
    for (final (foreground, background) in [
      (MidnightColors.text, MidnightColors.canvas),
      (MidnightColors.text, MidnightColors.surface),
      (MidnightColors.muted, MidnightColors.surface),
      (MidnightColors.ice, MidnightColors.panel),
      (MidnightColors.canvas, MidnightColors.action),
      (MidnightColors.success, MidnightColors.successSurface),
      (MidnightColors.error, MidnightColors.errorSurface),
    ]) {
      expect(contrast(foreground, background), greaterThanOrEqualTo(4.5));
    }
  });

  testWidgets('one native action and reduced-motion-safe press and release', (
    tester,
  ) async {
    var activations = 0;
    var reduce = false;
    var enabled = true;
    const key = ValueKey('native-action');
    await tester.pumpWidget(
      MaterialApp(
        theme: MidnightTheme.data,
        home: StatefulBuilder(
          builder: (context, setState) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
            child: Scaffold(
              body: Center(
                child: MidnightPress(
                  enabled: enabled,
                  child: FilledButton(
                    key: key,
                    onPressed: enabled ? () => activations++ : null,
                    child: const Text('Үргэлжлүүлэх'),
                  ),
                ),
              ),
              floatingActionButton: FloatingActionButton(
                onPressed: () => setState(() {
                  if (enabled) {
                    enabled = false;
                  } else {
                    enabled = true;
                    reduce = true;
                  }
                }),
                child: const Icon(Icons.settings),
              ),
            ),
          ),
        ),
      ),
    );
    final button = find.byKey(key);
    final scale = find.byType(AnimatedScale);
    expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
    final pointer = await tester.startGesture(tester.getCenter(button));
    await tester.pump(const Duration(milliseconds: 30));
    expect(
      tester.widget<AnimatedScale>(scale).duration.inMilliseconds,
      MidnightMotion.press,
    );
    expect(tester.widget<AnimatedScale>(scale).scale, lessThan(1));
    await pointer.up();
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedScale>(scale).scale, 1);
    expect(
      tester.widget<AnimatedScale>(scale).duration.inMilliseconds,
      MidnightMotion.release,
    );
    expect(activations, 1);

    final canceled = await tester.startGesture(tester.getCenter(button));
    await canceled.cancel();
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedScale>(scale).scale, 1);
    expect(activations, 1);
    final secondary = await tester.startGesture(
      tester.getCenter(button),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pump();
    expect(tester.widget<AnimatedScale>(scale).scale, 1);
    await secondary.up();

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    final disabled = await tester.startGesture(tester.getCenter(button));
    await tester.pump();
    expect(tester.widget<AnimatedScale>(scale).scale, 1);
    await disabled.up();
    expect(activations, 1);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    final reduced = await tester.startGesture(tester.getCenter(button));
    await tester.pump();
    expect(scale, findsNothing);
    await reduced.up();
    expect(activations, 2);
  });

  testWidgets('all tab targets remain selectable at 320 px and large text', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final selected = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: MidnightTheme.data,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(2),
            padding: const EdgeInsets.only(bottom: 24),
          ),
          child: child!,
        ),
        home: Scaffold(
          bottomNavigationBar: ClinicalNavigation(
            activeIndex: 0,
            onHome: () => selected.add(0),
            onBook: () => selected.add(1),
            onAppointments: () => selected.add(2),
            onProfile: () => selected.add(3),
          ),
        ),
      ),
    );
    final tabs = find.descendant(
      of: find.byType(ClinicalNavigation),
      matching: find.byType(InkWell),
    );
    expect(tabs, findsNWidgets(4));
    for (var i = 0; i < 4; i++) {
      expect(tester.getSize(tabs.at(i)).shortestSide, greaterThanOrEqualTo(48));
      await tester.tap(tabs.at(i));
    }
    await tester.pumpAndSettle();
    expect(selected, [0, 1, 2, 3]);
    expect(tester.takeException(), isNull);
  });
}
