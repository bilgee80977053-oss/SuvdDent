import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'dental_api.dart' show ApiFailure;
import 'director_catalog_api.dart' show DirectorDoctor, DirectorWorkingHour;
import 'doctor_self_api.dart';
import 'models.dart';

class DoctorSelfScreen extends StatefulWidget {
  const DoctorSelfScreen({super.key, required this.settings, this.client});
  final ApiSettings settings;
  final http.Client? client;

  @override
  State<DoctorSelfScreen> createState() => _DoctorSelfScreenState();
}

class _DoctorSelfScreenState extends State<DoctorSelfScreen> {
  late final _api = DoctorSelfApi(widget.settings, client: widget.client);
  final _identifier = TextEditingController();
  final _password = TextEditingController();
  final _form = GlobalKey<FormState>();
  DirectorDoctor? _profile;
  String? _message;
  bool _busy = false, _reloadAfterWrite = false;
  int _epoch = 0;

  @override
  void dispose() {
    _api.close();
    _identifier.dispose();
    _password.dispose();
    super.dispose();
  }

  void _logout() {
    _epoch++;
    _api.logout();
    _identifier.clear();
    _password.clear();
    setState(() {
      _reloadAfterWrite = false;
      _profile = null;
      _message = null;
      _busy = false;
    });
  }

  Future<void> _load() async {
    if (_busy || (!_api.authenticated && !_form.currentState!.validate())) return;
    final epoch = _epoch;
    setState(() {
      _busy = true;
      _reloadAfterWrite = false;
      _profile = null;
      _message = null;
    });
    try {
      if (!_api.authenticated) {
        final login = _api.login(_identifier.text, _password.text);
        _password.clear();
        await login;
        if (!mounted || epoch != _epoch) return;
        setState(_identifier.clear);
      }
      final profile = await _api.profile();
      if (mounted && epoch == _epoch) _profile = profile;
    } catch (error) {
      if (!mounted || epoch != _epoch) return;
      if (!_api.authenticated) {
        _message = 'Нэвтрэлт баталгаажаагүй. Эмнэлгийн эмчийн эрхээр дахин нэвтэрнэ үү.';
      } else if (error is ApiFailure && error.status == 404) {
        _message = 'Эмчийн профайл олдсонгүй. Эмнэлгийн захиралтай холбогдоно уу.';
      } else {
        _message = 'Профайл, хуваарийг ачаалж чадсангүй.';
      }
    } finally {
      if (mounted && epoch == _epoch) setState(() => _busy = false);
    }
  }

