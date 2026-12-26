import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'dental_api.dart';
import 'models.dart';

/// Director catalog access is intentionally separate from patient auth.
/// No credentials or bearer token are persisted on disk.
class DirectorCatalogApi {
  final ApiSettings settings;
  final http.Client client;
  final Duration timeout;
  String? _token;
  int _generation = 0;

  DirectorCatalogApi(
    this.settings, {
    http.Client? client,
    this.timeout = const Duration(seconds: 20),
  }) : client = client ?? http.Client() {
    if (!settings.isLive || settings.error != null) {
      throw ArgumentError('A configured LIVE clinic is required.');
    }
  }

  bool get authenticated => _token != null;

  void logout() {
    _generation++;
    _token = null;
  }

  void close() {
    logout();
    client.close();
  }

  Future<dynamic> _call(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
    String? temporaryToken,
    bool needsAuth = true,
    Set<int> accepted = const {200},
  }) async {
    final generation = _generation;
    final token = temporaryToken ?? _token;
    if (needsAuth && token == null) {
      throw const ApiFailure('Захирлын эрхээр нэвтэрнэ үү.', 401);
    }
    final uri = Uri.parse(settings.baseUrl).replace(path: path, queryParameters: query);
    final request = http.Request(method, uri)
      ..headers['Accept'] = 'application/json';
    final directoryRead = method == 'GET' &&
        (path.startsWith('/api/admin/Doctors') ||
            path.startsWith('/api/admin/staff/doctors') ||
            path.startsWith('/api/admin/services/'));
    if (directoryRead) {
      request.followRedirects = false;
      request.headers['Cache-Control'] = 'no-store';
    }
    if (path.startsWith('/api/Clinic/me/')) {
      request.followRedirects = false;
      request.headers['Cache-Control'] = 'no-store';
    }
    if (needsAuth) request.headers['Authorization'] = 'Bearer $token';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    http.Response response;
    try {
      if (directoryRead || path.startsWith('/api/Clinic/me/')) {
        response = await client
            .send(request)
            .then(http.Response.fromStream)
            .timeout(timeout);
      } else {
        response = await http.Response.fromStream(
          await client.send(request),
        ).timeout(timeout);
      }
    } on TimeoutException {
      throw const ApiFailure('Серверийн хариу удааширлаа. Дахин шалгана уу.');
    } on http.ClientException {
      throw const ApiFailure('Сервертэй холбогдох боломжгүй. API болон CORS-ийг шалгана уу.');
    }
    if (_generation != generation) {
      throw const ApiFailure('Нэвтрэх төлөв өөрчлөгдлөө.');
    }
    if (!accepted.contains(response.statusCode)) {
      if (response.statusCode == 401 && needsAuth && temporaryToken == null) {
        logout();
      }
      throw ApiFailure(DentalApi.messageFor(response.statusCode), response.statusCode);
    }
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const ApiFailure('Серверийн хариу буруу байна.');
    }
  }

  Future<DirectorLocation> location() async => DirectorLocation.fromJson(
    object(await _call('GET', '/api/Clinic/me/location')),
  );

  Future<DirectorLocation> confirmZone(DirectorLocation current) async {
    if (!current.canConfirm) throw const ApiFailure('Байршлыг шалгана уу.');
    final row = DirectorLocation.fromJson(object(await _call(
      'POST',
      '/api/Clinic/me/timezone-confirmation',
      body: {'version': current.version, 'timeZoneId': current.suggested},
    )));
    if (row.effective != current.suggested || row.version == current.version ||
        row.address != current.address || row.codes != current.codes) {
      throw const ApiFailure('Цагийн бүсийг дахин шалгана уу.');
    }
    return row;
  }

  Future<void> login(String identifier, String password) async {
    logout();
    final generation = _generation;
    final result = await _call(
      'POST',
      '/api/Auth/login',
      needsAuth: false,
      body: {
        'identifier': identifier,
        'password': password,
        'clinicId': settings.clinicId,
      },
    );
    final session = AuthSession.fromJson(object(result));
    if (session.clinicId != settings.clinicId || session.role != 'Director') {
      throw const ApiFailure('Зөвхөн энэ эмнэлгийн Director эрхээр нэвтрэх боломжтой.', 403);
    }
    final identity = AuthIdentity.fromJson(object(await _call(
      'GET',
      '/api/Auth/me',
      temporaryToken: session.token,
    )));
    if (identity.role != 'Director' ||
        identity.clinicId != '${settings.clinicId}' ||
        identity.userId != '${session.userId}' ||
        _generation != generation) {
      throw const ApiFailure('Захирлын бүртгэлийг баталгаажуулж чадсангүй.', 403);
    }
    _token = session.token;
  }

  Future<List<DirectorService>> services() async {
    final result = await _call('GET', '/api/admin/services');
    return (result as List)
        .map((item) => DirectorService.fromJson(object(item)))
        .where((item) => item.clinicId == settings.clinicId)
        .toList();
  }

  // Director-only read of the existing doctor roster; no placeholder doctors.
  Future<List<DirectorDoctor>> doctors() async {
    final result = await _call('GET', '/api/admin/Doctors');
    return (result as List)
        .map((item) => DirectorDoctor.fromJson(object(item)))
        .toList();
  }

  // The profile and service assignments share the doctor's version.
  Future<({DirectorDoctor profile, DirectorDoctorServiceCatalog? links})>
  doctorOverview(int id) async {
    if (id <= 0) throw const ApiFailure('Эмчийн бүртгэл буруу байна.');
    final generation = _generation;
    final data = await _call('GET', '/api/admin/Doctors/$id');
    final profile = DirectorDoctor.fromJson(object(data));
    if (profile.id != id || profile.version.isEmpty || generation != _generation) {
      throw const ApiFailure('Эмчийн мэдээллийг дахин шалгана уу.');
    }
    // SchedulingService only exposes assignments for active profiles.
    if (!profile.isActive) return (profile: profile, links: null);
    final links = await doctorServices(id);
    if (generation != _generation || links.version != profile.version) {
      throw const ApiFailure('Эмчийн мэдээлэл өөрчлөгдсөн. Дахин уншина уу.');
    }
    return (profile: profile, links: links);
  }

  Future<List<DirectorStaffAccount>> staffDoctors({bool? isActive}) async {
    final data = await _call(
      'GET',
      '/api/admin/staff/doctors',
      query: isActive == null ? null : {'isActive': isActive.toString()},
    );
    final rows = (data as List)
        .map((row) => DirectorStaffAccount.fromJson(object(row)))
        .toList();
    if (rows.any((row) => row.role != 'Doctor' ||
        (isActive != null && row.isActive != isActive))) {
      throw const ApiFailure('Эмчийн аккаунтын мэдээлэл зөрүүтэй байна.');
    }
    return rows;
  }

  Future<bool> invitationPending(DirectorStaffAccount account) async {
    if (account.userId <= 0 || account.role != 'Doctor' || account.isActive) {
      throw const ApiFailure('Эмчийн аккаунтыг дахин шалгана уу.');
    }
    final data = await _call(
      'GET',
      '/api/admin/staff/doctors/${account.userId}/invitation-status',
    );
    return object(data)['isPending'] as bool;
  }

  Future<void> inviteDoctor({
    required String fullName,
    required String email,
  }) async {
    await _call(
      'POST',
      '/api/admin/staff/invite-doctor',
      accepted: const {202},
      body: {
        'fullName': fullName.trim(),
        'email': email.trim().toLowerCase(),
      },
    );
  }

  Future<List<EligibleDoctorAccount>> eligibleDoctors() async {
    final result = await _call('GET', '/api/admin/Doctors/eligible-users');
    return (result as List)
        .map((item) => EligibleDoctorAccount.fromJson(object(item)))
        .toList();
  }

  // The backend requires an existing active Doctor-role user in this clinic.
  // Creating a profile never grants a user the Doctor role.
  Future<DirectorDoctor> createDoctorProfile({
    required int userId,
    required String specialty,
    required int practiceStartYear,
    String? biography,
  }) async {
    final response = await _call(
      'POST',
      '/api/admin/Doctors',
      accepted: const {201},
      body: {
        'userId': userId,
        'profile': {
          'specialty': specialty.trim(),
          'practiceStartYear': practiceStartYear,
          'biography': biography?.trim(),
          'photoPath': null,
        },
        'isPublished': false,
      },
    );
    return DirectorDoctor.fromJson(object(response));
  }

  Future<DirectorDoctor> updateDoctorProfile(
    DirectorDoctor doctor, {
    required String specialty,
    required int practiceStartYear,
    String? biography,
    required bool isPublished,
    required bool isActive,
    List<DirectorWorkingHour>? intervals,
  }) async {
    final response = await _call(
      'PUT',
      intervals == null
          ? '/api/admin/Doctors/${doctor.id}'
          : '/api/admin/Doctors/${doctor.id}/profile-and-hours',
      body: {
        'version': doctor.version,
        if (intervals != null) 'intervals': _encodeHours(intervals),
        'profile': {
          'specialty': specialty.trim(),
          'practiceStartYear': practiceStartYear,
          'biography': biography?.trim(),
          'photoPath': doctor.photoPath,
        },
        'isPublished': isPublished,
        'isActive': isActive,
      },
    );
    final updated = DirectorDoctor.fromJson(object(response));
    if (updated.id != doctor.id) {
      throw const ApiFailure('Эмчийн мэдээллийн хариу зөрчилтэй байна.');
    }
    return updated;
  }

  List<Map<String, int>> _encodeHours(List<DirectorWorkingHour> intervals) {
    if (intervals.length > 70 ||
        intervals.any((h) =>
            h.dayOfWeek < 0 || h.dayOfWeek > 6 ||
            h.startMinute < 0 || h.endMinute > 1440 ||
            h.startMinute >= h.endMinute)) {
      throw const ApiFailure('Ажлын цагийн мэдээлэл буруу байна.', 400);
    }
    for (var day = 0; day <= 6; day++) {
      final hours = intervals.where((h) => h.dayOfWeek == day).toList()
        ..sort((a, b) => a.startMinute.compareTo(b.startMinute));
      for (var i = 1; i < hours.length; i++) {
        if (hours[i].startMinute < hours[i - 1].endMinute) {
          throw const ApiFailure('Ажлын цагууд давхцаж байна.', 400);
        }
      }
    }
    return [
      for (final hour in intervals)
        {
          'dayOfWeek': hour.dayOfWeek,
          'startMinute': hour.startMinute,
          'endMinute': hour.endMinute,
        },
    ];
  }

  Future<DirectorDoctor> updateDoctorHours(
    DirectorDoctor doctor,
    List<DirectorWorkingHour> intervals,
  ) async {
    final hours = _encodeHours(intervals);
    final response = await _call(
      'PUT',
      '/api/admin/Doctors/${doctor.id}/working-hours',
      body: {
        'version': doctor.version,
        'intervals': hours,
      },
    );
    final updated = DirectorDoctor.fromJson(object(response));
    if (updated.id != doctor.id) {
      throw const ApiFailure('Ажлын цагийн хариу зөрчилтэй байна.');
    }
    return updated;
  }

  // A read snapshot contains the version shared by doctor profile, hours and
  // service mappings. Keep every previously linked row on single-item writes.
  Future<DirectorDoctorServiceCatalog> doctorServices(int doctorId) async {
    final result = DirectorDoctorServiceCatalog.fromJson(
      object(await _call('GET', '/api/admin/Doctors/$doctorId/services')),
    );
    if (result.doctorProfileId != doctorId) {
      throw const ApiFailure('Эмчийн үйлчилгээний хариу зөрчилтэй байна.');
    }
    return result;
  }

  Future<DirectorDoctorServiceCatalog> saveDoctorServices(
    DirectorDoctorServiceCatalog snapshot,
    List<DirectorDoctorService> services,
  ) async {
    if (snapshot.doctorProfileId <= 0 ||
        snapshot.version.isEmpty ||
        services.length > 100 ||
        services.map((s) => s.serviceId).toSet().length != services.length ||
        services.any((s) =>
            s.serviceId <= 0 ||
            s.durationMinutes < 1 ||
            s.durationMinutes > 1440 ||
            s.bufferBeforeMinutes < 0 ||
            s.bufferBeforeMinutes > 1439 ||
            s.bufferAfterMinutes < 0 ||
            s.bufferAfterMinutes > 1439 ||
            s.durationMinutes + s.bufferBeforeMinutes +
                s.bufferAfterMinutes > 1440)) {
      throw const ApiFailure('Эмчилгээний хугацаа, үйлчилгээний тохиргоо буруу байна.', 400);
    }
    final response = DirectorDoctorServiceCatalog.fromJson(object(await _call(
      'PUT',
      '/api/admin/Doctors/${snapshot.doctorProfileId}/services',
      body: {
        'version': snapshot.version,
        'services': services.map((service) => service.toJson()).toList(),
      },
    )));
    if (response.doctorProfileId != snapshot.doctorProfileId) {
      throw const ApiFailure('Эмчийн үйлчилгээний хадгалалтын хариу зөрчилтэй байна.');
    }
    return response;
  }

  Future<DirectorService> readService(int id) async {
    if (id <= 0) throw const ApiFailure('Үйлчилгээний дугаар буруу байна.');
    final data = await _call('GET', '/api/admin/services/$id');
    final row = DirectorService.fromJson(object(data));
    if (row.id != id || row.clinicId != settings.clinicId) {
      throw const ApiFailure('Үйлчилгээний мэдээллийг баталгаажуулж чадсангүй.');
    }
    return row;
  }

  Future<DirectorService> saveService({
    DirectorService? expected,
    int? id,
    required String name,
    required String description,
    required int minPrice,
    int? maxPrice,
    String? aftercareText,
  }) async {
    if (expected != null &&
        (expected.id != id || expected.clinicId != settings.clinicId)) {
      throw const ApiFailure('Үйлчилгээний мэдээлэл зөрүүтэй байна.');
    }
    final result = await _call(
      id == null ? 'POST' : 'PUT',
      id == null ? '/api/admin/services' : '/api/admin/services/$id',
      accepted: id == null ? const {201} : const {200},
      body: {
        if (expected != null)
          'expected': {
            'name': expected.name,
            'description': expected.description,
            'minPrice': expected.minPrice,
            'maxPrice': expected.maxPrice,
            'aftercareText': expected.aftercareText,
            'isActive': expected.isActive,
          },
        'name': name.trim(),
        'description': description.trim(),
        'minPrice': minPrice,
        'maxPrice': maxPrice,
        'aftercareText': aftercareText?.trim().isEmpty == true ? null : aftercareText?.trim(),
      },
    );
    final service = DirectorService.fromJson(object(result));
    if (service.clinicId != settings.clinicId || (id != null && service.id != id)) {
      throw const ApiFailure('Үйлчилгээний хариу өөр эмнэлэгтэй зөрчилдлөө.');
    }
    return service;
  }

  Future<DirectorService> setActive(DirectorService service, bool active) async {
    final path = '/api/admin/services/${service.id}/${active ? 'activate' : 'deactivate'}';
    final result = DirectorService.fromJson(object(await _call('POST', path)));
    if (result.clinicId != settings.clinicId ||
        result.id != service.id ||
        result.isActive != active) {
      throw const ApiFailure('Үйлчилгээний төлөвийг баталгаажуулж чадсангүй.');
    }
    return result;
  }
}

