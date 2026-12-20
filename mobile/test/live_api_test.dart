import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexora_dental_mobile/app/nexora_app.dart';
import 'package:nexora_dental_mobile/app/patient_flow.dart';
import 'package:nexora_dental_mobile/live/dental_api.dart';
import 'package:nexora_dental_mobile/live/live_flow_controller.dart';
import 'package:nexora_dental_mobile/live/live_patient_flow.dart';
import 'package:nexora_dental_mobile/live/live_presentation.dart';
import 'package:nexora_dental_mobile/live/models.dart';

const settings = ApiSettings(
  baseUrl: 'https://development.invalid',
  clinicId: 7,
);

class _FunctionalBookingTestSettings extends ApiSettings {
  const _FunctionalBookingTestSettings()
    : super(baseUrl: 'https://localhost:7235', clinicId: 7);

  @override
  bool get isFunctionalLocal => true;
}

const authJson = {
  'token': 'synthetic-test-token',
  'userId': 9,
  'fullName': 'Тест',
  'role': 'Patient',
  'clinicId': 7,
};
const profileJson = {
  'id': 11,
  'fullName': 'Тест',
  'phone': '00000000',
  'dateOfBirth': null,
  'address': null,
};
const serviceJson = {
  'id': 3,
  'name': 'Тест үйлчилгээ',
  'description': '',
  'imagePath': null,
  'minPrice': 0,
  'maxPrice': null,
};
const doctorJson = {
  'id': 5,
  'fullName': 'Тест эмч',
  'specialty': 'Тест',
  'practiceStartYear': 2020,
  'biography': null,
  'photoPath': null,
};
const slotJson = {
  'startUtc': '2030-01-02T01:00:00Z',
  'endUtc': '2030-01-02T01:30:00Z',
};
const appointmentJson = {
  'id': 41,
  'doctorProfileId': 5,
  'serviceId': 3,
  'startUtc': '2030-01-02T01:00:00Z',
  'endUtc': '2030-01-02T01:30:00Z',
  'occupiedStartUtc': '2030-01-02T01:00:00Z',
  'occupiedEndUtc': '2030-01-02T01:30:00Z',
  'createdAtUtc': '2030-01-01T01:00:00Z',
  'clinicTimeZoneId': 'Asia/Ulaanbaatar',
  'status': 'Confirmed',
};
http.Response response(Object value, [int status = 200]) => http.Response(
  jsonEncode(value),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);
http.Response standard(http.Request request) {
  final day = request.url.queryParameters['date'];
  return switch (request.url.path) {
    '/api/Auth/login' => response(authJson),
    '/api/Auth/me' => response({
      'userId': '9',
      'name': 'Тест',
      'role': 'Patient',
      'clinicId': '7',
    }),
    '/api/Patients/me' => response(
      profileJson,
      request.method == 'POST' ? 201 : 200,
    ),
    '/api/appointments/services' => response([serviceJson]),
    '/api/appointments/doctors' => response([doctorJson]),
    '/api/appointments/slots' => response({
      'date': request.url.queryParameters['date'],
      'timeZoneId': 'Asia/Ulaanbaatar',
      'slots': [
        {'startUtc': '${day}T01:00:00Z', 'endUtc': '${day}T01:30:00Z'},
      ],
    }),
    '/api/appointments/me' => response({
      'page': int.parse(request.url.queryParameters['page']!),
      'pageSize': 20,
      'items': [appointmentJson],
    }),
    '/api/appointments' => response(appointmentJson, 201),
    _ => response({'message': 'Олдсонгүй.'}, 404),
  };
}

DentalApi makeApi(
  FutureOr<http.Response> Function(http.Request) handler, {
  Duration timeout = const Duration(seconds: 1),
  ApiSettings apiSettings = settings,
}) => DentalApi(
  apiSettings,
  client: MockClient((r) async => handler(r)),
  timeout: timeout,
);
Future<void> prepare(LiveFlowController f) async {
  f.enterClinic();
  await f.login('synthetic@example.invalid', 'synthetic-password');
  await f.loadProfile();
  await f.loadServices();
  f.selectService(f.services.single);
  await f.loadDoctors();
  f.selectDoctor(f.doctors.single);
  f.changeDate('2030-01-02');
  await f.loadSlots();
  f.selectSlot(f.availability!.slots.single);
  f.review();
}

