import 'package:flutter/material.dart';

import '../app/app_theme.dart';
import 'director_catalog_api.dart';
import 'director_doctor_dialog.dart';
import 'director_create_doctor_dialog.dart';
import 'director_service_assignment_dialog.dart';
import 'director_staff_invite_dialog.dart';
import 'dental_api.dart';
import 'models.dart';

/// Separate Director-only administration; patient tokens cannot access this UI.
class DirectorCatalogScreen extends StatefulWidget {
  final ApiSettings settings;
  final DirectorCatalogApi? api;

  const DirectorCatalogScreen({super.key, required this.settings, this.api});

  @override
  State<DirectorCatalogScreen> createState() => _DirectorCatalogScreenState();
}

class _DirectorCatalogScreenState extends State<DirectorCatalogScreen> {
  late final DirectorCatalogApi api;
  final _identifier = TextEditingController();
  final _password = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _busy = false;
  bool _signedIn = false;
  String? _error;
  String? _notice;
  List<DirectorService> _services = const [];
  List<DirectorDoctor> _doctors = const [];
  bool _doctorsLoaded = false;
  final _search = TextEditingController();
  int? _selectedDoctor;
  DirectorDoctorServiceCatalog? _links;
  String? _directoryError;
  DirectorLocation? _location;
  String? _locationError;
  bool _loadingDoctors = false;
  bool _loadingOverview = false;

  bool _matchesDoctor(DirectorDoctor doctor) {
    final query = _search.text.trim().toLowerCase();
    return doctor.fullName.toLowerCase().contains(query) ||
        doctor.specialty.toLowerCase().contains(query);
  }

  void _resetDirectory() {
    _search.clear();
    _location = null;
    _locationError = null;
    _invitation = null;
    _staffActive = null;
    _staffFailed = false;
    _staffLoading = false;
    _doctors = const [];
    _doctorsLoaded = false;
    _selectedDoctor = null;
    _links = null;
    _directoryError = null;
    _loadingDoctors = false;
  }

  List<DirectorStaffAccount> _staff = const [];
  bool _staffLoaded = false;
  bool? _staffActive;
  bool _staffFailed = false;
  bool _staffLoading = false;
  ({DirectorStaffAccount account, String? message, bool failed})? _invitation;

  @override
  void initState() {
    super.initState();
    api = widget.api ?? DirectorCatalogApi(widget.settings);
  }