  Future<void> _edit(DirectorDoctor profile) async {
    if (_busy || !_api.authenticated || !profile.isActive) return;
    final epoch = _epoch;
    final hours = await showDialog<List<DirectorWorkingHour>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _WeekEditor(profile),
    );
    if (!mounted || epoch != _epoch || hours == null || _busy ||
        !_api.authenticated || !identical(profile, _profile)) {
      return;
    }
    setState(() {
      _busy = true;
      _reloadAfterWrite = false;
      _profile = null;
      _message = null;
    });
    try {
      final saved = await _api.saveHours(profile, hours);
      if (!mounted || epoch != _epoch) return;
      _profile = saved;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ажлын хуваарь хадгалагдлаа.')),
      );
    } catch (error) {
      if (!mounted || epoch != _epoch) return;
      _reloadAfterWrite = _api.authenticated;
      _message = !_api.authenticated
          ? 'Эмчийн эрхээр дахин нэвтэрнэ үү.'
          : error is ApiFailure && error.status == 409
              ? 'Хуваарь өөрчлөгдсөн эсвэл завгүй байна. Шинэ мэдээллийг уншина уу.'
              : 'Хадгалалт баталгаажаагүй. Хуваариа дахин уншиж шалгана уу.';
    } finally {
      if (mounted && epoch == _epoch) setState(() => _busy = false);
    }
  }

  static const days = ['Ням', 'Даваа', 'Мягмар', 'Лхагва', 'Пүрэв', 'Баасан', 'Бямба'];

  static String _clock(int minutes) =>
      '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';

  Widget _schedule(DirectorDoctor profile) {
    final theme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(profile.fullName, style: theme.headlineSmall),
        Text(profile.specialty, style: theme.titleMedium),
        Text('Ажиллаж эхэлсэн он: ${profile.practiceStartYear}'),
        Text(profile.isActive ? 'Профайл идэвхтэй' : 'Профайл идэвхгүй'),
        Text(profile.isPublished ? 'Нийтлэгдсэн' : 'Нийтлээгүй'),
        if (profile.biography?.trim().isNotEmpty == true)
          Text(profile.biography!.trim()),
        const Divider(height: 32),
        Semantics(header: true, child: Text('Долоо хоногийн хуваарь', style: theme.titleLarge)),
        const Text('Эмнэлгийн орон нутгийн цагаар'),
        if (profile.isActive)
          OutlinedButton(
            onPressed: _busy ? null : () => _edit(profile),
            child: const Text('Ажлын хуваарь засах'),
          ),
        if (profile.workingHours.isEmpty)
          const Text('Ажлын цаг тохируулаагүй байна.')
        else
          for (final day in [1, 2, 3, 4, 5, 6, 0])
            Card(
              child: ListTile(
                title: Text(days[day]),
                subtitle: Text(profile.workingHours.any((h) => h.dayOfWeek == day)
                    ? profile.workingHours.where((h) => h.dayOfWeek == day)
                        .map((h) => '${_clock(h.startMinute)}–${_clock(h.endMinute)}')
                        .join('\n')
                    : 'Цаг тохируулаагүй'),
              ),
            ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Эмчийн хэсэг'),
      actions: [
        if (_api.authenticated)
          IconButton(onPressed: _logout, tooltip: 'Гарах', icon: const Icon(Icons.logout)),
      ],
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (_busy)
                const LinearProgressIndicator(semanticsLabel: 'Ачаалж байна'),
              if (_message != null)
                Semantics(liveRegion: true, child: Text(_message!)),
              if (!_api.authenticated)
                Form(
                  key: _form,
                  child: Column(children: [
                    TextFormField(
                      controller: _identifier,
                      enabled: !_busy,
                      decoration: const InputDecoration(labelText: 'Утас эсвэл имэйл'),
                      validator: (v) => v!.trim().isEmpty ? 'Нэвтрэх нэр оруулна уу.' : null,
                    ),
                    TextFormField(
                      controller: _password,
                      enabled: !_busy,
                      obscureText: true,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: const InputDecoration(labelText: 'Нууц үг'),
                      validator: (v) => v!.isEmpty ? 'Нууц үг оруулна уу.' : null,
                      onFieldSubmitted: (_) => _load(),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: _busy ? null : _load,
                      child: const Text('Эмчээр нэвтрэх'),
                    ),
                  ]),
                )
              else ...[
                OutlinedButton.icon(
                  onPressed: _busy ? null : _load,
                  icon: const Icon(Icons.refresh),
                  label: Text(_reloadAfterWrite
                      ? 'Хуваарийг дахин унших'
                      : _message == null ? 'Мэдээлэл шинэчлэх' : 'Дахин оролдох'),
                ),
                if (_profile case final profile?) _schedule(profile),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

class _WeekEditor extends StatefulWidget {
  const _WeekEditor(this.profile);
  final DirectorDoctor profile;

  @override
  State<_WeekEditor> createState() => _WeekEditorState();
}

class _WeekEditorState extends State<_WeekEditor> {
  final _fields = <TextEditingController>[];
  String? _error;
  bool _submitted = false;

  @override
  void initState() {
    super.initState();
    for (var day = 0; day < 7; day++) {
      final rows = widget.profile.workingHours.where((h) => h.dayOfWeek == day);
      final clock = _DoctorSelfScreenState._clock;
      _fields.add(TextEditingController(text: rows
          .map((h) => '${clock(h.startMinute)}-${clock(h.endMinute)}').join('\n')));
    }
  }

  @override
  void dispose() {
    for (final field in _fields) {
      field.dispose();
    }
    super.dispose();
  }

  void _submit() {
    if (_submitted) return;
    final hours = <DirectorWorkingHour>[];
    final pattern = RegExp(r'^([01]\d|2[0-3]):([0-5]\d)\s*[-–]\s*([01]\d|2[0-4]):([0-5]\d)$');
    for (var day = 0; day < 7; day++) {
      final name = _DoctorSelfScreenState.days[day];
      for (final line in _fields[day].text.split('\n')) {
        if (line.trim().isEmpty) continue;
        final match = pattern.firstMatch(line.trim());
        if (match == null) {
          setState(() => _error = '$name · 09:00-12:00 хэлбэрээр оруулна уу.');
          return;
        }
        final start = int.parse(match[1]!) * 60 + int.parse(match[2]!);
        final end = int.parse(match[3]!) * 60 + int.parse(match[4]!);
        if (end > 1440 || start >= end) {
          setState(() => _error = '$name · Эхлэх, дуусах цагийг шалгана уу.');
          return;
        }
        if (hours.any((h) => h.dayOfWeek == day &&
            start < h.endMinute && h.startMinute < end)) {
          setState(() => _error = '$name · Ажлын цаг давхцаж байна.');
          return;
        }
        if (hours.length >= 70) {
          setState(() => _error = 'Нийт 70 хүртэл интервал оруулна уу.');
          return;
        }
        hours.add(DirectorWorkingHour(dayOfWeek: day, startMinute: start, endMinute: end));
      }
    }
    _submitted = true;
    Navigator.pop(context, hours);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Ажлын хуваарь'),
    content: SizedBox(
      width: 460,
      child: SingleChildScrollView(
        child: Column(children: [
          const Text('Долоо хоногийн хуваарь бүхэлдээ солигдоно. Эмнэлгийн цагаар '
              'интервал бүрийг тусдаа мөрөнд оруулна уу. Хоосон өдрийн цаг арилна.'),
          for (final day in [1, 2, 3, 4, 5, 6, 0])
            TextField(
              controller: _fields[day],
              minLines: 1,
              maxLines: 5,
              decoration: InputDecoration(
                labelText: _DoctorSelfScreenState.days[day],
                hintText: '09:00-12:00',
              ),
            ),
        ]),
      ),
    ),
    actions: [
      if (_error != null)
        Semantics(liveRegion: true, child: Text(_error!)),
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Болих')),
      FilledButton(onPressed: _submit, child: const Text('Хуваарь хадгалах')),
    ],
  );
}