class DirectorService {
  final int id, clinicId, minPrice;
  final int? maxPrice;
  final String name, description;
  final String? aftercareText;
  final bool isActive;

  const DirectorService({
    required this.id,
    required this.clinicId,
    required this.name,
    required this.description,
    required this.minPrice,
    required this.maxPrice,
    required this.aftercareText,
    required this.isActive,
  });

  factory DirectorService.fromJson(Json json) => DirectorService(
    id: number(json, 'id'),
    clinicId: number(json, 'clinicId'),
    name: text(json, 'name'),
    description: text(json, 'description'),
    minPrice: number(json, 'minPrice'),
    maxPrice: json['maxPrice'] as int?,
    aftercareText: json['aftercareText'] as String?,
    isActive: json['isActive'] as bool,
  );
}

class DirectorDoctor {
  final int id, practiceStartYear;
  final String fullName, specialty, version;
  final String? biography, photoPath;
  final bool isActive, isPublished;
  final List<DirectorWorkingHour> workingHours;

  const DirectorDoctor({
    required this.id,
    required this.fullName,
    required this.specialty,
    required this.practiceStartYear,
    required this.version,
    required this.biography,
    required this.photoPath,
    required this.isActive,
    required this.isPublished,
    required this.workingHours,
  });

  factory DirectorDoctor.fromJson(Json json) => DirectorDoctor(
    id: number(json, 'id'),
    fullName: text(json, 'fullName'),
    specialty: text(json, 'specialty'),
    practiceStartYear: number(json, 'practiceStartYear'),
    version: text(json, 'version'),
    biography: json['biography'] as String?,
    photoPath: json['photoPath'] as String?,
    isActive: json['isActive'] as bool,
    isPublished: json['isPublished'] as bool,
    workingHours: (json['workingHours'] as List)
        .map((v) => DirectorWorkingHour.fromJson(object(v)))
        .toList(),
  );
}