  @override
  void dispose() {
    _search.dispose();
    _identifier.dispose();
    _password.dispose();
    api.close();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      await action();
    } on ApiFailure catch (ex) {
      if (mounted) setState(() => _error = ex.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Үйлдлийг гүйцэтгэж чадсангүй. Дахин шалгана уу.');
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          if (!api.authenticated) {
            _signedIn = false;
            _services = const [];
            _resetDirectory();
            _staff = const [];
            _staffLoaded = false;
          }
        });
      }
    }
  }

  Future<void> _login() async {
    if (!_formKey.currentState!.validate()) return;
    await _run(() async {
      await api.login(_identifier.text.trim(), _password.text);
      _password.clear();
      final rows = await api.services();
      if (!mounted) return;
      setState(() {
        _services = rows;
        _signedIn = true;
      });
    });
  }

  Future<void> _reload() async {
    await _run(() async {
      final rows = await api.services();
      if (mounted) setState(() => _services = rows);
    });
  }

  void _logout() {
    api.logout();
    _identifier.clear();
    _password.clear();
    setState(() {
      _signedIn = false;
      _services = const [];
      _resetDirectory();
      _staff = const [];
      _staffLoaded = false;
      _notice = null;
      _error = null;
    });
  }

  Future<void> _loadDoctors() async {
    await _run(() async {
      _loadingDoctors = true;
      _selectedDoctor = null;
      _links = null;
      _directoryError = null;
      _doctorsLoaded = false;
      _doctors = const [];
      try {
        final rows = await api.doctors();
        if (!mounted || !api.authenticated) return;
        if (rows.isEmpty) _search.clear();
        _doctors = rows;
        _doctorsLoaded = true;
      } catch (failure) {
        if (failure is ApiFailure && failure.status == 403) api.logout();
        if (!api.authenticated) {
          _error = 'Захирлын эрхээр дахин нэвтэрнэ үү.';
        } else {
          _directoryError = 'Эмчийн жагсаалтыг ачаалж чадсангүй.';
        }
      } finally {
        _loadingDoctors = false;
      }
    });
  }

  Future<void> _inspectDoctor(int id) async {
    await _run(() async {
      _loadingOverview = true;
      _selectedDoctor = id;
      _links = null;
      _directoryError = null;
      try {
        final result = await api.doctorOverview(id);
        if (!mounted || !api.authenticated) return;
        if (!_matchesDoctor(result.profile)) _search.clear();
        _doctors = [
          for (final row in _doctors) row.id == id ? result.profile : row,
        ];
        _links = result.links;
      } catch (failure) {
        if (failure is ApiFailure && failure.status == 403) api.logout();
        _directoryError = 'Эмчийн дэлгэрэнгүй мэдээллийг авч чадсангүй.';
        if (!api.authenticated) _error = 'Захирлын эрхээр дахин нэвтэрнэ үү.';
      } finally {
        _loadingOverview = false;
      }
    });
  }

  Widget _overview(DirectorDoctor doctor) {
    final links = _links;
    if (_loadingOverview) {
      return const LinearProgressIndicator(
        semanticsLabel: 'Эмчийн мэдээлэл ачаалж байна',
      );
    }
    if (_directoryError != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(liveRegion: true, child: Text(_directoryError!)),
          OutlinedButton(
            onPressed: _busy ? null : () => _inspectDoctor(doctor.id),
            child: const Text('Дахин оролдох'),
          ),
        ],
      );
    }
    final catalog = {for (final service in _services) service.id: service};
    final assignments = links?.services ?? const <DirectorDoctorService>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Ажиллаж эхэлсэн он: ${doctor.practiceStartYear}'),
        if (doctor.biography?.trim().isNotEmpty == true)
          Text(doctor.biography!.trim()),
        const SizedBox(height: 12),
        Text('Холбосон үйлчилгээ', style: Theme.of(context).textTheme.titleSmall),
        if (links == null)
          const Text('Идэвхгүй эмчийн үйлчилгээний жагсаалт харагдахгүй.')
        else if (assignments.isEmpty)
          const Text('Үйлчилгээ холбоогүй байна.'),
        for (final link in assignments) ...[
          const Divider(),
          Text(catalog[link.serviceId]?.name ?? 'Үйлчилгээ №${link.serviceId}'),
          Text('${link.durationMinutes} минут · Өмнө ${link.bufferBeforeMinutes} мин, '
              'дараа ${link.bufferAfterMinutes} мин'),
          if (!link.isActive) const Text('Холбоос идэвхгүй'),
          if (catalog[link.serviceId]?.isActive == false)
            const Text('Үйлчилгээ идэвхгүй'),
        ],
        OutlinedButton(
          onPressed: _busy ? null : () => _inspectDoctor(doctor.id),
          child: const Text('Дэлгэрэнгүйг шинэчлэх'),
        ),
      ],
    );
  }

  Future<void> _loadStaff(bool? active) async {
    await _run(() async {
      _invitation = null;
      _staffActive = active;
      _staff = const [];
      _staffLoaded = false;
      _staffFailed = false;
      _staffLoading = true;
      try {
        final staff = await api.staffDoctors(isActive: active);
        if (!mounted || !api.authenticated) return;
        _staff = staff;
        _staffLoaded = true;
      } catch (failure) {
        if (failure is ApiFailure && failure.status == 403) api.logout();
        if (!api.authenticated) {
          _error = 'Захирлын эрхээр дахин нэвтэрнэ үү.';
        } else {
          _staffFailed = true;
        }
      } finally {
        _staffLoading = false;
      }
    });
  }

  Future<void> _checkInvitation(DirectorStaffAccount account) async {
    if (!_signedIn || account.isActive || !_staff.contains(account)) return;
    await _run(() async {
      _invitation = (account: account, message: null, failed: false);
      try {
        final pending = await api.invitationPending(account);
        if (!mounted || !api.authenticated) return;
        _invitation = (
          account: account,
          message: pending ? 'Урилга хүчинтэй' : 'Идэвхтэй урилга байхгүй',
          failed: false,
        );
      } catch (error) {
        if (error is ApiFailure && error.status == 403) api.logout();
        if (!api.authenticated) {
          _error = 'Захирлын эрхээр дахин нэвтэрнэ үү.';
          return;
        }
        _invitation = (
          account: account,
          message: 'Урилгын төлөвийг шалгаж чадсангүй.',
          failed: true,
        );
      }
    });
  }

  Widget _invitationCheck(DirectorStaffAccount account) {
    final state = _invitation?.account == account ? _invitation : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextButton(
          onPressed: _busy ? null : () => _checkInvitation(account),
          child: Text(state?.failed == true
              ? 'Урилгын төлөвийг дахин шалгах'
              : 'Урилгын төлөв шалгах'),
        ),
        if (state != null)
          if (state.message == null)
            const LinearProgressIndicator(semanticsLabel: 'Урилгын төлөв шалгаж байна')
          else
            Semantics(liveRegion: true, child: Text(state.message!)),
      ],
    );
  }

  Future<void> _inviteStaff() async {
    if (!_signedIn || _busy) return;
    final sent = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => DirectorStaffInviteDialog(api: api),
    );
    if (!mounted || sent != true) return;
    await _loadStaff(_staffActive);
    if (mounted && _error == null) {
      setState(() => _notice =
          'Эмчийн урилгын хүсэлт илгээгдлээ. '
          'Баталгаажуулсны дараа профайл бүртгэнэ.');
    }
  }

  Widget _staffSection() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 28),
      Text('Ажилтны эрхийн урилга',
          style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 8),
      const Text('Зөвхөн албан ёсоор зөвшөөрөгдсөн эмчийг урь. '
          'Эмч өөрийн имэйлээр ирсэн кодоор нууц үгээ тохируулна. '
          'Нийтлэгдэх профайл тусад нь бүртгэгдэнэ.'),
      const SizedBox(height: 12),
      FilledButton.icon(
        onPressed: _busy ? null : _inviteStaff,
        icon: const Icon(Icons.mail_outline),
        label: const Text('Эмчид урилга илгээх'),
      ),
      OutlinedButton.icon(
        onPressed: _busy ? null : () => _loadStaff(_staffActive),
        icon: const Icon(Icons.refresh),
        label: Text(_staffFailed
            ? 'Аккаунтуудыг дахин ачаалах'
            : 'Эмчийн аккаунтууд харах'),
      ),
      if (_staffLoaded || _staffLoading || _staffFailed)
        Wrap(
          spacing: 8,
          children: [
            for (final option in const <(bool?, String)>[
              (null, 'Бүгд'),
              (true, 'Идэвхтэй'),
              (false, 'Идэвхгүй'),
            ])
              ChoiceChip(
                label: Text(option.$2),
                selected: _staffActive == option.$1,
                onSelected: _busy
                    ? null
                    : (selected) {
                        if (selected) _loadStaff(option.$1);
                      },
              ),
          ],
        ),
      if (_staffLoading)
        const LinearProgressIndicator(semanticsLabel: 'Аккаунтууд ачаалж байна'),
      if (_staffFailed)
        Semantics(
          liveRegion: true,
          child: const Text('Аккаунтын жагсаалтыг ачаалж чадсангүй.'),
        ),
      if (_staffLoaded) ...[
        const SizedBox(height: 12),
        if (_staff.isEmpty)
          Text(_staffActive == null
              ? 'Одоогоор эмчийн эрхтэй аккаунт алга.'
              : 'Сонгосон төлөвтэй аккаунт алга.'),
        for (final employee in _staff)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(employee.fullName),
                  Text(employee.email),
                  Text(employee.isActive ? 'Аккаунт идэвхтэй' : 'Аккаунт идэвхгүй'),
                  Text(employee.isEmailVerified
                      ? 'Имэйл баталгаажсан'
                      : 'Имэйл баталгаажаагүй'),
                  if (!employee.isActive) _invitationCheck(employee),
                ],
              ),
            ),
          ),
      ],
    ],
  );

  Future<void> _editDoctor(
    DirectorDoctor doctor, {
    required bool hours,
    bool combined = false,
  }) async {
    if (!_signedIn || _busy) return;
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => hours
          ? DirectorHoursDialog(api: api, doctor: doctor)
          : DirectorDoctorDialog(api: api, doctor: doctor, combined: combined),
    );
    if (!mounted) return;
    if (!api.authenticated) {
      _logout();
      setState(() => _error = 'Захирлын эрхээр дахин нэвтэрнэ үү.');
      return;
    }
    if (saved != true) return;
    await _loadDoctors();
    if (mounted && _error == null && _doctorsLoaded) {
      setState(() => _notice = hours
          ? 'Эмчийн ажлын цаг шинэчлэгдлээ.'
          : combined
              ? 'Эмчийн мэдээлэл, ажлын цаг хамт хадгалагдлаа.'
              : 'Эмчийн мэдээлэл шинэчлэгдлээ.');
    }
  }

  Future<void> _createDoctorProfile() async {
    if (!_signedIn || _busy) return;
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => DirectorCreateDoctorDialog(api: api),
    );
    if (!mounted || saved != true) return;
    await _loadDoctors();
    if (mounted && _error == null && _doctorsLoaded) {
      setState(() => _notice = 'Эмчийн профайл нийтлэгдээгүй төлөвтэй бүртгэгдлээ.');
    }
  }

  Future<void> _assignDoctorService(DirectorDoctor doctor) async {
    if (!_signedIn || _busy) return;
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => DirectorServiceAssignmentDialog(
        api: api,
        doctor: doctor,
        clinicServices: _services,
      ),
    );
    if (!mounted || saved != true) return;
    await _loadDoctors();
    if (mounted && _error == null && _doctorsLoaded) {
      setState(() => _notice = 'Эмчийн үйлчилгээний холбоос хадгалагдлаа.');
    }
  }

  static const _dayNames = [
    'Ням', 'Даваа', 'Мягмар', 'Лхагва',
    'Пүрэв', 'Баасан', 'Бямба',
  ];

  String _workHour(DirectorWorkingHour hour) {
    String clock(int minutes) =>
        '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';
    final day = hour.dayOfWeek >= 0 && hour.dayOfWeek < _dayNames.length
        ? _dayNames[hour.dayOfWeek]
        : 'Өдөр ${hour.dayOfWeek}';
    return '$day ${clock(hour.startMinute)}–${clock(hour.endMinute)}';
  }

  Widget _doctorRoster() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _staffSection(),
      const SizedBox(height: 28),
      Text('Эмч, ажлын хуваарь',
          style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 8),
      const Text(
        'Энд серверт бүртгэлтэй эмч, ажлын цагийг харуулна. '
        'Одоо байгаа эмчийн мэдээлэл, энгийн долоо хоногийн '
        'хуваарийг засах боломжтой. Шинэ эмч эхлээд имэйл '
        'урилгаа баталгаажуулах шаардлагатай.',
      ),
      const SizedBox(height: 12),
      FilledButton.icon(
        onPressed: _busy ? null : _createDoctorProfile,
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Эмчийн профайл бүртгэх'),
      ),
      OutlinedButton.icon(
        onPressed: _busy ? null : _loadDoctors,
        icon: const Icon(Icons.medical_services_outlined),
        label: Text(_doctorsLoaded
            ? 'Эмчийн мэдээлэл шинэчлэх'
            : _directoryError != null
            ? 'Эмчийн жагсаалтыг дахин ачаалах'
            : 'Эмчийн жагсаалт харах'),
      ),
      if (_loadingDoctors)
        const LinearProgressIndicator(semanticsLabel: 'Эмчийн жагсаалт ачаалж байна'),
      if (!_doctorsLoaded && _directoryError != null)
        Semantics(liveRegion: true, child: Text(_directoryError!)),
      if (_doctorsLoaded) ...[
        if (_doctors.isNotEmpty) ...[
          TextField(
            controller: _search,
            enabled: !_busy,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Эмчийн нэр, мэргэжлээр хайх',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Хайлтыг арилгах',
                      onPressed: _busy ? null : () => setState(_search.clear),
                      icon: const Icon(Icons.clear),
                    ),
            ),
          ),
          if (!_doctors.any(_matchesDoctor)) const Text('Хайлттай тохирох эмч олдсонгүй.'),
        ],
        const SizedBox(height: 12),
        if (_doctors.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(18),
              child: Text('Эмчийн бүртгэл одоогоор алга. '
                  'Захирал эмчийн бүртгэл, цагийн хуваарийг баталгаажуулах шаардлагатай.'),
            ),
          ),
        for (final doctor in _doctors.where(_matchesDoctor)) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(doctor.fullName,
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 5),
                  Text(doctor.specialty),
                  const SizedBox(height: 5),
                  Text(doctor.isActive
                      ? (doctor.isPublished ? 'Нийтлэгдсэн' : 'Нийтлээгүй')
                      : 'Идэвхгүй'),
                  const SizedBox(height: 8),
                  if (doctor.workingHours.isEmpty)
                    const Text('Ажлын цаг тохируулаагүй')
                  else
                    for (final hour in doctor.workingHours)
                      Text(_workHour(hour)),
                  TextButton.icon(
                    onPressed: _busy
                        ? null
                        : () {
                            if (_selectedDoctor == doctor.id) {
                              setState(() {
                                _selectedDoctor = null;
                                _links = null;
                                _directoryError = null;
                              });
                            } else {
                              _inspectDoctor(doctor.id);
                            }
                          },
                    icon: Icon(_selectedDoctor == doctor.id
                        ? Icons.expand_less
                        : Icons.expand_more),
                    label: Text(_selectedDoctor == doctor.id
                        ? 'Дэлгэрэнгүйг хаах'
                        : 'Профайл ба үйлчилгээ'),
                  ),
                  if (_selectedDoctor == doctor.id) _overview(doctor),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    children: [
                      OutlinedButton(
                        onPressed: _busy ? null : () => _editDoctor(doctor, hours: false),
                        child: const Text('Эмчийн мэдээлэл засах'),
                      ),
                      OutlinedButton(
                        onPressed: _busy ? null : () => _editDoctor(doctor, hours: true),
                        child: const Text('Ажлын цаг засах'),
                      ),
                      OutlinedButton(
                        onPressed: _busy
                            ? null
                            : () => _editDoctor(doctor, hours: false, combined: true),
                        child: const Text('Мэдээлэл, цагийг хамт засах'),
                      ),
                      OutlinedButton(
                        onPressed: _busy || _services.isEmpty
                            ? null
                            : () => _assignDoctorService(doctor),
                        child: const Text('Үйлчилгээ холбох'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ],
    ],
  );

  Future<void> _edit(DirectorService? existing) async {
    if (!_signedIn || _busy) return;
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _DirectorServiceDialog(api: api, existing: existing),
    );
    if (!mounted) return;
    if (!api.authenticated) {
      _logout();
      setState(() => _error = 'Захирлын эрхээр дахин нэвтэрнэ үү.');
      return;
    }
    if (saved != true) return;
    await _reload();
    if (mounted && _error == null) {
      setState(() => _notice = 'Үйлчилгээний бүртгэл шинэчлэгдлээ.');
    }
  }

  Future<void> _toggle(DirectorService service) async {
    if (_busy || !_signedIn) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(service.isActive ? 'Үйлчилгээг идэвхгүй болгох уу?' : 'Үйлчилгээг идэвхжүүлэх үү?'),
        content: Text(service.name),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Болих'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Баталгаажуулах'),
          ),
        ],
      ),
    );
    if (!mounted || confirm != true) return;
    await _run(() async {
      await api.setActive(service, !service.isActive);
      final rows = await api.services();
      if (mounted) setState(() => _services = rows);
    });
  }

  Widget _loginForm() => Form(
    key: _formKey,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Зөвхөн Suvd Dent-ийн эрх бүхий захирал нэвтэрнэ.'),
        const SizedBox(height: 18),
        TextFormField(
          controller: _identifier,
          enabled: !_busy,
          decoration: const InputDecoration(labelText: 'Захирлын утас эсвэл имэйл'),
          validator: (value) => value == null || value.trim().isEmpty
              ? 'Нэвтрэх нэрээ оруулна уу.'
              : null,
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _password,
          obscureText: true,
          enabled: !_busy,
          decoration: const InputDecoration(labelText: 'Нууц үг'),
          validator: (value) => value == null || value.isEmpty
              ? 'Нууц үгээ оруулна уу.'
              : null,
        ),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: _busy ? null : _login,
          icon: const Icon(Icons.lock_open_outlined),
          label: const Text('Захирлаар нэвтрэх'),
        ),
      ],
    ),
  );

  Future<void> _readOrConfirmZone([DirectorLocation? snapshot]) async {
    if (!_signedIn || _busy) return;
    if (snapshot != null) {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: const Text('Цагийн бүс батлах уу?'),
          content: Text('${snapshot.address}\n${snapshot.suggested}\n'
              'Эмнэлгийн хаяг болон захиалгын цагийн бүсийг нягтална уу.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Болих')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Батлах')),
          ],
        ),
      );
      if (!mounted || accepted != true || !identical(snapshot, _location)) return;
    }
    await _run(() async {
      _location = null;
      _locationError = null;
      try {
        final row = snapshot == null
            ? await api.location()
            : await api.confirmZone(snapshot);
        if (mounted && api.authenticated) _location = row;
      } catch (error) {
        if (error is ApiFailure && error.status == 403) api.logout();
        if (!api.authenticated) {
          _error = 'Захирлын эрхээр дахин нэвтэрнэ үү.';
          return;
        }
        _locationError = error is ApiFailure && error.status == 409
            ? 'Байршил өөрчлөгдсөн байна. Дахин уншиж шалгана уу.'
            : 'Цагийн бүсийн төлөвийг баталгаажуулж чадсангүй.';
      }
    });
  }

  Widget _catalog() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text(
        'Зөвхөн эмнэлгийн баталгаажуулсан үйлчилгээ, үнэ оруулна уу. '
        'Туршилтын үйлчилгээ нь бодит өвчтөнд харагдаж болзошгүй.',
      ),
      const SizedBox(height: 16),
      FilledButton.icon(
        onPressed: _busy ? null : () => _edit(null),
        icon: const Icon(Icons.add),
        label: const Text('Шинэ үйлчилгээ бүртгэх'),
      ),
      OutlinedButton.icon(
        onPressed: _busy ? null : _reload,
        icon: const Icon(Icons.refresh),
        label: const Text('Жагсаалтыг шинэчлэх'),
      ),
      const SizedBox(height: 20),
      OutlinedButton.icon(
        onPressed: _busy ? null : () => _readOrConfirmZone(),
        icon: const Icon(Icons.location_on_outlined),
        label: Text(_locationError == null
            ? 'Эмнэлгийн байршил, цагийн бүс'
            : 'Байршлыг дахин унших'),
      ),
      if (_locationError != null)
        Semantics(liveRegion: true, child: Text(_locationError!)),
      if (_location case final row?)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(row.address?.trim().isNotEmpty == true
                    ? row.address! : 'Хаяг бүртгэгдээгүй.'),
                Text([row.codes.$1, row.codes.$2, row.codes.$3].whereType<String>().join(' · ')),
                if (row.effective != null)
                  Text('Баталгаажсан цагийн бүс: ${row.effective}')
                else ...[
                  Text('Баталгаажаагүй цагийн бүс: ${row.candidate}'),
                  if (row.suggested != null) Text('Серверийн санал: ${row.suggested}'),
                  if (row.canConfirm)
                    FilledButton(
                      onPressed: _busy ? null : () => _readOrConfirmZone(row),
                      child: const Text('Цагийн бүс баталгаажуулах'),
                    )
                  else
                    const Text('Байршил эсвэл цагийн бүсийн санал дутуу байна.'),
                ],
              ],
            ),
          ),
        ),
      if (_services.isEmpty)
        const Card(
          child: Padding(
            padding: EdgeInsets.all(18),
            child: Text('Үйлчилгээ одоогоор бүртгэгдээгүй байна.'),
          ),
        ),
      for (final service in _services) ...[
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(service.name, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 6),
                Text(service.description),
                const SizedBox(height: 8),
                Text(
                  service.minPrice <= 0
                      ? 'Үнэ баталгаажаагүй'
                      : service.maxPrice == null || service.maxPrice == service.minPrice
                          ? '${service.minPrice} ₮'
                          : '${service.minPrice}–${service.maxPrice} ₮',
                ),
                const SizedBox(height: 8),
                Text(service.isActive ? 'Идэвхтэй' : 'Идэвхгүй',
                    style: TextStyle(color: service.isActive ? AppColors.green : AppColors.muted)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: _busy ? null : () => _edit(service),
                      child: const Text('Засах'),
                    ),
                    OutlinedButton(
                      onPressed: _busy ? null : () => _toggle(service),
                      child: Text(service.isActive ? 'Идэвхгүй болгох' : 'Идэвхжүүлэх'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
      ],
      _doctorRoster(),
    ],
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Suvd Dent · Захирлын хэсэг'),
      actions: [
        if (_signedIn)
          IconButton(
            tooltip: 'Гарах',
            icon: const Icon(Icons.logout),
            onPressed: _busy ? null : _logout,
          ),
      ],
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text('Үйлчилгээний удирдлага',
                  style: Theme.of(context).textTheme.headlineMedium),
              const SizedBox(height: 18),
              if (_busy) const LinearProgressIndicator(),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(_error!,
                      style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ),
              if (_notice != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(_notice!),
                ),
              _signedIn ? _catalog() : _loginForm(),
            ],
          ),
        ),
      ),
    ),
  );
}

