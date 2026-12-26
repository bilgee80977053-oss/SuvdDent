import 'package:flutter/material.dart';

import '../app/clinical_widgets.dart';

import 'dental_api.dart';
import 'live_flow_controller.dart';
import 'live_presentation.dart';
import 'models.dart';
import 'payment_estimate_screen.dart';

/// Displays a fresh same-owner read and refreshes after an explicit action.
/// Mutations stay in the shared patient controller and confirmation routes.
class AppointmentDetailScreen extends StatefulWidget {
  const AppointmentDetailScreen({
    super.key,
    required this.flow,
    required this.appointmentId,
    this.fromNotices = false,
    this.onCancel,
    this.onReschedule,
  });

  final LiveFlowController flow;
  final int appointmentId;
  final bool fromNotices;
  final Future<bool> Function(Appointment, BuildContext)? onCancel,
      onReschedule;

  @override
  State<AppointmentDetailScreen> createState() =>
      _AppointmentDetailScreenState();
}

class _AppointmentDetailScreenState extends State<AppointmentDetailScreen> {
  late final DentalApi _api;
  late final AuthSession? _session;
  Appointment? _appointment;
  bool _loading = false, _unavailable = false, _failed = false;
  bool _acting = false;
  String? _feedback;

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
      _feedback = null;
    });
  }

  Future<void> _perform(Future<bool> Function() action) async {
    if (!_validSession || _acting || widget.flow.busy) return;
    setState(() {
      _acting = true;
      _feedback = null;
    });
    try {
      final refresh = await action();
      if (!mounted || !_validSession || !refresh) return;
      setState(() => _feedback = widget.flow.error ?? widget.flow.notice);
      if (ModalRoute.of(context)?.isCurrent == true) await _load();
    } finally {
      if (mounted) setState(() => _acting = false);
    }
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
    if (appointment != null &&
        widget.flow.resolveCancellationFromDetail(appointment)) {
      _feedback = null;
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
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: IconButton(
          tooltip: 'Буцах',
          onPressed: _acting ? null : () => Navigator.maybePop(context),
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
        ),
        title: const Text('Захиалгын мэдээлэл'),
      ),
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
                ] else if (_appointment case final value?) ...[
                  AppointmentDetailsCard(appointment: value),
                  if (_feedback != null)
                    Semantics(liveRegion: true, child: Text(_feedback!)),
                  if (widget.onReschedule case final move?)
                    if (widget.flow.canReschedule(value))
                      MidnightPress(
                        enabled: !_acting,
                        child: FilledButton(
                          onPressed: _acting
                              ? null
                              : () => _perform(() => move(value, context)),
                          child: const Text('Захиалгын цаг шилжүүлэх'),
                        ),
                      ),
                  if (!widget.fromNotices &&
                      widget.flow.uncertainCancellations.contains(value.id))
                    OutlinedButton(
                      onPressed: _acting
                          ? null
                          : () => _perform(() async {
                              await widget.flow.reconcileCancellation(value.id);
                              return true;
                            }),
                      child: const Text('Цуцлалтын төлөв шалгах'),
                    ),
                  if (widget.onCancel case final cancel?)
                    if (widget.flow.canCancel(value))
                      TextButton(
                        onPressed: _acting
                            ? null
                            : () => _perform(() => cancel(value, context)),
                        child: const Text('Захиалга цуцлах'),
                      ),
                  OutlinedButton.icon(
                    onPressed: _acting
                        ? null
                        : () {
                            if (!_validSession) return;
                            Navigator.of(context).push<void>(
                              MaterialPageRoute<void>(
                                builder: (_) => PaymentEstimateScreen(
                                  api: _api,
                                  appointment: value,
                                  sessionFlow: widget.flow,
                                  allowEstimateEmail: !widget.fromNotices &&
                                      _api.settings.allowsPaymentEstimateEmail,
                                ),
                              ),
                            );
                          },
                    icon: const Icon(Icons.receipt_long_outlined),
                    label: const Text('Төлбөр / үнийн мэдээлэл'),
                  ),
                ],
                const SizedBox(height: 16),
                OutlinedButton(
                  onPressed: _acting ? null : () => Navigator.maybePop(context),
                  child: Text(widget.fromNotices
                      ? 'Мэдэгдэл рүү буцах'
                      : 'Миний цагууд руу буцах'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