class DirectorWorkingHour {
  final int dayOfWeek, startMinute, endMinute;

  const DirectorWorkingHour({
    required this.dayOfWeek,
    required this.startMinute,
    required this.endMinute,
  });

  factory DirectorWorkingHour.fromJson(Json json) => DirectorWorkingHour(
    dayOfWeek: number(json, 'dayOfWeek'),
    startMinute: number(json, 'startMinute'),
    endMinute: number(json, 'endMinute'),
  );
}


class DirectorDoctorServiceCatalog {
  final int doctorProfileId;
  final String version;
  final List<DirectorDoctorService> services;

  const DirectorDoctorServiceCatalog({
    required this.doctorProfileId,
    required this.version,
    required this.services,
  });

  factory DirectorDoctorServiceCatalog.fromJson(Json json) =>
      DirectorDoctorServiceCatalog(
        doctorProfileId: number(json, 'doctorProfileId'),
        version: text(json, 'version'),
        services: (json['services'] as List)
            .map((v) => DirectorDoctorService.fromJson(object(v)))
            .toList(),
      );
}

class DirectorDoctorService {
  final int serviceId, durationMinutes, bufferBeforeMinutes, bufferAfterMinutes;
  final bool isActive;

  const DirectorDoctorService({
    required this.serviceId,
    required this.durationMinutes,
    required this.bufferBeforeMinutes,
    required this.bufferAfterMinutes,
    required this.isActive,
  });

