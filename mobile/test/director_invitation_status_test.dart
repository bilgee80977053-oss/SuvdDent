import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexora_dental_mobile/live/director_catalog_api.dart';
import 'package:nexora_dental_mobile/live/director_catalog_screen.dart';

import 'director_catalog_test.dart' as fixture;

void main() {
  testWidgets('Director checks only selected inactive accounts and retries a failed read',
      (tester) async {
    const staff = '/api/admin/staff/doctors';
    const check = 'Урилгын төлөв шалгах';
    const pending = 'Урилга хүчинтэй';
    const absent = 'Идэвхтэй урилга байхгүй';
    final delayed = Completer<http.Response>();
    final paths = <String>[];
    final writes = <String>[];
    final client = MockClient((r) async {
      final path = r.url.path;
      if (r.method != 'GET') writes.add(path);
      if (path == staff) {
        return fixture.reply([
          for (final id in [20, 21, 22])
            if (!r.url.hasQuery || id == 22)
              {
                'userId': id,
                'fullName': 'Эмч $id',
                'email': 'doctor$id@example.invalid',
                'role': 'Doctor',
                'isActive': id == 22,
                'isEmailVerified': id == 22,
              },
        ]);
      }
      if (!path.startsWith('$staff/')) return fixture.normal(r);
      paths.add(path);
      expect(r.headers['authorization'], 'Bearer director-only-token');
      expect(r.headers['cache-control'], 'no-store');
      expect(r.followRedirects, isFalse);
      expect(r.url.query, isEmpty);
      if (paths.length == 2) return delayed.future;
      return fixture.reply({'isPending': path == '$staff/20/invitation-status'});
    });
    final api = DirectorCatalogApi(fixture.settings, client: client);
    await tester.pumpWidget(MaterialApp(
      home: DirectorCatalogScreen(settings: fixture.settings, api: api),
    ));
    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tester.enterText(find.byType(TextFormField).first, '99999999');
    await tester.enterText(find.byType(TextFormField).last, 'test-password');
    await tap(find.text('Захирлаар нэвтрэх'));
    await tap(find.text('Эмчийн аккаунтууд харах'));
    expect(find.text(check), findsNWidgets(2));
    expect(paths, isEmpty);
    await tap(find.text(check).first);
    expect(find.text(pending), findsOneWidget);
    final second = find.text(check).last;
    await tester.ensureVisible(second);
    await tester.pumpAndSettle();
    await tester.tap(second);
    await tester.pump();
    expect(find.text(pending), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsWidgets);
    delayed.complete(fixture.reply({}, 503));
    await tester.pumpAndSettle();
    expect(find.text(absent), findsNothing);
    await tap(find.text('Урилгын төлөвийг дахин шалгах'));
    expect(find.text(absent), findsOneWidget);
    await tap(find.widgetWithText(ChoiceChip, 'Идэвхтэй'));
    expect(find.text(check), findsNothing);
    expect(find.text(absent), findsNothing);
    await tap(find.widgetWithText(ChoiceChip, 'Бүгд'));
    expect(find.text(absent), findsNothing);
    await tap(find.text(check).first);
    expect(find.text(pending), findsOneWidget);
    await tap(find.byTooltip('Гарах'));
    expect(find.text(pending), findsNothing);
    expect(paths, [
      '$staff/20/invitation-status',
      '$staff/21/invitation-status',
      '$staff/21/invitation-status',
      '$staff/20/invitation-status',
    ]);
    expect(writes, ['/api/Auth/login']);
  });
}
