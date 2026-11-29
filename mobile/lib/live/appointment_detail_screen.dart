import 'package:flutter/material.dart';

import 'dental_api.dart';
import 'live_flow_controller.dart';
import 'live_presentation.dart';
import 'models.dart';

/// Displays a fresh same-owner read. It never uses a history row as content
/// and never sends a write or assumes an appointment's current status.
class AppointmentDetailScreen extends StatefulWidget {
  const AppointmentDetailScreen({
    super.key,
    required this.flow,
    required this.appointmentId,
  });

  final LiveFlowController flow;
  final int appointmentId;

  @override
  State<AppointmentDetailScreen> createState() =>
      _AppointmentDetailScreenState();
}

class _AppointmentDetailScreenState extends State<AppointmentDetailScreen> {
  late final DentalApi _api;
  late final AuthSession? _session;
  Appointment? _appointment;
  bool _loading = false, _unavailable = false, _failed = false;

  bool get _validSession =>
      _session != null &&
      identical(widget.flow.session, _session) &&
      identical(widget.flow.api, _api) &&
      _api.authenticated;

  @override
  void initState() {
    super.initState();
    _api = widget.flow.api;
    _session = widget.flow.session;
    widget.flow.addListener(_sessionChanged);
    _load();
  }

  void _sessionChanged() {
    if (_validSession || !mounted) return;
    setState(() {
      _appointment = null;
      _loading = false;
      _failed = false;
      _unavailable = true;
    });
  }

  Future<void> _load() async {
    if (!_validSession || _loading) return;
    setState(() {
      _appointment = null;
      _loading = true;
      _failed = false;
      _unavailable = false;
    });
    Appointment? appointment;
    var unavailable = false, failed = false;
    try {
      appointment = await _api.appointment(widget.appointmentId);
    } on ApiFailure catch (error) {
      unavailable = error.status == 403 || error.status == 404;
      failed = !unavailable;
    } catch (_) {
      failed = true;
    }
    if (!mounted) return;
    if (!_validSession) {
      // A 401 can clear the API token before/in lieu of a flow notification.
      _sessionChanged();
      return;
    }
    setState(() {
      _appointment = appointment;
      _loading = false;
      _unavailable = unavailable;
      _failed = failed;
    });
  }

  @override
  void dispose() {
    widget.flow.removeListener(_sessionChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canView = _validSession;
    return Scaffold(
      appBar: AppBar(title: const Text('Захиалгын мэдээлэл')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                if (!canView || _unavailable)
                  Semantics(
                    liveRegion: true,
                    child: const Text('Захиалгын мэдээлэл харах боломжгүй.'),
                  )
                else if (_loading) ...[
                  const LinearProgressIndicator(
                    semanticsLabel: 'Захиалгын мэдээлэл ачаалж байна',
                  ),
                  const SizedBox(height: 12),
                  const Text('Захиалгын мэдээлэл ачаалж байна…'),
                ] else if (_failed) ...[
                  Semantics(
                    liveRegion: true,
                    child: const Text('Мэдээллийг ачаалж чадсангүй.'),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: _load,
                    child: const Text('Дахин оролдох'),
                  ),
                ] else if (_appointment case final value?)
                  AppointmentDetailsCard(appointment: value),
                const SizedBox(height: 16),
                OutlinedButton(
                  onPressed: () => Navigator.maybePop(context),
                  child: const Text('Миний цагууд руу буцах'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