  factory DirectorDoctorService.fromJson(Json json) => DirectorDoctorService(
        serviceId: number(json, 'serviceId'),
        durationMinutes: number(json, 'durationMinutes'),
        bufferBeforeMinutes: number(json, 'bufferBeforeMinutes'),
        bufferAfterMinutes: number(json, 'bufferAfterMinutes'),
        isActive: json['isActive'] as bool,
      );

  Json toJson() => {
        'serviceId': serviceId,
        'durationMinutes': durationMinutes,
        'bufferBeforeMinutes': bufferBeforeMinutes,
        'bufferAfterMinutes': bufferAfterMinutes,
        'isActive': isActive,
      };
}

class EligibleDoctorAccount {
  final int userId;
  final String fullName;

  const EligibleDoctorAccount({required this.userId, required this.fullName});

  factory EligibleDoctorAccount.fromJson(Json json) => EligibleDoctorAccount(
    userId: number(json, 'userId'),
    fullName: text(json, 'fullName'),
  );
}

class DirectorStaffAccount {
  final int userId;
  final String fullName, email, role;
  final bool isActive, isEmailVerified;

  const DirectorStaffAccount({
    required this.userId,
    required this.fullName,
    required this.email,
    required this.role,
    required this.isActive,
    required this.isEmailVerified,
  });