class _DirectorServiceDialog extends StatefulWidget {
  final DirectorCatalogApi api;
  final DirectorService? existing;
  const _DirectorServiceDialog({required this.api, this.existing});

  @override
  State<_DirectorServiceDialog> createState() => _DirectorServiceDialogState();
}

class _DirectorServiceDialogState extends State<_DirectorServiceDialog> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _description;
  late final TextEditingController _min;
  late final TextEditingController _max;
  late final TextEditingController _aftercare;
  bool _busy = false;
  String? _error;
  late DirectorService? _baseline = widget.existing;
  DirectorService? _changed;
  bool _readFailed = false;

  @override
  void initState() {
    super.initState();
    final s = widget.existing;
    _name = TextEditingController(text: s?.name ?? '');
    _description = TextEditingController(text: s?.description ?? '');
    _min = TextEditingController(text: s?.minPrice.toString() ?? '');
    _max = TextEditingController(text: s?.maxPrice?.toString() ?? '');
    _aftercare = TextEditingController(text: s?.aftercareText ?? '');
  }

  @override
  void dispose() {
    for (final controller in [_name, _description, _min, _max, _aftercare]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _useServerValues() {
    final row = _changed!;
    _name.text = row.name;
    _description.text = row.description;
    _min.text = row.minPrice.toString();
    _max.text = row.maxPrice?.toString() ?? '';
    _aftercare.text = row.aftercareText ?? '';
    setState(() {
      _baseline = row;
      _changed = null;
      _error = null;
    });
  }

  Future<void> _save({bool checkOnly = false}) async {
    if (_busy || _changed != null || !_form.currentState!.validate()) return;
    final low = int.parse(_min.text.trim());
    final high = _max.text.trim().isEmpty ? null : int.parse(_max.text.trim());
    if (high != null && high < low) {
      setState(() => _error = 'Үнийн дээд хэмжээ доод хэмжээнээс бага байна.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    var reading = _baseline != null;
    try {
      final before = _baseline;
      if (before != null) {
        // Preflight avoids a known conflict. PUT checks the same snapshot atomically.
        final row = await widget.api.readService(before.id);
        if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
        _readFailed = false;
        reading = false;
        if (row.name != before.name || row.description != before.description ||
            row.minPrice != before.minPrice || row.maxPrice != before.maxPrice ||
            row.aftercareText != before.aftercareText || row.isActive != before.isActive) {
          _changed = row;
          _error = 'Үйлчилгээ өөрчлөгдсөн тул хадгалаагүй. Серверийн утгыг авбал таны засвар солигдоно.';
          return;
        }
      }
      if (checkOnly) return;
      await widget.api.saveService(
        id: widget.existing?.id,
        expected: before,
        name: _name.text,
        description: _description.text,
        minPrice: low,
        maxPrice: high,
        aftercareText: _aftercare.text,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      if (error is ApiFailure && (error.status == 401 || error.status == 403)) {
        widget.api.logout();
        Navigator.pop(context, false);
        return;
      }
      if (!reading && _baseline != null && error is ApiFailure && error.status == 409) {
        _readFailed = true;
        _error = 'Засвар зөрчилтэй тул хадгалаагүй. Серверийн мэдээлэл болон нэрийг дахин шалгана уу.';
        return;
      }
      _readFailed = reading;
      _error = reading
          ? 'Үйлчилгээг шалгаж чадсангүй. Засвар илгээгээгүй.'
          : error is ApiFailure ? error.message : 'Хадгалалт баталгаажаагүй. Жагсаалтыг шалгана уу.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String? _priceValidator(String? value, {bool optional = false}) {
    if (optional && (value == null || value.trim().isEmpty)) return null;
    final number = int.tryParse(value?.trim() ?? '');
    if (number == null || number < 0 || number > 1000000000) {
      return '0–1,000,000,000 хооронд бүхэл тоо оруулна уу.';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => PopScope<bool>(
    canPop: !_busy,
    child: _dialog(context),
  );

  Widget _dialog(BuildContext context) => AlertDialog(
    title: Text(widget.existing == null ? 'Үйлчилгээ бүртгэх' : 'Үйлчилгээ засах'),
    content: SizedBox(
      width: 520,
      child: SingleChildScrollView(
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Зөвхөн албан ёсны мэдээлэл оруулна уу. '
                  'Үнэ тодорхойгүй бол 0 гэж оруулна (үнэгүй гэсэн үг биш).'),
              const SizedBox(height: 12),
              TextFormField(
                controller: _name,
                enabled: !_busy,
                maxLength: 160,
                decoration: const InputDecoration(labelText: 'Үйлчилгээний нэр'),
                validator: (v) => v == null || v.trim().length < 2
                    ? 'Хоёроос дээш тэмдэгт оруулна уу.'
                    : null,
              ),
              TextFormField(
                controller: _description,
                enabled: !_busy,
                maxLength: 1500,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(labelText: 'Тайлбар'),
                validator: (v) => v == null || v.trim().isEmpty
                    ? 'Тайлбар шаардлагатай.'
                    : null,
              ),
              TextFormField(
                controller: _min,
                enabled: !_busy,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Үндсэн үнэ (₮)'),
                validator: (v) => _priceValidator(v),
              ),
              TextFormField(
                controller: _max,
                enabled: !_busy,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Үнийн дээд хэмжээ (заавал биш)'),
                validator: (v) => _priceValidator(v, optional: true),
              ),
              TextFormField(
                controller: _aftercare,
                enabled: !_busy,
                maxLength: 2500,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(labelText: 'Дараах арчилгааны заавар'),
              ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      if (_busy) const CircularProgressIndicator(),
      if (_error != null)
        Semantics(liveRegion: true, child: Text(_error!)),
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context, false),
        child: const Text('Болих'),
      ),
      if (_changed != null)
        OutlinedButton(
          onPressed: _busy ? null : _useServerValues,
          child: const Text('Серверийн утгыг авах'),
        )
      else if (_readFailed)
        OutlinedButton(
          onPressed: _busy ? null : () => _save(checkOnly: true),
          child: const Text('Дахин шалгах'),
        )
      else
        FilledButton(
          onPressed: _busy ? null : () => _save(),
          child: const Text('Хадгалах'),
        ),
    ],
  );
}
