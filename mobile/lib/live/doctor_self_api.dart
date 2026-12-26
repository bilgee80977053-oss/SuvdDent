import 'dart:convert';

import 'package:http/http.dart' as http;

import 'dental_api.dart' show ApiFailure;
import 'director_catalog_api.dart' show DirectorDoctor, DirectorWorkingHour;
import 'models.dart';

/// Doctor-only session. The server resolves the profile from authenticated claims.
class DoctorSelfApi {
  DoctorSelfApi(this.settings, {http.Client? client})
      : _client = client ?? http.Client() {
    if (!settings.isLive || settings.error != null || settings.isPublicPwa ||
        settings.isAcademic || settings.isFunctionalLocal) {
      throw ArgumentError('Doctor mode requires a configured clinic.');
    }
  }

  final ApiSettings settings;
  final http.Client _client;
  String? _token;
  int _generation = 0;
  bool get authenticated => _token != null;

  void logout() {
    _generation++;
    _token = null;
  }

  void close() {
    logout();
    _client.close();
  }

  Future<Json> _request(String path, {
    String? token,
    String method = 'GET',
    Json? body,
  }) async {
    final generation = _generation;
    final request = http.Request(
      method,
      Uri.parse(settings.baseUrl).replace(path: path),
    )..followRedirects = false;
    request.headers['Cache-Control'] = 'no-store';
    if (token != null) request.headers['Authorization'] = 'Bearer $token';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    final response = await _client.send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 20));
    if (generation != _generation) throw const ApiFailure('Нэвтрэлт өөрчлөгдлөө.');
    if (response.statusCode != 200) {
      if (response.statusCode == 401 || response.statusCode == 403) logout();
      throw ApiFailure('Хүсэлт амжилтгүй боллоо.', response.statusCode);
    }
    return object(jsonDecode(utf8.decode(response.bodyBytes)));
  }

  Future<void> login(String identifier, String password) async {
    logout();
    final generation = _generation;
    final session = AuthSession.fromJson(await _request('/api/Auth/login', method: 'POST', body: {
      'clinicId': settings.clinicId,
      'identifier': identifier.trim(),
      'password': password,
    }));
    if (session.role != 'Doctor' || session.clinicId != settings.clinicId ||
        generation != _generation) {
      throw const ApiFailure('Эмчийн эрх шаардлагатай.', 403);
    }
    final identity = AuthIdentity.fromJson(
      await _request('/api/Auth/me', token: session.token),
    );
    if (identity.role != 'Doctor' || identity.userId != '${session.userId}' ||
        identity.clinicId != '${settings.clinicId}' || generation != _generation) {
      throw const ApiFailure('Эмчийн эрх баталгаажаагүй.', 403);
    }
    _token = session.token;
  }

  Future<DirectorDoctor> profile() async {
    final token = _token;
    if (token == null) throw const ApiFailure('Дахин нэвтэрнэ үү.', 401);
    return _decode(await _request('/api/Doctors/me', token: token));
  }

  DirectorDoctor _decode(Json data) {
    final profile = DirectorDoctor.fromJson(data);
    if (profile.id <= 0 || profile.workingHours.any((h) =>
        h.dayOfWeek < 0 || h.dayOfWeek > 6 || h.startMinute < 0 ||
        h.startMinute >= h.endMinute || h.endMinute > 1440)) {
      throw const FormatException();
    }
    return profile;
  }

  Future<DirectorDoctor> saveHours(
    DirectorDoctor original,
    List<DirectorWorkingHour> hours,
  ) async {
    final token = _token;
    if (token == null || !original.isActive || original.version.isEmpty) {
      throw const ApiFailure('Профайлаа дахин уншина уу.');
    }
    final updated = _decode(await _request(
      '/api/Doctors/me/working-hours',
      method: 'PUT',
      token: token,
      body: {
        'version': original.version,
        'intervals': [
          for (final h in hours)
            {
              'dayOfWeek': h.dayOfWeek,
              'startMinute': h.startMinute,
              'endMinute': h.endMinute,
            },
        ],
      },
    ));
    // The server re-reads after commit. Another edit may already be visible.
    String signature(List<DirectorWorkingHour> rows) =>
        (rows.map((h) => '${h.dayOfWeek}:${h.startMinute}:${h.endMinute}')
            .toList()..sort()).join(',');
    if (updated.id != original.id || updated.version.isEmpty ||
        updated.version == original.version ||
        signature(updated.workingHours) != signature(hours)) {
      throw const ApiFailure('Хадгалалт баталгаажаагүй.');
    }
    return updated;
  }
}