  factory DirectorStaffAccount.fromJson(Json json) => DirectorStaffAccount(
    userId: number(json, 'userId'),
    fullName: text(json, 'fullName'),
    email: text(json, 'email'),
    role: text(json, 'role'),
    isActive: json['isActive'] as bool,
    isEmailVerified: json['isEmailVerified'] as bool,
  );
}

class DirectorLocation {
  final String version, candidate;
  final String? address, suggested, effective;
  final (String?, String?, String?) codes;

  DirectorLocation.fromJson(Json data)
      : version = text(data, 'version'),
        candidate = text(data, 'candidateTimeZoneId'),
        address = data['addressLine'] as String?,
        suggested = data['suggestedTimeZoneId'] as String?,
        effective = data['effectiveTimeZoneId'] as String?,
        codes = (data['countryCode'] as String?, data['provinceOrCapitalCode'] as String?,
            data['soumOrDistrictCode'] as String?) {
    final status = number(data, 'timeZoneStatus');
    if (version.isEmpty || (status != 0 && status != 1) ||
        (status == 0 && effective != null) ||
        (status == 1 && (effective == null || effective!.trim().isEmpty))) {
      throw const FormatException();
    }
  }

  bool get canConfirm => effective == null &&
      [codes.$1, codes.$2, codes.$3, address, suggested]
          .every((v) => v != null && v.trim().isNotEmpty);
}
