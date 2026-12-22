import 'package:flutter/material.dart';

import 'live_flow_controller.dart';
import 'live_presentation.dart' show PatientPageHeading;
import 'models.dart';

class NotificationSettingsScreen extends StatefulWidget {
  final LiveFlowController flow;
  const NotificationSettingsScreen({super.key, required this.flow});
  @override
  State<NotificationSettingsScreen> createState() =>
      _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState
    extends State<NotificationSettingsScreen> {
  late final AuthSession? originalSession;
  LiveFlowController get flow => widget.flow;
  @override
  void initState() {
    super.initState();
    originalSession = flow.session;
    flow.addListener(onChange);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && flow.session == originalSession) {
        flow.loadNotificationPreferences();
      }
    });
  }

  void onChange() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    flow.removeListener(onChange);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final validSession =
        originalSession != null && flow.session == originalSession;
    final preferences = validSession ? flow.notificationPreferences : null;
    final readFailed = preferences == null && !flow.busy && flow.error != null;
    final editable = validSession && preferences != null && !flow.busy;
    final functional = flow.api.settings.usesMidnightUi;
    final demo = flow.api.settings.isPublicDemo;
    return Scaffold(
      appBar: AppBar(title: const Text('Мэдэгдлийн тохиргоо')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: !validSession
                  ? const Text(
                      'Нэвтрэх төлөв өөрчлөгдсөн. Буцаж дахин нэвтэрнэ үү.',
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        PatientPageHeading(
                          icon: Icons.notifications_active_outlined,
                          title: 'Мэдэгдэл авах сувгууд',
                          description: demo
                              ? 'Зөвшөөрлийг жишээгээр тохируулна. Бодит имэйл, SMS илгээхгүй.'
                              : functional
                              ? 'Захиалга баталгаажих эсвэл цуцлагдахад имэйл мэдэгдэл авах эсэхээ сонгоно уу.'
                              : 'Энэ эмнэлгийн мэдэгдэл авах зөвшөөрлөө сонгоно уу.',
                        ),
                        const SizedBox(height: 16),
                        if (flow.busy) ...[
                          const LinearProgressIndicator(),
                          const Text('Тохиргоог боловсруулж байна…'),
                        ],
                        if (!readFailed)
                          SwitchListTile(
                            secondary: const Icon(Icons.mail_outline_rounded),
                            title: const Text('Имэйл мэдэгдэл авах зөвшөөрөл'),
                            value: preferences != null && flow.emailConsent,
                            onChanged: editable
                                ? (v) => flow.changeNotificationConsent(email: v)
                                : null,
                          ),
                        if (!readFailed && !functional)
                          SwitchListTile(
                            secondary: const Icon(Icons.sms_outlined),
                            title: const Text('SMS мэдэгдэл авах зөвшөөрөл'),
                            value: preferences != null && flow.smsConsent,
                            onChanged: editable
                                ? (v) => flow.changeNotificationConsent(sms: v)
                                : null,
                          ),
                        if (preferences != null && !preferences.isEmailVerified)
                          const Text(
                            'Имэйл баталгаажаагүй тул имэйл мэдэгдэл илгээгдэхгүй.',
                          ),
                        if (!functional &&
                            preferences != null &&
                            !preferences.isPhoneVerified)
                          const Text(
                            'Утасны дугаар баталгаажаагүй тул SMS илгээгдэхгүй. Утас баталгаажуулах үйлдэл одоогоор аппад байхгүй.',
                          ),
                        if (readFailed)
                          Semantics(
                            liveRegion: true,
                            child: const Text(
                              'Мэдэгдлийн тохиргоог уншиж чадсангүй. '
                              'Одоогийн зөвшөөрлөө харахын тулд тохиргоог шинэчилнэ үү.',
                            ),
                          )
                        else
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            child: Text(
                              demo
                                  ? 'Тохиргоогоо хадгалаад буцна уу.'
                                  : functional
                                  ? 'Зөвшөөрөл нь таны имэйл хаягийг баталгаажуулахгүй. '
                                        'Захиалга хийхээс өмнө хадгална уу. '
                                        'Мэдэгдэл илгээхэд баталгаажсан имэйл болон ажиллаж буй имэйл үйлчилгээ шаардлагатай.'
                                  : 'Зөвшөөрөл нь холбоо барих мэдээллийг баталгаажуулахгүй. Мэдэгдэл илгээхэд баталгаажсан хаяг, дугаар болон ажиллаж буй илгээх үйлчилгээ шаардлагатай.',
                            ),
                          ),
                        if (flow.notice != null)
                          Semantics(
                            liveRegion: true,
                            child: Text(flow.notice!),
                          ),
                        if (!readFailed && flow.error != null)
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              flow.error!,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                        FilledButton(
                          onPressed: editable
                              ? flow.saveNotificationPreferences
                              : null,
                          child: const Text('Тохиргоо хадгалах'),
                        ),
                        OutlinedButton(
                          onPressed: flow.busy
                              ? null
                              : flow.loadNotificationPreferences,
                          child: const Text('Тохиргоог шинэчлэх'),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