void main() {
  test('LIVE settings require a real configured clinic and a server root', () {
    expect(const ApiSettings().isLive, isFalse);
    for (final s in [
      const ApiSettings(baseUrl: 'bad', clinicId: 7),
      const ApiSettings(baseUrl: 'https://development.invalid'),
      const ApiSettings(
        baseUrl: 'https://development.invalid/api',
        clinicId: 7,
      ),
      const ApiSettings(
        baseUrl: 'https://name:secret@development.invalid',
        clinicId: 7,
      ),
    ]) {
      expect(s.error, isNotNull);
    }
    expect(() => DentalApi(const ApiSettings()), throwsArgumentError);
    expect(settings.error, isNull);
  });
  testWidgets(
    'DEMO has no LIVE client or requests; invalid LIVE has no demo fallback',
    (tester) async {
      var requests = 0;
      final api = makeApi((r) {
        requests++;
        return standard(r);
      });
      addTearDown(api.close);
      await tester.pumpWidget(const NexoraDentalApp(settings: ApiSettings()));
      expect(find.byType(PatientFlow), findsOneWidget);
      expect(find.byType(LivePatientFlow), findsNothing);
      expect(requests, 0);
      await tester.pumpWidget(
        const NexoraDentalApp(
          settings: ApiSettings(baseUrl: 'https://development.invalid'),
        ),
      );
      expect(find.byType(LiveConfigurationError), findsOneWidget);
      expect(find.byType(PatientFlow), findsNothing);
      expect(requests, 0);
    },
  );
  test('Booking rejects another day and recovers on retry', () async {
    var wrongDay = false;
    final f = LiveFlowController(
      makeApi((r) {
        if (wrongDay && r.url.path == '/api/appointments/slots') {
          return response({
            'date': '2030-01-03',
            'timeZoneId': 'Asia/Ulaanbaatar',
            'slots': [slotJson],
          });
        }
        return standard(r);
      }),
    );
    addTearDown(f.dispose);
    await prepare(f);
    wrongDay = true;
    await f.loadSlots();
    expect(f.date, '2030-01-02');
    expect(f.error, 'Боломжит цагийн огноо буруу байна.');
    expect(f.availability, isNull);
    expect(f.slot, isNull);
    expect(f.requestId, isNull);
    wrongDay = false;
    await f.loadSlots();
    expect(f.error, isNull);
    expect(f.availability!.slots, hasLength(1));
  });

  test('Both slot endpoints check each start in the clinic time zone', () async {
    const date = '2030-01-02';
    var starts = ['2030-01-01T16:00:00Z', '2030-01-02T15:45:00Z'];
    final api = makeApi((r) {
      if (!r.url.path.endsWith('slots')) return standard(r);
      return response({
        'date': date,
        'timeZoneId': 'Asia/Ulaanbaatar',
        'slots': [
          for (final start in starts)
            {
              'startUtc': start,
              'endUtc': DateTime.parse(start)
                  .add(const Duration(minutes: 30))
                  .toIso8601String(),
            },
        ],
      });
    });
    addTearDown(api.close);
    await api.login('synthetic@example.invalid', 'synthetic-password');
    final reads = [
      () => api.slots(5, 3, date),
      () => api.rescheduleSlots(41, date),
    ];
    for (final read in reads) {
      final page = await read();
      expect(page.slots.map((s) => s.startUtc), starts.map(DateTime.parse));
    }
    for (final wrong in ['2030-01-01T15:45:00Z', '2030-01-02T16:00:00Z']) {
      starts = [slotJson['startUtc']!, wrong];
      for (final read in reads) {
        await expectLater(read(), throwsA(isA<ApiFailure>()));
      }
    }
  });

  test('Rescheduling slot discovery is authenticated and advisory', () async {
    const date = '2030-01-02';
    var dateFromServer = date;
    var discoveryCalls = 0;
    final api = makeApi((r) {
      if (r.url.path != '/api/appointments/41/reschedule-slots') {
        return standard(r);
      }
      discoveryCalls++;
      expect(r.method, 'GET');
      expect(r.url.queryParameters, {'date': date});
      expect(r.headers['authorization'], 'Bearer synthetic-test-token');
      expect(r.body, isEmpty);
      return response({
        'date': dateFromServer,
        'timeZoneId': 'Asia/Ulaanbaatar',
        'slots': [slotJson],
      });
    });
    addTearDown(api.close);
    await expectLater(
      api.rescheduleSlots(41, date),
      throwsA(isA<ApiFailure>()),
    );
    expect(discoveryCalls, 0);
    await api.login('synthetic@example.invalid', 'synthetic-password');
    final options = await api.rescheduleSlots(41, date);
    expect(options.date, date);
    expect(options.timeZoneId, 'Asia/Ulaanbaatar');
    expect(options.slots, hasLength(1));
    dateFromServer = '2030-01-03';
    await expectLater(
      api.rescheduleSlots(41, date),
      throwsA(isA<ApiFailure>()),
    );
    expect(discoveryCalls, 2);
  });

  test(
    'Login sends exact clinic contract and bearer auth; logout removes it',
    () async {
      final requests = <http.Request>[];
      final api = makeApi((r) {
        requests.add(r);
        return standard(r);
      });
      addTearDown(api.close);
      final session = await api.login(
        'synthetic@example.invalid',
        'synthetic-password',
      );
      expect(session.clinicId, 7);
      expect(api.authenticated, isTrue);
      expect(jsonDecode(requests.single.body), {
        'identifier': 'synthetic@example.invalid',
        'password': 'synthetic-password',
        'clinicId': 7,
      });
      expect(requests.single.headers.containsKey('authorization'), isFalse);
      await api.me();
      expect(
        requests.last.headers['authorization'],
        'Bearer synthetic-test-token',
      );
      api.clearSession();
      expect(api.authenticated, isFalse);
      await expectLater(
        api.services(),
        throwsA(isA<ApiFailure>().having((e) => e.status, 'status', 401)),
      );
    },
  );
  test('Pending registration resend uses the selected clinic without authentication', () async {
    final requests = <http.Request>[];
    final api = makeApi((request) {
      requests.add(request);
      return response({
        'message': 'Баталгаажуулалт шаардлагатай бол шинэ код илгээх хүсэлтийг боловсруулна.',
      });
    });
    addTearDown(api.close);
    final message = await api.resendRegistrationCode('pending@example.invalid');
    expect(message, contains('Баталгаажуулалт'));
    expect(requests.single.url.path, '/api/Auth/resend-code');
    expect(jsonDecode(requests.single.body), {
      'email': 'pending@example.invalid',
      'clinicId': 7,
    });
    expect(requests.single.headers.containsKey('authorization'), isFalse);
  });

  test('Email recovery needs successful verification response', () async {
    final requests = <http.Request>[];
    final api = makeApi((request) {
      requests.add(request);
      return response({
        'message': 'Бүртгэл амжилттай баталгаажлаа',
        'userId': 9,
      });
    });
    addTearDown(api.close);
    final receipt = await api.verifyRegistrationEmail(
      'pending@example.invalid',
      '274190',
    );
    expect(receipt.userId, 9);
    expect(requests.single.url.path, '/api/Auth/verify-email');
    expect(jsonDecode(requests.single.body), {
      'email': 'pending@example.invalid',
      'code': '274190',
      'clinicId': 7,
    });
    expect(api.authenticated, isFalse);
  });

  test('Login failure never creates an authenticated session', () async {
    final api = makeApi(
      (r) => response({'error': 'Нэвтрэх мэдээлэл буруу'}, 401),
    );
    addTearDown(api.close);
    await expectLater(api.login('test', 'wrong'), throwsA(isA<ApiFailure>()));
    expect(api.authenticated, isFalse);
  });
  test('Wrong clinic or role is rejected without retaining JWT', () async {
    for (final changes in [
      {'clinicId': 8},
      {'role': 'Director'},
    ]) {
      final api = makeApi((r) => response({...authJson, ...changes}));
      await expectLater(api.login('test', 'test'), throwsA(isA<ApiFailure>()));
      expect(api.authenticated, isFalse);
      api.close();
    }
  });
  test('Revoked authentication clears all patient and booking state', () async {
    var revoked = false;
    final f = LiveFlowController(
      makeApi((r) => revoked ? response({}, 401) : standard(r)),
    );
    addTearDown(f.dispose);
    await prepare(f);
    revoked = true;
    await f.loadAppointments(1);
    expect(f.session, isNull);
    expect(f.patient, isNull);
    expect(f.slot, isNull);
    expect(f.step, 0);
    expect(f.api.authenticated, isFalse);
  });
  test(
    'Clinic switching clears authentication, profile, booking and history',
    () async {
      final f = LiveFlowController(makeApi(standard));
      addTearDown(f.dispose);
      await prepare(f);
      await f.loadAppointments(1);
      f.changeClinic(
        DentalApi(
          const ApiSettings(
            baseUrl: 'https://development.invalid',
            clinicId: 8,
          ),
          client: MockClient((r) async => standard(r)),
        ),
      );
      expect(f.session, isNull);
      expect(f.patient, isNull);
      expect(f.service, isNull);
      expect(f.doctor, isNull);
      expect(f.slot, isNull);
      expect(f.history, isNull);
      expect(f.api.authenticated, isFalse);
    },
  );
  test(
    'Registration needs real verification response and subsequent login',
    () async {
      final requests = <http.Request>[];
      final f = LiveFlowController(
        makeApi((r) {
          requests.add(r);
          return response({'message': 'Баталгаажуулна уу.', 'userId': 9});
        }),
      );
      addTearDown(f.dispose);
      await f.register(
        'Тест',
        'synthetic@example.invalid',
        'synthetic-password',
        null,
      );
      expect(f.step, 2);
      expect(f.registration!.userId, 9);
      expect(f.session, isNull);
      expect(jsonDecode(requests.first.body)['clinicId'], 7);
      await f.verify('123456');
      expect(f.step, 1);
      expect(f.registration, isNull);
      expect(f.session, isNull);
      expect(jsonDecode(requests.last.body), {'userId': 9, 'code': '123456'});
    },
  );
  test(
    'SMTP and verification failures do not advance or bypass verification',
    () async {
      var status = 503;
      final f = LiveFlowController(
        makeApi(
          (r) => response({'error': 'Имэйл илгээхэд алдаа гарлаа.'}, status),
        ),
      );
      addTearDown(f.dispose);
      f.enterClinic();
      await f.register(
        'Тест',
        'synthetic@example.invalid',
        'synthetic-password',
        null,
      );
      expect(f.step, 1);
      expect(f.error, contains('Имэйл'));
      expect(f.registration, isNull);
      f.registration = VerificationReceipt.fromJson({
        'message': 'Тест',
        'userId': 9,
      });
      f.step = 2;
      status = 400;
      await f.verify('000000');
      expect(f.step, 2);
      expect(f.registration, isNotNull);
      expect(f.session, isNull);
    },
  );
  test(
    'Profile missing opens creation; creation sends no tenant or patient IDs',
    () async {
      http.Request? creation;
      final f = LiveFlowController(
        makeApi((r) {
          if (r.url.path == '/api/Patients/me') {
            if (r.method == 'GET') return response({}, 404);
            creation = r;
            return response({
              'id': 11,
              'fullName': 'Тест',
              'phone': '00000000',
            }, 201);
          }
          return standard(r);
        }),
      );
      addTearDown(f.dispose);
      await f.login('test', 'test');
      await f.loadProfile();
      expect(f.profileMissing, isTrue);
      expect(f.patient, isNull);
      await f.createProfile('Тест', '00000000');
      expect(f.patient!.id, 11);
      expect(f.profileMissing, isFalse);
      expect(jsonDecode(creation!.body), {
        'fullName': 'Тест',
        'phone': '00000000',
        'dateOfBirth': null,
        'address': null,
      });
    },
  );
  test('Real profile and catalogs parse; doctor filtering and slot query use exact IDs', () async {
    final requests = <http.Request>[];
    final f = LiveFlowController(
      makeApi((r) {
        requests.add(r);
        return standard(r);
      }),
    );
    addTearDown(f.dispose);
    await prepare(f);
    expect(f.patient!.fullName, 'Тест');
    expect(f.services.single.minPrice, 0);
    expect(
      requests
          .firstWhere((r) => r.url.path.endsWith('/doctors'))
          .url
          .queryParameters,
      {'serviceId': '3'},
    );
    expect(
      requests
          .firstWhere((r) => r.url.path.endsWith('/slots'))
          .url
          .queryParameters,
      {'doctorProfileId': '5', 'serviceId': '3', 'date': '2030-01-02'},
    );
    expect(f.slot!.startUtc.isUtc, isTrue);
    expect(
      ClinicClock.label(f.slot!.startUtc, f.availability!.timeZoneId),
      contains('09:00'),
    );
  });
  test(
    'Empty slots remain empty; unknown timezone never guesses an offset',
    () async {
      var zone = 'Asia/Ulaanbaatar';
      final f = LiveFlowController(
        makeApi(
          (r) => r.url.path.endsWith('/slots')
              ? response({
                  'date': r.url.queryParameters['date'],
                  'timeZoneId': zone,
                  'slots': [],
                })
              : standard(r),
        ),
      );
      addTearDown(f.dispose);
      await f.login('test', 'test');
      await f.loadServices();
      f.selectService(f.services.single);
      await f.loadDoctors();
      f.selectDoctor(f.doctors.single);
      await f.loadSlots();
      expect(f.availability!.slots, isEmpty);
      expect(f.slot, isNull);
      zone = 'Unknown/Zone';
      await f.loadSlots();
      expect(f.availability, isNull);
      expect(f.error, isNotNull);
    },
  );
  test(
    'Changing service, doctor and date clears dependent choices and intent',
    () async {
      final f = LiveFlowController(makeApi(standard));
      addTearDown(f.dispose);
      await prepare(f);
      f.changeDate('2030-01-03');
      expect(f.slot, isNull);
      expect(f.requestId, isNull);
      expect(f.availability, isNull);
      await f.loadSlots();
      f.selectSlot(f.availability!.slots.single);
      final otherDoctor = BookingDoctor.fromJson({...doctorJson, 'id': 6});
      f.doctors.add(otherDoctor);
      f.selectDoctor(otherDoctor);
      expect(f.slot, isNull);
      expect(f.availability, isNull);
      expect(f.requestId, isNull);
      final otherService = BookingService.fromJson({...serviceJson, 'id': 4});
      f.services.add(otherService);
      f.selectService(otherService);
      expect(f.doctor, isNull);
      expect(f.doctors, isEmpty);
      expect(f.slot, isNull);
    },
  );
  for (final status in [201, 200]) {
    test(
      'Booking HTTP $status displays only server returned details and exact request',
      () async {
        http.Request? booking;
        final f = LiveFlowController(
          makeApi((r) {
            if (r.url.path == '/api/appointments') {
              booking = r;
              return response(appointmentJson, status);
            }
            return standard(r);
          }),
        );
        addTearDown(f.dispose);
        await prepare(f);
        final id = f.requestId!;
        expect(
          id,
          matches(
            RegExp(
              r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
            ),
          ),
        );
        await f.book();
        expect(f.appointment!.id, 41);
        expect(f.appointment!.status, 'Confirmed');
        expect(jsonDecode(booking!.body), {
          'doctorProfileId': 5,
          'serviceId': 3,
          'startUtc': '2030-01-02T01:00:00.000Z',
          'requestId': id,
        });
      },
    );
  }
  test(
    '409 clears invalid slot; explicit refresh returns to server availability',
    () async {
      var slotRequests = 0;
      final f = LiveFlowController(
        makeApi((r) {
          if (r.url.path == '/api/appointments') return response({}, 409);
          if (r.url.path.endsWith('/slots')) slotRequests++;
          return standard(r);
        }),
      );
      addTearDown(f.dispose);
      await prepare(f);
      await f.book();
      expect(f.appointment, isNull);
      expect(f.conflict, isTrue);
      expect(f.slot, isNull);
      expect(f.requestId, isNull);
      expect(f.service, isNotNull);
      expect(f.doctor, isNotNull);
      await f.loadSlots();
      expect(slotRequests, 2);
      expect(f.step, 6);
      expect(f.conflict, isFalse);
      expect(f.availability, isNotNull);
    },
  );
  test(
    'Timeout preserves intent, blocks selection changes, retry reuses UUID',
    () async {
      final ids = <String>[];
      var attempts = 0;
      final api = makeApi((r) async {
        if (r.url.path == '/api/appointments') {
          ids.add(jsonDecode(r.body)['requestId'] as String);
          attempts++;
          if (attempts == 1) throw TimeoutException('synthetic');
          return response(appointmentJson, 200);
        }
        return standard(r);
      });
      final f = LiveFlowController(api);
      addTearDown(f.dispose);
      await prepare(f);
      final date = f.date;
      await f.book();
      expect(f.appointment, isNull);
      expect(f.uncertainBooking, isTrue);
      expect(f.error, contains('хугацаа'));
      f.changeDate('2030-01-03');
      expect(f.date, date);
      await f.book();
      expect(ids.length, 2);
      expect(ids.first, ids.last);
      expect(f.appointment!.id, 41);
    },
  );
  test(
    'Actual timeout is bounded and late response cannot create UI success',
    () async {
      final pending = Completer<http.Response>();
      final api = makeApi(
        (r) => r.url.path == '/api/appointments' ? pending.future : standard(r),
        timeout: const Duration(milliseconds: 20),
      );
      final f = LiveFlowController(api);
      addTearDown(f.dispose);
      await prepare(f);
      final id = f.requestId;
      await f.book();
      expect(f.uncertainBooking, isTrue);
      expect(f.appointment, isNull);
      expect(f.requestId, id);
      pending.complete(response(appointmentJson, 201));
      await Future<void>.delayed(Duration.zero);
      expect(f.appointment, isNull);
    },
  );
  test(
    'Rapid double taps send one booking; repeated success does not send again',
    () async {
      final pending = Completer<http.Response>();
      var count = 0;
      final f = LiveFlowController(
        makeApi((r) {
          if (r.url.path == '/api/appointments') {
            count++;
            return pending.future;
          }
          return standard(r);
        }),
      );
      addTearDown(f.dispose);
      await prepare(f);
      final first = f.book();
      await f.book();
      await Future<void>.delayed(Duration.zero);
      expect(count, 1);
      expect(f.busy, isTrue);
      pending.complete(response(appointmentJson, 201));
      await first;
      await f.book();
      expect(count, 1);
    },
  );
  test(
    'Logout while a request is pending cannot restore old clinic data',
    () async {
      final pending = Completer<http.Response>();
      final f = LiveFlowController(
        makeApi(
          (r) =>
              r.url.path.endsWith('/services') ? pending.future : standard(r),
        ),
      );
      addTearDown(f.dispose);
      await f.login('test', 'test');
      final loading = f.loadServices();
      f.logout();
      pending.complete(response([serviceJson]));
      await loading;
      expect(f.services, isEmpty);
      expect(f.session, isNull);
      expect(f.step, 0);
    },
  );
  test('Own appointments uses backend page/pageSize and parses all appointment fields', () async {
    final f = LiveFlowController(makeApi(standard));
    addTearDown(f.dispose);
    await f.login('test', 'test');
    await f.loadAppointments(2);
    expect(f.history!.page, 2);
    expect(f.history!.pageSize, 20);
    expect(f.history!.items.single.id, 41);
    expect(f.history!.items.single.occupiedEndUtc.isUtc, isTrue);
  });
  for (final status in [400, 401, 403, 404, 409, 429, 503, 500]) {
    test(
      'HTTP $status has safe Mongolian message and never exposes server secrets',
      () async {
        final api = makeApi(
          (r) => r.url.path == '/api/Auth/login'
              ? standard(r)
              : http.Response(
                  'StackTrace token=secret password=secret code=123456',
                  status,
                ),
        );
        addTearDown(api.close);
        await api.login('test', 'test');
        await expectLater(
          api.services(),
          throwsA(
            isA<ApiFailure>()
                .having((e) => e.status, 'status', status)
                .having(
                  (e) => e.message.contains('secret'),
                  'no secrets',
                  isFalse,
                ),
          ),
        );
      },
    );
  }
  test(
    'Malformed JSON and network failures are safe, with no synthetic fallback',
    () async {
      for (final result in [
        http.Response('not-json secret', 200),
        http.Response('{}', 200),
      ]) {
        final api = makeApi(
          (r) => r.url.path == '/api/Auth/login' ? standard(r) : result,
        );
        await api.login('test', 'test');
        await expectLater(
          api.services(),
          throwsA(
            isA<ApiFailure>().having(
              (e) => e.message,
              'message',
              contains('хариу буруу'),
            ),
          ),
        );
        api.close();
      }
      final api = makeApi((r) => throw http.ClientException('secret'));
      addTearDown(api.close);
      await expectLater(
        api.login('test', 'test'),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.message,
            'safe',
            isNot(contains('secret')),
          ),
        ),
      );
    },
  );
  test(
    'Credentials, JWT and verification codes produce no print output',
    () async {
      final logs = <String>[];
      await runZoned(
        () async {
          final api = makeApi(standard);
          await api.login('synthetic@example.invalid', 'synthetic-password');
          await api.me();
          api.close();
          final verification = makeApi(
            (r) => response({'message': 'Баталгаажлаа.', 'userId': 9}),
          );
          await verification.register(
            'Тест',
            'synthetic@example.invalid',
            'synthetic-password',
            null,
          );
          await verification.verify(9, '123456');
          verification.close();
        },
        zoneSpecification: ZoneSpecification(
          print: (_, parent, zone, line) => logs.add(line),
        ),
      );
      expect(logs, isEmpty);
    },
  );
  testWidgets(
    'LIVE login renders on a narrow screen and never reports fake booking success',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = makeApi(standard);
      await tester.pumpWidget(
        MaterialApp(
          home: LivePatientFlow(settings: settings, api: api),
        ),
      );
      await tester.tap(find.text('Цаг сонгох'));
      await tester.pumpAndSettle();
      expect(find.byType(TextFormField), findsNWidgets(2));
      await tester.enterText(
        find.byType(TextFormField).at(0),
        'synthetic@example.invalid',
      );
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'synthetic-password',
      );
      final login = find.widgetWithText(FilledButton, 'Нэвтрэх');
      await tester.ensureVisible(login);
      await tester.tap(login);
      await tester.pumpAndSettle();
      expect(find.text('Миний профайлыг авах'), findsOneWidget);
      expect(find.text('Захиалга амжилттай үүслээ.'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  for (final (failure, message) in const [
    (
      'offline',
      'Сервертэй холбогдож чадсангүй. Интернэт холболтоо шалгаад дахин оролдоно уу.',
    ),
    (
      'timeout',
      'Холболтын хугацаа дууслаа. Интернэт холболтоо шалгаад дахин оролдоно уу.',
    ),
    ('429', 'Хэт олон хүсэлт илгээсэн байна. Түр хүлээгээд дахин оролдоно уу.'),
    (
      '503',
      'Нэвтрэх үйлчилгээ түр ажиллахгүй байна. Түр хүлээгээд дахин оролдоно уу.',
    ),
  ]) {
    testWidgets('LIVE login retries only on user action after $failure', (
      tester,
    ) async {
      const loginPath = '/api/Auth/login';
      final paths = <String>[];
      final first = Completer<http.Response>();
      final api = makeApi((request) {
        paths.add(request.url.path);
        if (paths.length == 1) return first.future;
        return standard(request);
      });
      await tester.pumpWidget(
        MaterialApp(
          home: LivePatientFlow(settings: settings, api: api),
        ),
      );
      await tester.tap(find.text('Цаг сонгох'));
      await tester.pumpAndSettle();
      final fields = find.byType(TextFormField);
      final login = find.widgetWithText(FilledButton, 'Нэвтрэх');

      Future<void> submit() async {
        await tester.enterText(fields.first, 'synthetic@example.invalid');
        await tester.enterText(fields.last, 'synthetic-password');
        await tester.ensureVisible(login);
        await tester.tap(login);
      }

      await submit();
      await tester.tap(login);
      await tester.pump();
      expect(paths, [loginPath]);
      if (failure == 'offline') {
        first.completeError(http.ClientException('synthetic'));
      } else if (failure == 'timeout') {
        first.completeError(TimeoutException('synthetic'));
      } else {
        first.complete(response({'error': 'Түр алдаа'}, int.parse(failure)));
      }
      await tester.pumpAndSettle();
      expect(find.text(message), findsOneWidget);
      expect(find.text('Миний профайлыг авах'), findsNothing);
      expect(tester.widget<TextFormField>(fields.last).controller!.text, isEmpty);
      expect(paths, [loginPath]);

      await submit();
      await tester.pumpAndSettle();
      expect(paths, [loginPath, loginPath, '/api/Auth/me']);
      expect(find.text(message), findsNothing);
      expect(find.text('Миний профайлыг авах'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  test(
    'A second login clears previous patient selections before any response',
    () async {
      final f = LiveFlowController(makeApi(standard));
      addTearDown(f.dispose);
      await prepare(f);
      final login = f.login(
        'another-synthetic@example.invalid',
        'synthetic-password',
      );
      expect(f.patient, isNull);
      expect(f.service, isNull);
      expect(f.doctor, isNull);
      expect(f.slot, isNull);
      expect(f.requestId, isNull);
      await login;
    },
  );
  test(
    'Invalid successful booking response preserves the same uncertain intent',
    () async {
      final f = LiveFlowController(
        makeApi(
          (r) => r.url.path == '/api/appointments'
              ? response({}, 201)
              : standard(r),
        ),
      );
      addTearDown(f.dispose);
      await prepare(f);
      final id = f.requestId;
      await f.book();
      expect(f.appointment, isNull);
      expect(f.requestId, id);
      expect(f.uncertainBooking, isTrue);
    },
  );
  test(
    'Slot UTC instants use the returned Hovd timezone, not the device clock',
    () {
      expect(
        ClinicClock.label(DateTime.utc(2030, 1, 2, 1), 'Asia/Hovd'),
        contains('08:00'),
      );
    },
  );
  for (final expired in [false, true]) {
    final description = expired
        ? 'LIVE booking 401 returns to sign-in without replay or old selection'
        : 'LIVE logout after booking timeout starts a clean session without replay';
    testWidgets(description, (tester) async {
      var posts = 0, logins = 0;
      final api = makeApi((r) {
        if (r.url.path == '/api/Auth/login') logins++;
        if (r.method == 'POST' && r.url.path == '/api/appointments') {
          posts++;
          if (expired) return response({}, 401);
          throw TimeoutException('synthetic');
        }
        return standard(r);
      });
      await tester.pumpWidget(
        MaterialApp(home: LivePatientFlow(settings: settings, api: api)),
      );

      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      Future<void> press(String label) async {
        final button = find.widgetWithText(FilledButton, label);
        expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
        await tap(button);
      }

      const retry = 'Ижил хүсэлтээр дахин оролдох';
      const confirm = 'Захиалга баталгаажуулах';
      Future<void> signInAndOpenSlots({bool afterExpiry = false}) async {
        await press('Цаг сонгох');
        if (afterExpiry) {
          expect(find.text(DentalApi.messageFor(401)), findsOneWidget);
          expect(posts, 1);
        }
        await tester.enterText(
          find.byType(TextFormField).at(0),
          'synthetic@example.invalid',
        );
        await tester.enterText(
          find.byType(TextFormField).at(1),
          'synthetic-password',
        );
        await press('Нэвтрэх');
        expect(find.text(retry), findsNothing);
        expect(find.byType(BookingTimeSummary), findsNothing);
        await press('Миний профайлыг авах');
        await press('Үйлчилгээ авах');
        await tap(find.text('Тест үйлчилгээ'));
        await tap(find.text('Энэ үйлчилгээгээр цаг захиалах'));
        await tap(find.text('Тест эмч'));
        await press('Огноо, цаг сонгох');
        final choices = tester.widget<LiveSlotChoices>(
          find.byType(LiveSlotChoices),
        );
        expect(choices.selected, isNull);
        expect(choices.enabled, isTrue);
        expect(find.byType(BookingTimeSummary), findsNothing);
        expect(find.text(retry), findsNothing);
      }

      await signInAndOpenSlots();
      await tap(find.text('09:00'));
      await press('Захиалгыг хянах');
      await press(confirm);
      expect(posts, 1);
      if (expired) {
        expect(api.authenticated, isFalse);
        expect(logins, 1);
        expect(find.text(confirm), findsNothing);
        expect(find.byIcon(Icons.logout), findsNothing);
        expect(find.widgetWithText(FilledButton, 'Цаг сонгох'), findsOneWidget);
      } else {
        expect(find.text(retry), findsOneWidget);
        expect(find.text(confirm), findsNothing);
        final logout = find.widgetWithIcon(IconButton, Icons.logout);
        expect(tester.widget<IconButton>(logout).onPressed, isNotNull);
        await tester.tap(logout);
        await tester.pumpAndSettle();
      }
      expect(find.text(retry), findsNothing);
      expect(find.byType(BookingTimeSummary), findsNothing);

      await signInAndOpenSlots(afterExpiry: expired);
      expect(logins, 2);
      await tap(find.text('09:00'));
      await press('Захиалгыг хянах');
      expect(find.text(confirm), findsOneWidget);
      expect(find.text(retry), findsNothing);
      expect(posts, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final (functional, throttledRetry, description) in [
    (
      false,
      false,
      'LIVE eight-step login booking uses mocked API responses and paginated history',
    ),
    (
      true,
      false,
      'Functional booking exposes saved email consent before confirmation',
    ),
    (
      false,
      true,
      'LIVE booking keeps the same intent after timeout then throttled retry',
    ),
  ]) {
    testWidgets(
      description,
      (tester) async {
        var bookings = 0, preferenceWrites = 0;
        final bookingBodies = <String>[];
        final currentSettings = functional
            ? const _FunctionalBookingTestSettings()
            : settings;
        final slotDates = <String>[];
        final api = makeApi((r) {
          if (r.url.path == '/api/notification-preferences/me') {
            expect(functional, isTrue);
            expect(r.url.origin, 'https://localhost:7235');
            expect(r.followRedirects, isFalse);
            if (r.method == 'PUT') {
              preferenceWrites++;
              expect(jsonDecode(r.body), {
                'emailEnabled': true,
                'smsEnabled': true,
              });
            }
            return response({
              'emailEnabled': preferenceWrites > 0,
              'smsEnabled': true,
              'isEmailVerified': true,
              'isPhoneVerified': false,
            });
          }
          if (r.url.path == '/api/appointments') {
            if (functional) expect(preferenceWrites, 1);
            bookings++;
            if (throttledRetry) {
              bookingBodies.add(r.body);
              if (bookings == 1) throw TimeoutException('synthetic');
              if (bookings == 2) return response({}, 429);
            }
          }
          if (r.url.path == '/api/appointments/slots') {
            slotDates.add(r.url.queryParameters['date']!);
          }
          return standard(r);
        }, apiSettings: currentSettings);
        await tester.pumpWidget(
          MaterialApp(
            home: LivePatientFlow(settings: currentSettings, api: api),
          ),
        );
        Future<void> press(String text) async {
          final target = find.widgetWithText(FilledButton, text);
          await tester.ensureVisible(target);
          await tester.pumpAndSettle();
          await tester.ensureVisible(target);
          await tester.pumpAndSettle();
          await tester.tap(target);
          await tester.pumpAndSettle();
        }

        await press(functional ? 'Үргэлжлүүлэх' : 'Цаг сонгох');
        if (functional) await press('Эхлэх');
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
        await tester.tap(find.text('Тест үйлчилгээ'));
        await tester.pumpAndSettle();
        // The Figma LIVE flow opens the service details before booking.
        await tester.tap(
          find.text(
            functional
                ? 'Эмчилгээний цаг захиалах'
                : 'Энэ үйлчилгээгээр цаг захиалах',
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Тест эмч'));
        await tester.pumpAndSettle();
        await press('Огноо, цаг сонгох');
        expect(slotDates, hasLength(1));
        final alternate = find.widgetWithText(
          OutlinedButton,
          'Өөр огноо сонгох',
        );
        await tester.ensureVisible(alternate);
        await tester.pumpAndSettle();
        expect(alternate.hitTestable(), findsOneWidget);
        await tester.tap(alternate);
        await tester.pumpAndSettle();
        final picker = tester.widget<DropdownButtonFormField<DateTime>>(
          find.byType(DropdownButtonFormField<DateTime>),
        );
        final alternateDay = BookingDateWindow.dates(
          DateTime.now(),
          'Asia/Ulaanbaatar',
        ).firstWhere((date) => calendarDate(date) != slotDates.single);
        picker.onChanged!(alternateDay);
        await tester.pumpAndSettle();
        await press('Сонгох');
        expect(slotDates, hasLength(2));
        expect(slotDates.last, calendarDate(alternateDay));
        final slot = find.text('09:00');
        await tester.ensureVisible(slot);
        await tester.tap(slot);
        await tester.pumpAndSettle();
        expect(find.text('Улаанбаатарын цагаар'), findsOneWidget);
        expect(find.text('30 минут'), findsOneWidget);
        await press('Захиалгыг хянах');
        expect(find.text('Захиалга амжилттай үүслээ.'), findsNothing);
        final consent = find.widgetWithText(
          OutlinedButton,
          'Имэйл мэдэгдэл тохируулах',
        );
        if (functional) {
          await tester.ensureVisible(consent);
          await tester.pumpAndSettle();
          await tester.tap(consent);
          await tester.pumpAndSettle();
          expect(find.byType(SwitchListTile), findsOneWidget);
          expect(find.textContaining('SMS'), findsNothing);
          expect(
            tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
            isFalse,
          );
          expect(bookings, 0);
          expect(preferenceWrites, 0);
          await tester.tap(find.byType(SwitchListTile));
          await tester.pumpAndSettle();
          await press('Тохиргоо хадгалах');
          expect(preferenceWrites, 1);
          expect(bookings, 0);
          await tester.pageBack();
          await tester.pumpAndSettle();
        } else {
          expect(consent, findsNothing);
        }
        await press('Захиалга баталгаажуулах');
        expect(bookings, 1);
        if (throttledRetry) {
          const retry = 'Ижил хүсэлтээр дахин оролдох';
          await press(retry);
          expect(bookings, 2);
          expect(find.text(retry), findsOneWidget);
          expect(find.text('Захиалга баталгаажуулах'), findsNothing);
          await press(retry);
          expect(bookings, 3);
          expect(bookingBodies.toSet(), hasLength(1));
        }
        expect(
          find.text(
            functional
                ? 'Таны захиалга баталгаажлаа!'
                : 'Захиалга амжилттай үүслээ.',
          ),
          findsOneWidget,
        );
        expect(find.text('Баталгаажсан захиалга'), findsOneWidget);
        expect(find.text('Захиалгын дугаар: №41'), findsOneWidget);
        await tester.tap(find.byTooltip('Миний захиалгууд'));
        await tester.pumpAndSettle();
        expect(find.text('Хуудас 1'), findsOneWidget);
        expect(find.text('Баталгаажсан захиалга'), findsOneWidget);
        expect(find.text('Захиалгын дугаар: №41'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets(
    'LIVE registration validates fields, waits for email code response and returns to login',
    (tester) async {
      var registrations = 0, verifications = 0, reissues = 0;
      final api = makeApi((r) {
        if (r.url.path.endsWith('/register')) {
          registrations++;
          expect(jsonDecode(r.body)['verificationMethod'], 'email');
          return response({
            'message': 'Код илгээлээ.',
            'userId': 9,
            'registrationToken': 'synthetic-start',
            'retryAfterSeconds': 60,
          });
        }
        if (r.url.path.endsWith('/registration-code')) {
          reissues++;
          final body = jsonDecode(r.body);
          expect(body['verificationMethod'], 'email');
          expect(body['registrationToken'], 'synthetic-start');
          return response({
            'message': 'Код илгээлээ.',
            'userId': 9,
            'registrationToken': 'synthetic-resent',
            'retryAfterSeconds': 60,
          });
        }
        if (r.url.path.endsWith('/verify')) {
          verifications++;
          final body = jsonDecode(r.body);
          expect(body['registrationToken'], 'synthetic-resent');
          if (body['code'] == '000000') {
            return response({
              'error': 'Код буруу',
              'reason': 'invalid_code',
            }, 400);
          }
          if (body['code'] == '111111') {
            return response({
              'error': 'Хугацаа дууссан',
              'reason': 'expired_code',
            }, 400);
          }
          return response({'message': 'Бүртгэл баталгаажлаа.', 'userId': 9});
        }
        return standard(r);
      });
      await tester.pumpWidget(
        MaterialApp(
          home: LivePatientFlow(settings: settings, api: api),
        ),
      );
      Future<void> press(String text) async {
        final target = find.widgetWithText(FilledButton, text);
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await press('Цаг сонгох');
      await tester.tap(find.text('Бүртгүүлэх'));
      await tester.pumpAndSettle();
      await press('Бүртгэл үүсгэх');
      expect(registrations, 0);
      expect(find.text('Энэ талбарыг бөглөнө үү.'), findsWidgets);
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'Тест');
      await tester.enterText(fields.at(1), '99112233');
      await tester.enterText(fields.at(2), 'synthetic@example.invalid');
      await tester.enterText(fields.at(3), 'synthetic-password');
      await tester.ensureVisible(fields.at(4));
      await tester.pumpAndSettle();
      await tester.enterText(fields.at(4), 'different-password');
      await press('Бүртгэл үүсгэх');
      expect(registrations, 0);
      expect(find.text('Хоёр нууц үг таарахгүй байна.'), findsOneWidget);
      await tester.enterText(fields.at(4), 'synthetic-password');
      await press('Бүртгэл үүсгэх');
      expect(registrations, 0);
      expect(find.text('Имэйл хаягаа баталгаажуулна уу'), findsOneWidget);
      expect(find.text('s•••@e•••'), findsOneWidget);
      expect(find.textContaining('SMS'), findsNothing);
      expect(find.text('•••• 33'), findsNothing);
      expect(find.text('synthetic@example.invalid'), findsNothing);
      await press('Код авах');
      expect(registrations, 1);
      expect(verifications, 0);
      expect(api.authenticated, isFalse);
      expect(find.text('Дахин хүсэх хүртэл 01:00'), findsOneWidget);
      final resend = find.widgetWithText(OutlinedButton, 'Код дахин авах');
      expect(tester.widget<OutlinedButton>(resend).onPressed, isNull);
      expect(find.text('Баталгаажуулах аргаа солих'), findsNothing);
      expect(find.text('s•••@e•••'), findsOneWidget);
      await tester.pump(const Duration(seconds: 60));
      expect(tester.widget<OutlinedButton>(resend).onPressed, isNotNull);
      await tester.ensureVisible(resend);
      await tester.pumpAndSettle();
      await tester.tap(resend);
      await tester.pumpAndSettle();
      expect(reissues, 1);
      expect(find.text('s•••@e•••'), findsOneWidget);
      expect(find.textContaining('SMS'), findsNothing);
      final otp = find.byKey(const ValueKey('otp-input'));
      expect(find.byKey(const ValueKey('otp-cell-5')), findsOneWidget);
      expect(tester.widget<TextFormField>(otp).enabled, isTrue);
      expect(
        tester
            .widget<EditableText>(
              find.descendant(of: otp, matching: find.byType(EditableText)),
            )
            .autofillHints,
        contains(AutofillHints.oneTimeCode),
      );
      // One paste fills all six cells, preserves leading zeros and strips
      // separators/extra digits before sending to the server.
      await tester.enterText(otp, '00-00 00x9');
      await tester.pumpAndSettle();
      for (var index = 0; index < 6; index++) {
        expect(find.byKey(ValueKey('otp-mask-$index')), findsOneWidget);
      }
      await press('Код шалгах');
      expect(verifications, 1);
      expect(find.text('Баталгаажуулах код буруу байна.'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Код шалгах'), findsOneWidget);
      expect(api.authenticated, isFalse);
      await tester.enterText(otp, '111111');
      await press('Код шалгах');
      expect(verifications, 2);
      expect(
        find.text('Кодын хугацаа дууссан. Шинэ код хүснэ үү.'),
        findsOneWidget,
      );
      await tester.enterText(otp, '123456');
      await press('Код шалгах');
      expect(verifications, 3);
      expect(find.widgetWithText(FilledButton, 'Нэвтрэх'), findsOneWidget);
      expect(find.byType(TextFormField), findsNWidgets(2));
      expect(api.authenticated, isFalse);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Unavailable registration email leaves the masked review and does not open OTP',
    (tester) async {
      var requests = 0;
      final api = makeApi((r) {
        expect(r.url.path, '/api/Auth/register');
        expect(jsonDecode(r.body)['verificationMethod'], 'email');
        requests++;
        // Provider configuration unavailable before saving a pending account.
        return response({
          'error': 'Имэйл үйлчилгээ түр ажиллахгүй байна.',
          'reason': 'delivery_unavailable',
        }, 503);
      });
      await tester.pumpWidget(
        MaterialApp(
          home: LivePatientFlow(settings: settings, api: api),
        ),
      );
      Future<void> press(String text) async {
        final target = find.widgetWithText(FilledButton, text);
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await press('Цаг сонгох');
      await tester.tap(find.text('Бүртгүүлэх'));
      await tester.pumpAndSettle();
      final fields = find.byType(TextFormField);
      final inputs = [
        'Тест',
        '99112233',
        'synthetic@example.invalid',
        'synthetic-password',
        'synthetic-password',
      ];
      for (var i = 0; i < inputs.length; i++) {
        await tester.ensureVisible(fields.at(i));
        await tester.pumpAndSettle();
        await tester.enterText(fields.at(i), inputs[i]);
      }
      await press('Бүртгэл үүсгэх');
      await press('Код авах');
      expect(requests, 1);
      expect(api.authenticated, isFalse);
      expect(find.text('Имэйл хаягаа баталгаажуулна уу'), findsOneWidget);
      expect(find.text('s•••@e•••'), findsOneWidget);
      expect(
        find.text(
          'Баталгаажуулах код илгээж чадсангүй. Түр хүлээгээд дахин оролдоно уу.',
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('otp-input')), findsNothing);
      expect(find.textContaining('SMS'), findsNothing);
      expect(
        find.widgetWithText(OutlinedButton, 'Бүртгэлийн мэдээлэл засах'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );
  test(
    'Failed delivery retains a protected pending context for explicit fallback',
    () async {
      final api = makeApi((r) {
        final body = jsonDecode(r.body) as Map<String, dynamic>;
        expect(r.headers['authorization'], isNull);
        expect(r.headers['cache-control'], 'no-store');
        if (r.url.path.endsWith('/register')) {
          expect(body['verificationMethod'], 'sms');
          return response({
            'error': 'Код илгээж чадсангүй',
            'reason': 'delivery_unavailable',
            'userId': 9,
            'registrationToken': 'synthetic-recovery',
            'retryAfterSeconds': 60,
          }, 503);
        }
        expect(r.url.path, '/api/Auth/registration-code');
        expect(body, {
          'userId': 9,
          'verificationMethod': 'email',
          'registrationToken': 'synthetic-recovery',
        });
        return response({
          'error': 'Түр хүлээнэ үү',
          'reason': 'retry_cooldown',
          'retryAfterSeconds': 19,
        }, 429);
      });
      final flow = LiveFlowController(api)..enterClinic();
      addTearDown(flow.dispose);
      await flow.registerWithMethod(
        'Тест',
        'synthetic@example.invalid',
        'synthetic-password',
        '99112233',
        RegistrationMethod.sms,
      );
      expect(flow.step, 1);
      expect(flow.error, contains('код илгээж чадсангүй'));
      expect(flow.registration?.registrationToken, 'synthetic-recovery');
      expect(flow.registrationRetryAfterSeconds, 60);
      expect(api.authenticated, isFalse);
      await flow.requestRegistrationCode(RegistrationMethod.email);
      expect(flow.step, 1);
      expect(flow.registrationRetryAfterSeconds, 19);
      expect(flow.registration?.registrationToken, 'synthetic-recovery');
      expect(api.authenticated, isFalse);
    },
  );
  testWidgets('Reconfiguring the LIVE widget clears the old clinic session', (
    tester,
  ) async {
    final first = makeApi(standard);
    await first.login('synthetic@example.invalid', 'synthetic-password');
    await tester.pumpWidget(
      MaterialApp(
        home: LivePatientFlow(settings: settings, api: first),
      ),
    );
    const otherSettings = ApiSettings(
      baseUrl: 'https://development.invalid',
      clinicId: 8,
    );
    var requests = 0;
    final second = DentalApi(
      otherSettings,
      client: MockClient((r) async {
        requests++;
        return standard(r);
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: LivePatientFlow(settings: otherSettings, api: second),
      ),
    );
    expect(first.authenticated, isFalse);
    expect(second.authenticated, isFalse);
    expect(requests, 0);
    expect(find.text('Сайн байна уу!'), findsOneWidget);
    expect(find.text('Дархан-Уул • Suvd Dent'), findsOneWidget);
    expect(find.text('Цаг сонгох'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  test('A failed conflict refresh keeps the slot screen available for another retry', () async {
    var failRefresh = false;
    final f = LiveFlowController(
      makeApi((r) {
        if (r.url.path == '/api/appointments') return response({}, 409);
        if (r.url.path.endsWith('/slots') && failRefresh) {
          throw http.ClientException('synthetic');
        }
        return standard(r);
      }),
    );
    addTearDown(f.dispose);
    await prepare(f);
    await f.book();
    failRefresh = true;
    await f.loadSlots();
    expect(f.step, 6);
    expect(f.error, isNotNull);
    expect(f.slot, isNull);
    expect(f.availability, isNull);
    failRefresh = false;
    await f.loadSlots();
    expect(f.availability, isNotNull);
    expect(f.error, isNull);
  });
}
