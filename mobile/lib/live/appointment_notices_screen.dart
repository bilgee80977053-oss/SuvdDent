import 'package:flutter/material.dart';

import '../app/clinical_widgets.dart';
import 'appointment_detail_screen.dart';
import 'dental_api.dart';
import 'live_flow_controller.dart';
import 'live_presentation.dart';
import 'models.dart';
import 'notification_settings_screen.dart';

/// Current patient-owned appointment status; not email delivery history.
class AppointmentNoticesScreen extends StatefulWidget {
  const AppointmentNoticesScreen({super.key, required this.flow});

  final LiveFlowController flow;

  @override
  State<AppointmentNoticesScreen> createState() =>
      _AppointmentNoticesScreenState();
}

class _AppointmentNoticesScreenState extends State<AppointmentNoticesScreen> {
  late final DentalApi _api;
  late final AuthSession? _session;
  List<AppointmentNotice>? _items;
  bool _loading = false, _failed = false;

  bool get _authorized =>
      _session?.role == 'Patient' &&
      identical(_session, widget.flow.session) &&
      identical(_api, widget.flow.api) &&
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
    if (!mounted || _authorized) return;
    setState(() {
      _items = null;
      _loading = false;
      _failed = false;
    });
  }

  Future<void> _load() async {
    if (!_authorized || _loading) return;
    setState(() {
      _loading = true;
      _failed = false;
      _items = null;
    });
    try {
      final items = await _api.appointmentNotices();
      for (final item in items) {
        // Treat a malformed clinic time zone as unavailable rather than guessing.
        LiveLabels.local(item.appointmentStartUtc, item.clinicTimeZoneId);
      }
      if (!mounted || !_authorized) return;
      setState(() => _items = items);
    } catch (_) {
      if (mounted && _authorized) setState(() => _failed = true);
    } finally {
      if (mounted && _authorized) setState(() => _loading = false);
    }
  }

  Future<void> _openAppointment(AppointmentNotice notice) async {
    if (!_authorized ||
        widget.flow.busy ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => AppointmentDetailScreen(
          flow: widget.flow,
          appointmentId: notice.appointmentId,
          fromNotices: true,
        ),
      ),
    );
    // The appointment may have changed since the notice was loaded.
    if (mounted && _authorized) await _load();
  }

  void _openSettings() {
    if (!_authorized || widget.flow.busy) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NotificationSettingsScreen(flow: widget.flow),
      ),
    );
  }

  @override
  void dispose() {
    widget.flow.removeListener(_sessionChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: ClinicalHeader(onBack: () => Navigator.of(context).maybePop()),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 700),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Semantics(
                header: true,
                child: Text(
                  'Мэдэгдэл',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              ),
              const SizedBox(height: 8),
              if (!_authorized)
                const Text('Мэдэгдлээ харахын тулд дахин нэвтэрнэ үү.')
              else ...[
                const Text(
                  'Таны захиалгын одоогийн төлөв. Имэйл хүргэлтийн түүх биш.',
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _openSettings,
                  icon: const Icon(Icons.settings_outlined),
                  label: const Text('Мэдэгдлийн тохиргоо'),
                ),
                const SizedBox(height: 16),
                if (_items != null) ...[
                  OutlinedButton.icon(
                    onPressed: _load,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Мэдэгдлээ шинэчлэх'),
                  ),
                  const SizedBox(height: 12),
                ],
                if (_loading) ...[
                  const LinearProgressIndicator(
                    semanticsLabel: 'Мэдэгдэл ачаалж байна',
                  ),
                  const SizedBox(height: 8),
                  const Text('Мэдэгдлийг ачаалж байна…'),
                ] else if (_failed) ...[
                  const Text('Мэдэгдлийг ачаалж чадсангүй.'),
                  OutlinedButton(
                    onPressed: _load,
                    child: const Text('Дахин оролдох'),
                  ),
                ] else if (_items?.isEmpty ?? false)
                  const Text('Одоогоор захиалгын мэдэгдэл алга.')
                else
                  for (final item in _items ?? const <AppointmentNotice>[])
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(switch (item.kind) {
                              AppointmentNoticeKind.confirmed =>
                                'Захиалга баталгаажсан',
                              AppointmentNoticeKind.rescheduled =>
                                'Захиалгын цаг шилжсэн',
                              AppointmentNoticeKind.cancelled =>
                                'Захиалга цуцлагдсан',
                            }, style: Theme.of(context).textTheme.titleMedium),
                            const SizedBox(height: 8),
                            Text('Захиалгын дугаар: №${item.appointmentId}'),
                            const SizedBox(height: 4),
                            Text(
                              'Захиалгын эхлэх цаг: ${LiveLabels.instant(item.appointmentStartUtc, item.clinicTimeZoneId)}',
                            ),
                            TextButton.icon(
                              onPressed: () => _openAppointment(item),
                              icon: const Icon(Icons.event_note_outlined),
                              label: Text('№${item.appointmentId} захиалгыг харах'),
                            ),
                          ],
                        ),
                      ),
                    ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}
