import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexora_dental_mobile/live/clinical_service_details.dart';
import 'package:nexora_dental_mobile/live/live_presentation.dart';
import 'package:nexora_dental_mobile/live/models.dart';

void main() {
  final midnight =
      ColorScheme.fromSeed(
        seedColor: const Color(0xFF5BB4FF),
        brightness: Brightness.dark,
      ).copyWith(
        surface: const Color(0xFF101D32),
        primaryContainer: const Color(0xFF153052),
        onPrimaryContainer: const Color(0xFFDAEAFF),
      );

  testWidgets('service details uses the active surface and closes normally', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(colorScheme: midnight),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => ClinicalServiceDetails.show(
                context,
                category: 'Шүдний үзлэг',
                isAcademic: true,
              ),
              child: const Text('Нээх'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Нээх'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(
      tester.widget<BottomSheet>(find.byType(BottomSheet)).backgroundColor,
      midnight.surface,
    );
    expect(find.text('ҮЙЛЧИЛГЭЭНИЙ ТАНИЛЦУУЛГА'), findsOneWidget);
    expect(find.text('Хаах'), findsOneWidget);
    await tester.tap(find.text('Хаах'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('confirmed history uses the semantic Midnight status pair', (
    tester,
  ) async {
    final appointment = Appointment.fromJson({
      'id': 42,
      'doctorProfileId': 5,
      'serviceId': 9,
      'doctorName': 'Сургалтын эмч',
      'serviceName': 'Шүдний үзлэг',
      'startUtc': '2026-12-01T01:00:00Z',
      'endUtc': '2026-12-01T01:30:00Z',
      'occupiedStartUtc': '2026-12-01T01:00:00Z',
      'occupiedEndUtc': '2026-12-01T01:30:00Z',
      'createdAtUtc': '2026-11-29T07:00:00Z',
      'clinicTimeZoneId': 'Asia/Ulaanbaatar',
      'status': 'Confirmed',
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(colorScheme: midnight),
        home: Scaffold(
          body: SingleChildScrollView(
            child: AppointmentDetailsCard(appointment: appointment),
          ),
        ),
      ),
    );
    final icon = find.byIcon(Icons.event_available_outlined);
    expect(tester.widget<Icon>(icon).color, midnight.onPrimaryContainer);
    expect(
      find.ancestor(
        of: icon,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is DecoratedBox &&
              widget.decoration is BoxDecoration &&
              (widget.decoration as BoxDecoration).color ==
                  midnight.primaryContainer,
        ),
      ),
      findsOneWidget,
    );
    expect(find.text('Сургалтын эмч'), findsOneWidget);
    expect(find.text('Шүдний үзлэг'), findsOneWidget);
  });
}
