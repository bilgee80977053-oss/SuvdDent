import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app_theme.dart';
import '../app/clinical_widgets.dart';
import '../app/form_accessibility.dart';
import '../app/midnight_auth.dart';
import '../app/midnight_motion.dart';
import '../app/navy_blush_patient.dart';
import 'dental_api.dart';
import 'live_flow_controller.dart';
import 'models.dart';
import 'live_presentation.dart';
import 'notification_settings_screen.dart';
import 'clinical_service_details.dart';
import 'appointment_detail_screen.dart';
import 'appointment_notices_screen.dart';
import 'appointment_success_actions.dart';
import 'dental_knowledge.dart';
import 'payment_estimate_screen.dart';
import 'patient_invoice_review.dart';
import 'profile_settings_screen.dart';
import 'reschedule_appointment_screen.dart';

class LivePatientFlow extends StatefulWidget {
  final ApiSettings settings;
  final DentalApi? api;
  final bool landOnHomeAfterLogin;
  // Explicit review-only injection. The normal app supplies no reader.
  final InvoiceReviewReader? invoiceReviewReader;
  const LivePatientFlow({
    super.key,
    required this.settings,
    this.api,
    this.landOnHomeAfterLogin = false,
    this.invoiceReviewReader,
  });
  @override
  State<LivePatientFlow> createState() => _LivePatientFlowState();
}

enum _PatientSection { home, booking, appointments, profile }

class _LivePatientFlowState extends State<LivePatientFlow> {
  late final LiveFlowController flow;
  final historyScroll = ScrollController();
  int? reviewBookingId, _pendingTreatmentId;

  InvoiceReviewReader? get reviewReader =>
      kReleaseMode || flow.session == null ? null : widget.invoiceReviewReader;
  final identifier = TextEditingController(),
      password = TextEditingController(),
      confirmPassword = TextEditingController(),
      name = TextEditingController(),
      email = TextEditingController(),
      phone = TextEditingController(),
      code = TextEditingController();
  final otpFocus = FocusNode();
  final _authFields = <TextEditingController, FocusNode>{};

  FocusNode _authFocus(TextEditingController controller) =>
      _authFields.putIfAbsent(controller, FocusNode.new);

  final authKey = GlobalKey<FormState>(),
      profileKey = GlobalKey<FormState>(),
      verifyKey = GlobalKey<FormState>();
  bool registering = false, recoveringEmail = false;
  bool landedAfterLogin = false;
  bool showMidnightOnboarding = false;
  final _sections = <_PatientSection>[_PatientSection.home];
  _PatientSection get section => _sections.last;
  bool get showHistory => section == _PatientSection.appointments;
  bool get showProfile => section == _PatientSection.profile;
  bool reviewingRegistrationEmail = false;
  bool emailCodeAccepted = false;
  final Set<TextEditingController> visiblePasswords = {};
  Timer? resendTimer;
  int resendSeconds = 0;
  static const emailReviewTitle = 'Имэйл хаягаа баталгаажуулна уу';

  static const titles = [
    'Эмнэлэг сонгох',
    'Нэвтрэх / Бүртгүүлэх',
    'Бүртгэл баталгаажуулах',
    'Миний мэдээлэл',
    'Үйлчилгээ сонгох',
    'Эмч сонгох',
    'Боломжит цаг сонгох',
    'Захиалга баталгаажуулах',
  ];
  @override
  void initState() {
    super.initState();
    flow = LiveFlowController(widget.api ?? DentalApi(widget.settings));
    flow.addListener(onChange);
  }

  @override
  void didUpdateWidget(covariant LivePatientFlow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.invoiceReviewReader != widget.invoiceReviewReader) {
      reviewBookingId = null;
    }
    if (oldWidget.settings.baseUrl != widget.settings.baseUrl ||
        oldWidget.settings.clinicId != widget.settings.clinicId ||
        oldWidget.api != widget.api) {
      reviewBookingId = null;
      flow.changeClinic(widget.api ?? DentalApi(widget.settings));
    }
  }

  void onChange() {
    if (flow.session == null) reviewBookingId = null;
    if (flow.session == null && flow.step == 0) {
      _pendingTreatmentId = null;
      landedAfterLogin = false;
      showMidnightOnboarding = false;
      for (final field in [
        identifier,
        password,
        confirmPassword,
        name,
        email,
        phone,
        code,
      ]) {
        field.clear();
      }
      _sections
        ..clear()
        ..add(_PatientSection.home);
      reviewingRegistrationEmail = false;
      emailCodeAccepted = false;
      visiblePasswords.clear();
      resendTimer?.cancel();
      resendSeconds = 0;
    } else if (flow.step == 1 && section == _PatientSection.home) {
      // login() intentionally resets the old session before re-entering auth.
      _sections.add(_PatientSection.booking);
    } else if (widget.landOnHomeAfterLogin &&
        widget.settings.usesMidnightUi &&
        flow.step == 2 &&
        flow.identity != null &&
        !landedAfterLogin) {
      landedAfterLogin = true;
      _sections
        ..clear()
        ..add(_PatientSection.home);
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    resendTimer?.cancel();
    flow.removeListener(onChange);
    flow.dispose();
    historyScroll.dispose();
    otpFocus.dispose();
    for (final focus in _authFields.values) {
      focus.dispose();
    }

    for (final c in [
      identifier,
      password,
      confirmPassword,
      name,
      email,
      phone,
      code,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get navyBlush => NavyBlushColors.active(context);

  bool get usesMidnightAuth =>
      widget.settings.usesMidnightUi && flow.session == null;

  Widget field(
    TextEditingController controller,
    String label, {
    bool secret = false,
    bool optional = false,
    TextInputType? keyboard,
    TextCapitalization capitalization = TextCapitalization.none,
    Iterable<String>? autofillHints,
    TextEditingController? next,
    VoidCallback? submit,
    String? Function(String)? validate,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: TextFormField(
      controller: controller,
      enabled: !flow.busy,
      obscureText: secret && !visiblePasswords.contains(controller),
      autocorrect: !secret,
      enableSuggestions: !secret,
      keyboardType: keyboard,
      textCapitalization: capitalization,
      autofillHints: widget.settings.isPublicDemo ? null : autofillHints,
      focusNode: autofillHints != null ? _authFocus(controller) : null,
      textInputAction: next != null
          ? TextInputAction.next
          : submit != null
          ? TextInputAction.done
          : null,
      onFieldSubmitted: next != null
          ? (_) => _authFocus(next).requestFocus()
          : submit != null
          ? (_) => submit()
          : null,
      autovalidateMode: usesMidnightAuth && autofillHints != null
          ? AutovalidateMode.onUnfocus
          : AutovalidateMode.disabled,
      style: usesMidnightAuth
          ? TextStyle(color: MidnightColors.textOf(context))
          : null,
      cursorColor: usesMidnightAuth ? MidnightColors.accentOf(context) : null,
      decoration:
          (usesMidnightAuth && !navyBlush
                  ? midnightAuthDecoration(label)
                  : InputDecoration(labelText: label))
              .copyWith(
                suffixIcon: secret && usesMidnightAuth
                    ? IconButton(
                        tooltip: visiblePasswords.contains(controller)
                            ? 'Нууц үг нуух'
                            : 'Нууц үг харах',
                        onPressed: !flow.busy
                            ? () => setState(() {
                                if (!visiblePasswords.remove(controller)) {
                                  visiblePasswords.add(controller);
                                }
                              })
                            : null,
                        icon: Icon(
                          visiblePasswords.contains(controller)
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                        ),
                      )
                    : null,
              ),
      validator: (v) {
        if (!optional && (v == null || v.trim().isEmpty)) {
          return 'Энэ талбарыг бөглөнө үү.';
        }
        return validate?.call(v ?? '');
      },
    ),
  );
  Widget button(
    String label,
    VoidCallback action, {
    bool enabled = true,
    bool secondary = false,
    String? semanticContext,
  }) {
    final canPress = !flow.busy && enabled;
    final onPressed = canPress ? action : null;
    final text = Text(
      label,
      semanticsLabel: semanticContext == null ? null : '$label, $semanticContext',
    );
    final control = secondary
        ? OutlinedButton(
            onPressed: onPressed,
            style: OutlinedButton.styleFrom(
              foregroundColor: MidnightColors.accentOf(context),
              backgroundColor: usesMidnightAuth
                  ? MidnightColors.surfaceOf(context)
                  : null,
              minimumSize: const Size.fromHeight(52),
              side: BorderSide(
                color: usesMidnightAuth
                    ? MidnightColors.lineOf(context)
                    : MidnightColors.lineOf(context),
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(15),
              ),
            ),
            child: text,
          )
        : FilledButton(
            onPressed: onPressed,
            style: usesMidnightAuth
                ? FilledButton.styleFrom(
                    backgroundColor: MidnightColors.solidOf(context),
                    foregroundColor: MidnightColors.onSolidOf(context),
                    alignment: navyBlush ? Alignment.centerLeft : null,
                    minimumSize: Size(48, navyBlush ? 58 : 52),
                  )
                : null,
            child: text,
          );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: usesMidnightAuth
          ? MidnightPressFeedback(enabled: canPress, child: control)
          : MidnightPress(enabled: canPress, child: control),
    );
  }

  Widget empty(String message) =>
      Padding(padding: const EdgeInsets.all(20), child: Text(message));
  Widget choice(
    String label,
    String subtitle,
    bool selected,
    VoidCallback action,
  ) => ClinicalChoiceCard(
    label: label,
    subtitle: subtitle,
    selected: selected,
    onTap: !flow.busy && !flow.uncertainBooking ? action : null,
    leadingText: label.isEmpty ? '?' : label.substring(0, 1),
  );

  String local(DateTime time, String zone) {
    try {
      return LiveLabels.instant(time, zone);
    } on ApiFailure catch (e) {
      return e.message;
    }
  }

  Future<void> submitAuthForm() async {
    if (flow.busy ||
        !validateAndRevealFirstError(
          authKey.currentState,
          (c) => _authFields[c],
        )) {
      return;
    }
    FocusScope.of(context).unfocus();
    final secret = password.text;
    if (registering) {
      openEmailReview();
    } else {
      if (visiblePasswords.contains(password)) {
        setState(() => visiblePasswords.remove(password));
      }
      await flow.login(identifier.text.trim(), secret);
      if (mounted) password.clear();
    }
  }

  String? _validateDemoEmail(String value) =>
      RegExp(
        r'^[^\s@]+@example\.invalid$',
        caseSensitive: false,
      ).hasMatch(value.trim())
      ? null
      : 'Зөвхөн @example.invalid төгсгөлтэй жишээ хаяг ашиглана уу.';

  void setAuthRegistration(bool value) => setState(() {
    registering = value;
    recoveringEmail = false;
    password.clear();
    confirmPassword.clear();
    visiblePasswords.remove(password);
    visiblePasswords.remove(confirmPassword);
  });

  Widget auth() => Card(
    color: navyBlush ? Colors.transparent : null,
    shape: navyBlush ? const RoundedRectangleBorder() : null,
    child: AutofillGroup(
      onDisposeAction: AutofillContextAction.cancel,
      child: Padding(
        padding: navyBlush ? EdgeInsets.zero : const EdgeInsets.all(16),
        child: Form(
          key: authKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!navyBlush)
                SegmentedButton<bool>(
                  direction: MediaQuery.textScalerOf(context).scale(14) >= 22
                      ? Axis.vertical
                      : Axis.horizontal,
                  segments: const [
                    ButtonSegment(value: false, label: Text('Нэвтрэх')),
                    ButtonSegment(value: true, label: Text('Бүртгүүлэх')),
                  ],
                  selected: {registering},
                  onSelectionChanged: flow.busy
                      ? null
                      : (v) => setAuthRegistration(v.first),
                ),
              if (!navyBlush) const SizedBox(height: 20),
              if (registering) ...[
                field(
                  name,
                  widget.settings.isPublicDemo ? 'Жишээ нэр' : 'Овог нэр',
                  capitalization: TextCapitalization.words,
                  autofillHints: const [AutofillHints.name],
                  next: phone,
                ),
                field(
                  phone,
                  widget.settings.isPublicDemo
                      ? 'Жишээ утас (заавал биш)'
                      : 'Утасны дугаар',
                  optional: widget.settings.isPublicDemo,
                  keyboard: TextInputType.phone,
                  autofillHints: const [AutofillHints.telephoneNumberNational],
                  next: email,
                  validate: (v) => widget.settings.isPublicDemo
                      ? (v.trim().isEmpty ||
                                RegExp(r'^0000[0-9]{4}$').hasMatch(v.trim())
                            ? null
                            : 'Хоосон үлдээх эсвэл 00001234 шиг жишээ дугаар оруулна уу.')
                      : (RegExp(r'^(?:976)?[0-9]{8}$').hasMatch(v.trim())
                            ? null
                            : 'Монголын 8 оронтой гар утасны дугаар оруулна уу.'),
                ),
                field(
                  email,
                  'Имэйл хаяг',
                  keyboard: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  next: password,
                  validate: (v) => widget.settings.isPublicDemo
                      ? _validateDemoEmail(v)
                      : (RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                                .hasMatch(v.trim())
                            ? null
                            : 'Имэйл хаягаа шалгана уу.'),
                ),
              ] else
                field(
                  identifier,
                  widget.settings.isPublicDemo
                      ? 'Жишээ имэйл'
                      : 'Имэйл эсвэл утас',
                  validate: widget.settings.isPublicDemo
                      ? _validateDemoEmail
                      : null,
                  keyboard: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.username],
                  next: password,
                ),
              field(
                password,
                'Нууц үг',
                secret: true,
                keyboard: TextInputType.visiblePassword,
                autofillHints: registering
                    ? const [AutofillHints.newPassword]
                    : const [AutofillHints.password],
                next: registering ? confirmPassword : null,
                submit: registering ? null : submitAuthForm,
                validate: (v) => registering && v.length < 8
                    ? 'Нууц үг 8-аас доошгүй тэмдэгт байна.'
                    : null,
              ),
              if (registering)
                field(
                  confirmPassword,
                  'Нууц үг давтах',
                  secret: true,
                  keyboard: TextInputType.visiblePassword,
                  autofillHints: const [AutofillHints.newPassword],
                  submit: submitAuthForm,
                  validate: (v) => v == password.text
                      ? null
                      : 'Хоёр нууц үг таарахгүй байна.',
                ),
              button(
                registering ? 'Бүртгэл үүсгэх' : 'Нэвтрэх',
                submitAuthForm,
              ),
              if (flow.registration != null && emailCodeAccepted)
                button('Ирсэн кодыг оруулах', returnToOtp, secondary: true),
              if (navyBlush)
                NavyBlushProfileAction(
                  label: registering ? 'Нэвтрэх хэсэг рүү буцах' : 'Бүртгүүлэх',
                  onTap: flow.busy
                      ? null
                      : () => setAuthRegistration(!registering),
                ),
              if (!registering && !widget.settings.isPublicDemo)
                button(
                  recoveringEmail
                      ? 'Имэйл баталгаажуулалтыг хаах'
                      : 'Баталгаажуулах имэйл ирээгүй юу?',
                  () => setState(() {
                    recoveringEmail = !recoveringEmail;
                    if (recoveringEmail && identifier.text.contains('@')) {
                      email.text = identifier.text.trim();
                    }
                  }),
                  secondary: true,
                ),
              if (!registering && recoveringEmail) ...[
                const Text(
                  'Өмнө бүртгүүлсэн имэйлээ оруулаад баталгаажуулах '
                  'кодыг дахин хүснэ үү. Имэйл үйлчилгээ ажиллахгүй бол '
                  'код ирэхгүй, бүртгэл идэвхжихгүй. '
                  'Шинэ бүртгэл тасалдсан бол Бүртгүүлэх хэсэгт анх '
                  'оруулсан мэдээллээрээ үргэлжлүүлнэ үү.',
                ),
                const SizedBox(height: 12),
                field(
                  email,
                  'Бүртгүүлсэн имэйл',
                  keyboard: TextInputType.emailAddress,
                ),
                button('Баталгаажуулах код дахин илгээх', () async {
                  final address = email.text.trim();
                  if (!address.contains('@')) {
                    return;
                  }
                  await flow.resendRegistrationCode(address);
                }, secondary: true),
                field(
                  code,
                  widget.settings.isAcademic
                      ? 'Серверийн цонхонд гарсан 6 оронтой код'
                      : 'Имэйлээр ирсэн 6 оронтой код',
                  keyboard: TextInputType.number,
                ),
                button('Имэйлээр бүртгэлээ баталгаажуулах', () async {
                  final address = email.text.trim();
                  final pin = code.text.trim();
                  if (!address.contains('@') ||
                      pin.length != 6 ||
                      int.tryParse(pin) == null) {
                    return;
                  }
                  await flow.verifyRegistrationEmail(address, pin);
                  if (mounted && flow.error == null) {
                    code.clear();
                    setState(() => recoveringEmail = false);
                  }
                }),
              ],
            ],
          ),
        ),
      ),
    ),
  );
  String maskedRegistrationEmail() {
    final address = email.text.trim();
    final separator = address.indexOf('@');
    if (separator <= 0 || separator == address.length - 1) return '';
    final domain = address.substring(separator + 1);
    final localFirst = String.fromCharCode(address.runes.first);
    final domainFirst = String.fromCharCode(domain.runes.first);
    return '$localFirst•••@$domainFirst•••';
  }

  void openEmailReview() {
    FocusScope.of(context).unfocus();
    setState(() {
      reviewingRegistrationEmail = true;
      flow.error = null;
      flow.notice = null;
    });
    if (historyScroll.hasClients) historyScroll.jumpTo(0);
  }

  void returnToOtp() {
    FocusScope.of(context).unfocus();
    setState(() {
      reviewingRegistrationEmail = false;
      flow.error = null;
      flow.notice = null;
      flow.step = 2;
    });
    if (historyScroll.hasClients) historyScroll.jumpTo(0);
  }

  void startResendCountdown(int seconds) {
    resendTimer?.cancel();
    if (!mounted) return;
    setState(() => resendSeconds = seconds);
    if (seconds <= 0) return;
    resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final remaining = seconds - timer.tick;
      if (!mounted || remaining <= 0) timer.cancel();
      if (mounted) {
        setState(() => resendSeconds = remaining > 0 ? remaining : 0);
      }
    });
  }

  Future<void> sendRegistrationEmailCode() async {
    if (flow.busy || resendSeconds > 0) return;
    final pending = flow.registration;
    if (pending == null) {
      await flow.registerWithMethod(
        name.text.trim(),
        email.text.trim(),
        password.text,
        widget.settings.isPublicDemo && phone.text.trim().isEmpty
            ? null
            : phone.text.trim(),
        RegistrationMethod.email,
      );
    } else {
      await flow.requestRegistrationCode(RegistrationMethod.email);
    }
    if (!mounted || flow.step == 0) return;
    final currentPending = flow.registration;
    if (currentPending != null) {
      password.clear();
      confirmPassword.clear();
    }
    if (flow.error != null) {
      final seconds =
          flow.registrationRetryAfterSeconds ??
          (currentPending != pending
              ? currentPending?.retryAfterSeconds
              : null);
      if (seconds != null && seconds > 0) startResendCountdown(seconds);
      if (pending == null &&
          currentPending?.method == RegistrationMethod.email) {
        // The server found a previous accepted delivery; no new code was sent.
        setState(() {
          emailCodeAccepted = true;
          reviewingRegistrationEmail = false;
          flow.step = 2;
        });
      }
      return;
    }
    if (currentPending == null) return;
    code.clear();
    setState(() {
      emailCodeAccepted = true;
      reviewingRegistrationEmail = false;
    });
    startResendCountdown(currentPending.retryAfterSeconds ?? 60);
  }

  String get cooldownLabel {
    final minutes = (resendSeconds ~/ 60).toString().padLeft(2, '0');
    final seconds = (resendSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  Widget resendStatus() => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Semantics(
      liveRegion: resendSeconds == 0,
      label: resendSeconds == 0
          ? 'Шинэ код хүсэх боломжтой.'
          : 'Дахин хүсэх хүртэл $resendSeconds секунд.',
      child: ExcludeSemantics(
        child: Text(
          resendSeconds > 0
              ? 'Дахин хүсэх хүртэл $cooldownLabel'
              : 'Шинэ код хүсэх боломжтой.',
          style: const TextStyle(color: AppColors.muted),
        ),
      ),
    ),
  );

  Widget emailReview() {
    final destination = maskedRegistrationEmail();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClinicalInfoPanel(
          title: 'Бүртгэлийн имэйл',
          children: [ClinicalDetail('Код авах хаяг', destination)],
        ),
        const SizedBox(height: 12),
        Text(
          widget.settings.isPublicDemo
              ? 'Бодит имэйл болон SMS илгээхгүй. Код авахад жишээ код дэлгэц дээр гарна.'
              : widget.settings.isAcademic
              ? 'Сургалтын горимд бодит имэйл илгээхгүй. Код серверийн цонхонд гарна.'
              : 'Бүртгэлээ идэвхжүүлэх 6 оронтой кодыг энэ имэйл хаягаар хүснэ үү.',
        ),
        if (resendSeconds > 0) resendStatus(),
        button(
          'Код авах',
          sendRegistrationEmailCode,
          enabled: destination.isNotEmpty && resendSeconds == 0,
        ),
        if (emailCodeAccepted)
          button('Код оруулах хэсэг рүү буцах', returnToOtp, secondary: true)
        else if (flow.registration == null)
          button(
            'Бүртгэлийн мэдээлэл засах',
            backFromVerification,
            secondary: true,
          ),
      ],
    );
  }

  void backFromVerification() {
    if (flow.busy) return;
    if (reviewingRegistrationEmail) {
      if (emailCodeAccepted) {
        returnToOtp();
      } else if (flow.registration == null) {
        setState(() {
          reviewingRegistrationEmail = false;
          flow.error = null;
          flow.notice = null;
        });
      } else {
        flow.logout();
      }
    } else if (flow.step == 2 &&
        emailCodeAccepted &&
        flow.registration != null) {
      openEmailReview();
    } else {
      flow.back();
    }
  }

  Widget verification() {
    if (flow.session != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Нэвтрэлт амжилттай. Үргэлжлүүлэхийн тулд профайлаа нээнэ үү.',
          ),
          button('Миний профайлыг авах', flow.loadProfile),
        ],
      );
    }
    if (flow.registration == null) {
      return button('Нэвтрэх', () {
        flow.step = 1;
        flow.changed();
      });
    }
    final destination = maskedRegistrationEmail();
    return AutofillGroup(
      onDisposeAction: AutofillContextAction.cancel,
      child: Form(
        key: verifyKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (destination.isNotEmpty)
              ClinicalInfoPanel(
                title: 'Имэйл баталгаажуулалт',
                children: [ClinicalDetail('Код авах хаяг', destination)],
              ),
            const SizedBox(height: 12),
            Text(
              widget.settings.isPublicDemo
                  ? 'Үзүүлэнгийн код: 628374. Бодит имэйл, SMS илгээгээгүй.'
                  : widget.settings.isAcademic
                  ? 'Серверийн цонхонд гарсан сургалтын кодыг оруулна уу. Бодит имэйл илгээгээгүй.'
                  : 'Имэйлээр ирсэн 6 оронтой кодоо оруулна уу. Ирсэн захиа болон спам хавтсаа шалгаарай. Код 2 минут хүчинтэй.',
            ),
            const SizedBox(height: 16),
            oneTimeCodeInput(),
            button('Код шалгах', submitOtp),
            if (emailCodeAccepted &&
                flow.registration?.registrationToken != null) ...[
              resendStatus(),
              button(
                'Код дахин авах',
                sendRegistrationEmailCode,
                enabled: resendSeconds == 0,
                secondary: true,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget oneTimeCodeInput() {
    final context = this.context;
    final theme = Theme.of(context);
    final boxHeight = MediaQuery.textScalerOf(context)
        .scale(25)
        .clamp(56.0, 100.0)
        .toDouble();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(
          child: Text('6 оронтой код', style: theme.textTheme.titleMedium),
        ),
        const SizedBox(height: 9),
        Stack(
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: boxHeight,
              child: ExcludeSemantics(
                child: ListenableBuilder(
                  listenable: Listenable.merge([code, otpFocus]),
                  builder: (context, _) {
                    final position = code.selection.extentOffset;
                    return Row(
                      children: [
                        for (var index = 0; index < 6; index++) ...[
                          if (index > 0) const SizedBox(width: 5),
                          Expanded(
                            child: AnimatedContainer(
                              key: ValueKey('otp-cell-$index'),
                              duration: clinicalMotion(context, 150),
                              decoration: BoxDecoration(
                                color: usesMidnightAuth
                                    ? (index < code.text.length
                                          ? MidnightColors.surfaceOf(context)
                                          : MidnightAuthColors.surface)
                                    : (index < code.text.length
                                          ? AppColors.sky
                                          : Colors.white),
                                borderRadius: BorderRadius.circular(11),
                                border: Border.all(
                                  color: otpFocus.hasFocus && index == position
                                      ? (usesMidnightAuth
                                            ? MidnightAuthColors.ice
                                            : AppColors.blue)
                                      : (usesMidnightAuth
                                            ? MidnightColors.lineOf(context)
                                            : AppColors.line),
                                  width: otpFocus.hasFocus && index == position
                                      ? 2
                                      : 1,
                                ),
                              ),
                              // Paint the mask without a Unicode font fallback:
                              // the classroom web build works without CDN access.
                              child: index < code.text.length
                                  ? Center(
                                      child: SizedBox.square(
                                        key: ValueKey('otp-mask-$index'),
                                        dimension: 9,
                                        child: DecoratedBox(
                                          decoration: BoxDecoration(
                                            color: usesMidnightAuth
                                                ? MidnightAuthColors.ice
                                                : AppColors.navy,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                      ),
                                    )
                                  : null,
                            ),
                          ),
                        ],
                      ],
                    );
                  },
                ),
              ),
            ),
            // One real input, not six focus stops. This preserves native paste,
            // keyboard selection and OTP autofill; the cells are decorative.
            TextSelectionTheme(
              data: const TextSelectionThemeData(
                cursorColor: Colors.transparent,
                selectionColor: Colors.transparent,
              ),
              child: Semantics(
                label: '6 оронтой код',
                child: TextFormField(
                  key: const ValueKey('otp-input'),
                  controller: code,
                  focusNode: otpFocus,
                  enabled: !flow.busy,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  autofillHints: widget.settings.isPublicDemo
                      ? null
                      : const [AutofillHints.oneTimeCode],
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(6),
                  ],
                  autocorrect: false,
                  enableSuggestions: false,
                  obscureText: true,
                  style: TextStyle(
                    color: Colors.transparent,
                    // Keep the caret/digits aligned predictably without
                    // painting real OTP digits into the visual boxes.
                    fontSize: 18,
                    height: boxHeight / 18,
                  ),
                  decoration: const InputDecoration(
                    filled: false,
                    isCollapsed: true,
                    contentPadding: EdgeInsets.zero,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    errorBorder: InputBorder.none,
                    focusedErrorBorder: InputBorder.none,
                  ),
                  validator: (v) => RegExp(r'^[0-9]{6}$').hasMatch(v ?? '')
                      ? null
                      : '6 оронтой код оруулна уу.',
                  onFieldSubmitted: (_) => submitOtp(),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> submitOtp() async {
    if (flow.busy || !(verifyKey.currentState?.validate() ?? false)) return;
    await flow.verify(code.text);
    if (!mounted) return;
    code.clear();
    if (flow.registration == null && flow.step == 1) {
      resendTimer?.cancel();
      setState(() {
        registering = false;
        reviewingRegistrationEmail = false;
        emailCodeAccepted = false;
        resendSeconds = 0;
      });
    }
  }

  void openAppointmentNotices() {
    if (flow.busy ||
        flow.session?.role != 'Patient' ||
        !widget.settings.usesMidnightUi) {
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AppointmentNoticesScreen(flow: flow),
      ),
    );
  }

  void openNotificationSettings() {
    if (flow.busy || flow.session == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NotificationSettingsScreen(flow: flow),
      ),
    );
  }

  void openProfileSettings() {
    if (flow.busy || flow.session == null || flow.patient == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ProfileSettingsScreen(flow: flow),
      ),
    );
  }

  Widget profile() {
    final patient = flow.patient;
    if (navyBlush && patient != null && showProfile) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NavyBlushProfileCard(
            fullName: patient.fullName,
            phone: patient.phone,
          ),
          const SizedBox(height: 26),
          Text(
            'Бүртгэл ба тохиргоо',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          NavyBlushProfileAction(
            label: 'Профайлын мэдээлэл засах',
            onTap: flow.busy ? null : openProfileSettings,
          ),
          NavyBlushProfileAction(
            label: 'Миний захиалгууд',
            onTap: flow.busy ? null : openHistory,
          ),
          NavyBlushProfileAction(
            label: 'Мэдэгдэл',
            onTap: flow.busy ? null : openAppointmentNotices,
          ),
          NavyBlushProfileAction(
            label: 'Мэдэгдлийн тохиргоо',
            onTap: flow.busy ? null : openNotificationSettings,
          ),
          button('Үйлчилгээ авах', goToBooking),
          button(
            'Профайлыг шинэчлэх',
            () => flow.loadProfile(advance: false),
            secondary: true,
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (flow.patient != null) ...[
          ClinicalInfoPanel(
            title: flow.patient!.fullName,
            children: [
              ClinicalDetail('Утас', flow.patient!.phone),
              if (flow.patient!.dateOfBirth case final birth?)
                ClinicalDetail('Төрсөн огноо', birth),
              if (flow.patient!.address case final address?)
                ClinicalDetail('Хаяг', address),
            ],
          ),
          const SizedBox(height: 10),
          button(
            'Профайлын мэдээлэл засах',
            openProfileSettings,
            secondary: true,
          ),
          button(
            'Үйлчилгээ авах',
            showProfile ? goToBooking : flow.loadServices,
          ),
        ] else if (flow.profileMissing)
          Form(
            key: profileKey,
            child: Column(
              children: [
                const Text(
                  'Таны өвчтөний бүртгэл олдсонгүй. Бүртгэлээ үүсгэнэ үү.',
                ),
                field(
                  name,
                  widget.settings.isPublicDemo ? 'Жишээ нэр' : 'Овог нэр',
                ),
                field(
                  phone,
                  widget.settings.isPublicDemo ? 'Жишээ утас' : 'Утас',
                  keyboard: TextInputType.phone,
                  validate: widget.settings.isPublicDemo
                      ? (value) =>
                            RegExp(r'^0000[0-9]{4}$').hasMatch(value.trim())
                            ? null
                            : '00001234 шиг жишээ дугаар оруулна уу.'
                      : null,
                ),
                button('Миний профайл үүсгэх', () async {
                  if (profileKey.currentState!.validate()) {
                    final session = flow.session;
                    await flow.createProfile(
                      name.text.trim(),
                      phone.text.trim(),
                    );
                    if (mounted && identical(flow.session, session)) {
                      await continueSelectedTreatment();
                    }
                  }
                }),
              ],
            ),
          ),
        button('Профайлыг шинэчлэх', () async {
          final session = flow.session;
          await flow.loadProfile(advance: !showProfile);
          if (mounted && identical(flow.session, session)) {
            await continueSelectedTreatment();
          }
        }, secondary: true),
        button(
          'Мэдэгдлийн тохиргоо',
          openNotificationSettings,
          secondary: true,
        ),
      ],
    );
  }

  Future<void> openEducationalInfo(String category) async {
    if (widget.settings.usesMidnightUi && flow.busy) return;
    final session = flow.session;
    BookingService? service;
    String? unavailable;
    if (widget.settings.usesMidnightUi && session != null && !flow.busy) {
      final originalSection = section;
      final api = flow.api;
      await flow.loadServices(advance: false);
      if (!mounted ||
          !identical(flow.session, session) ||
          !identical(flow.api, api) ||
          section != originalSection) {
        return;
      }
      if (flow.error == null) {
        service = ClinicalServiceDetails.catalogMatch(category, flow.services);
        if (service == null) {
          unavailable =
              'Энэ эмчилгээний цагийг шууд захиалах боломжгүй. '
              'Үйлчилгээний жагсаалтаас шалгана уу.';
        }
      } else {
        unavailable =
            'Үйлчилгээний жагсаалтыг шинэчилж чадсангүй. '
            'Түр хүлээгээд дахин оролдоно уу.';
      }
    }
    if (!mounted) return;
    final selected = service;
    await ClinicalServiceDetails.show(
      context,
      category: category,
      service: selected,
      isAcademic: widget.settings.isSandboxCatalog,
      bookLabel: 'Эмчилгээний цаг захиалах',
      unavailableBookingMessage: flow.uncertainBooking
          ? 'Шинэ цаг захиалахын өмнө өмнөх хүсэлтийн үр дүнг шалгана уу.'
          : unavailable,
      onBook: selected == null || session == null || flow.uncertainBooking
          ? null
          : () => startSelectedTreatment(selected, session),
    );
  }

  Future<void> startSelectedTreatment(
    BookingService service,
    AuthSession session,
  ) async {
    if (!mounted ||
        flow.busy ||
        flow.uncertainBooking ||
        !identical(flow.session, session)) {
      return;
    }
    _pendingTreatmentId = service.id;
    selectSection(_PatientSection.booking);
    if (flow.patient == null) {
      await flow.loadProfile();
      if (!mounted || !identical(flow.session, session)) return;
    }
    await continueSelectedTreatment();
  }

  Future<void> continueSelectedTreatment() async {
    final id = _pendingTreatmentId;
    if (id == null ||
        flow.session == null ||
        flow.patient == null ||
        flow.busy ||
        flow.uncertainBooking ||
        section != _PatientSection.booking) {
      return;
    }
    _pendingTreatmentId = null;
    final service = flow.services.where((s) => s.id == id).firstOrNull;
    if (service == null) {
      await flow.loadServices();
      return;
    }
    if (flow.appointment != null) flow.newBooking();
    if (flow.service?.id == id && flow.step >= 5) return;
    flow.step = 4;
    flow.selectService(service);
    await flow.loadDoctors();
  }

  void openServiceInfo(BookingService s) {
    if (flow.busy || flow.uncertainBooking) return;
    final session = flow.session;
    final midnight = widget.settings.usesMidnightUi;
    ClinicalServiceDetails.show(
      context,
      category: s.name,
      service: s,
      isAcademic: widget.settings.isSandboxCatalog,
      bookLabel: midnight
          ? 'Эмчилгээний цаг захиалах'
          : 'Энэ үйлчилгээгээр цаг захиалах',
      onBook: () {
        if (!mounted ||
            flow.busy ||
            flow.uncertainBooking ||
            !identical(flow.session, session)) {
          return;
        }
        if (midnight && session != null) {
          startSelectedTreatment(s, session);
        } else {
          flow.selectService(s);
          flow.loadDoctors();
        }
      },
    );
  }

  void openPayment(Appointment appointment) {
    if (flow.session == null || flow.busy) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => PaymentEstimateScreen(
          api: flow.api,
          sessionFlow: flow,
          appointment: appointment,
          allowEstimateEmail: flow.api.settings.allowsPaymentEstimateEmail,
        ),
      ),
    );
  }

  Widget services() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        'Үйлчилгээ сонгон тайлбар, үнийн мэдээллийг харна уу.',
        style: TextStyle(color: MidnightColors.mutedOf(context), fontSize: 13),
      ),
      if (widget.settings.isSandboxCatalog)
        const Text(
          'Үзүүлэнгийн жишиг үнэ',
          style: TextStyle(color: AppColors.blue, fontWeight: FontWeight.w700),
        ),
      const SizedBox(height: 18),
      if (flow.services.isEmpty && !flow.busy && flow.error == null) ...[
        ClinicalInfoPanel(
          title: 'Цаг захиалах үйлчилгээ одоогоор бүртгэгдээгүй',
          children: [
            if (widget.settings.isPublicDemo)
              const Text('Туршилтын үйлчилгээний жагсаалт хоосон байна.')
            else
              const Text(
                'Suvd Dent-ийн LIVE үйлчилгээний жагсаалт хоосон байна. '
                'Эмнэлгийн захирал үйлчилгээний нэр, тайлбар болон '
                'үнийн мэдээллээ баталгаажуулж бүртгэсний дараа '
                'эндээс үйлчилгээ сонгож цаг захиална. '
                'Бүртгэгдээгүй үйлчилгээг захиалах боломжгүй.',
              ),
          ],
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => openEducationalInfo('Шүдний үзлэг'),
          icon: const Icon(Icons.menu_book_outlined),
          label: const Text('Эмчилгээний ерөнхий мэдээлэл унших'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: openHome,
          icon: const Icon(Icons.home_outlined),
          label: const Text('Нүүр хуудас руу буцах'),
        ),
      ],
      for (final s in flow.services)
        ClinicalChoiceCard(
          label: LiveLabels.serviceName(s),
          subtitle: '${clinicPriceLabel(s)}  •  Дэлгэрэнгүй үзэх',
          selected: flow.service?.id == s.id,
          onTap: !flow.busy && !flow.uncertainBooking
              ? () => openServiceInfo(s)
              : null,
          icon: Icons.medical_services_outlined,
        ),
      if (flow.service != null)
        button('Сонгосон үйлчилгээгээр үргэлжлүүлэх', flow.loadDoctors),
      button('Үйлчилгээг шинэчлэх', flow.loadServices, secondary: true),
    ],
  );

  Widget doctors() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (!flow.busy && flow.doctors.isEmpty)
        empty('Энэ үйлчилгээнд эмч олдсонгүй.'),
      if (flow.doctors.isNotEmpty) ...[
        Text(
          'Сонгосон үйлчилгээг үзүүлэх эмчээс нэгийг сонгоно уу.',
          style: TextStyle(color: MidnightColors.mutedOf(context)),
        ),
        const SizedBox(height: 14),
      ],
      LayoutBuilder(
        builder: (context, c) => Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final d in flow.doctors)
              SizedBox(
                width: c.maxWidth >= 600 ? (c.maxWidth - 12) / 2 : c.maxWidth,
                child: choice(
                  LiveLabels.doctorName(d),
                  'Эмч · ${LiveLabels.specialty(d)}\nАжиллаж эхэлсэн он: ${d.practiceStartYear}${LiveLabels.syntheticDoctor(d) ? '\nТуршилтын мэдээлэл' : ''}',
                  flow.doctor?.id == d.id,
                  () => flow.selectDoctor(d),
                ),
              ),
          ],
        ),
      ),
      button(
        'Огноо, цаг сонгох',
        openBookingSlots,
        enabled: flow.doctor != null,
      ),
      button('Эмч нарыг шинэчлэх', flow.loadDoctors, secondary: true),
    ],
  );
  Future<void> openBookingSlots() async {
    if (flow.busy ||
        flow.uncertainBooking ||
        flow.doctor == null ||
        flow.service == null) {
      return;
    }
    flow.openSlots();
    if (flow.availability == null) await flow.loadSlots();
  }

  Future<void> selectBookingDate(DateTime picked) async {
    if (flow.busy ||
        flow.uncertainBooking ||
        flow.step != 6 ||
        flow.session == null ||
        flow.doctor == null ||
        flow.service == null) {
      return;
    }
    final next = calendarDate(picked);
    if (next == flow.date) return;
    flow.changeDate(next);
    await flow.loadSlots();
  }

  Future<void> openBookingDatePicker() async {
    final api = flow.api;
    final session = flow.session;
    final doctor = flow.doctor?.id;
    final service = flow.service?.id;
    final initialDate = flow.date;
    final result = await showMongolianDatePicker(
      context,
      initialDate,
      timeZoneId: flow.availability?.timeZoneId,
    );
    if (!mounted ||
        result == null ||
        flow.api != api ||
        flow.session != session ||
        flow.doctor?.id != doctor ||
        flow.service?.id != service ||
        flow.date != initialDate) {
      return;
    }
    await selectBookingDate(result);
  }

  Widget pageMotion({
    required Widget child,
    int milliseconds = 420,
    double distance = 24,
  }) => navyBlush
      ? NavyBlushEnter(
          milliseconds: milliseconds,
          distance: distance,
          child: child,
        )
      : child;

  Widget slots() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        LiveLabels.date(flow.availability?.date ?? flow.date),
        style: Theme.of(context).textTheme.titleLarge,
      ),
      const SizedBox(height: 8),
      const Text(
        'Өдөр сонгоход боломжит цаг автоматаар шинэчлэгдэнэ. '
        'Эцсийн боломжийг сервер баталгаажуулна.',
      ),
      const SizedBox(height: 16),
      pageMotion(
        milliseconds: 380,
        distance: 10,
        child: ClinicalCalendarPicker(
          currentDay: switch (flow.availability?.timeZoneId) {
            final String zone => LiveLabels.local(DateTime.now(), zone),
            null => DateTime.now(),
          },
          selectedDate: DateTime.parse('${flow.date}T00:00:00Z'),
          enabled: !flow.busy && !flow.uncertainBooking,
          onSelected: selectBookingDate,
        ),
      ),
      const SizedBox(height: 12),
      button(
        'Өөр огноо сонгох',
        openBookingDatePicker,
        enabled: !flow.uncertainBooking && flow.availability != null,
        secondary: true,
      ),
      button(
        'Боломжит цагийг шинэчлэх',
        flow.loadSlots,
        enabled: !flow.uncertainBooking,
      ),
      if (flow.availability != null) ...[
        if (navyBlush)
          Text(
            'Захиалах боломжтой цаг',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        Text(LiveLabels.zone(flow.availability!.timeZoneId)),
        const SizedBox(height: 16),
        if (flow.availability!.slots.isEmpty)
          empty('Энэ өдөр боломжит цаг алга. Өөр огноо сонгоно уу.'),
        LiveSlotChoices(
          page: flow.availability!,
          selected: flow.slot,
          enabled: !flow.busy && !flow.uncertainBooking,
          onSelected: flow.selectSlot,
        ),
        if (flow.slot != null)
          Semantics(
            liveRegion: true,
            child: BookingTimeSummary(
              slot: flow.slot!,
              date: flow.availability!.date,
              timeZoneId: flow.availability!.timeZoneId,
            ),
          ),
      ] else if (!flow.busy && flow.error == null)
        empty('Боломжит цагийг харахын тулд шинэчлэх товчийг дарна уу.'),
      button('Захиалгыг хянах', flow.review, enabled: flow.slot != null),
    ],
  );
  Widget details(Appointment a) {
    String? doctorName, serviceName;
    for (final doctor in flow.doctors) {
      if (doctor.id == a.doctorProfileId) {
        doctorName = LiveLabels.doctorName(doctor);
      }
    }
    for (final service in flow.services) {
      if (service.id == a.serviceId) {
        serviceName = LiveLabels.serviceName(service);
      }
    }
    return AppointmentDetailsCard(
      appointment: a,
      doctorName: doctorName,
      serviceName: serviceName,
    );
  }

  Widget confirmation() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (flow.appointment != null) ...[
        if (widget.settings.usesMidnightUi &&
            flow.appointment!.status == 'Confirmed')
          AppointmentSuccessActions(
            onHome: flow.busy ? null : openHome,
            onAppointments: flow.busy ? null : openHistory,
          )
        else
          Text(
            flow.appointment!.status == 'Confirmed'
                ? 'Захиалга амжилттай үүслээ.'
                : 'Энэ захиалга одоо идэвхгүй байна.',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        details(flow.appointment!),
        button('Төлбөрийн дэлгэрэнгүй', () => openPayment(flow.appointment!)),
        if (!widget.settings.usesMidnightUi ||
            flow.appointment!.status != 'Confirmed') ...[
          button('Миний захиалгуудыг харах', openHistory),
          button('Нүүр хуудас руу буцах', openHome, secondary: true),
        ],
        button('Шинэ захиалга', flow.newBooking, secondary: true),
      ] else if (flow.conflict) ...[
        const Text(
          'Сонгосон цаг боломжгүй болсон. Боломжит цагийг шинэчлээд дахин сонгоно уу.',
        ),
        button('Боломжит цагийг шинэчлэх', flow.loadSlots),
      ] else if (flow.slot != null) ...[
        Text(
          '${flow.service == null ? '' : LiveLabels.serviceName(flow.service!)}\n${flow.doctor == null ? '' : LiveLabels.doctorName(flow.doctor!)}\n${local(flow.slot!.startUtc, flow.availability!.timeZoneId)}',
        ),
        BookingTimeSummary(
          slot: flow.slot!,
          date: flow.availability!.date,
          timeZoneId: flow.availability!.timeZoneId,
        ),
        const Text(
          'Захиалга илгээхэд сервер боломжит цаг болон таны эрхийг дахин шалгана.',
        ),
        if (flow.uncertainBooking)
          const Text(
            'Өмнөх хүсэлтийн үр дүн тодорхойгүй. Ижил хүсэлтээр дахин шалгана уу. Өөр захиалга хийхээс өмнө үр дүнг баталгаажуулна уу.',
          ),
        button(
          flow.uncertainBooking
              ? 'Ижил хүсэлтээр дахин оролдох'
              : 'Захиалга баталгаажуулах',
          flow.book,
        ),
      ],
    ],
  );
  Future<bool> confirmCancellation(
    Appointment value, {
    BuildContext? origin,
  }) async {
    final activeApi = flow.api;
    final activeSession = flow.session;
    final confirmed = await showDialog<bool>(
      context: origin ?? context,
      builder: (context) => AlertDialog(
        title: const Text('Захиалга цуцлах уу?'),
        content: Text(
          '${local(value.startUtc, value.clinicTimeZoneId)}\nЭнэ захиалгыг цуцлахдаа итгэлтэй байна уу?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Буцах'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              'Тийм, цуцлах',
              semanticsLabel: 'Тийм, цуцлах, захиалга №${value.id}',
            ),
          ),
        ],
      ),
    );
    if (!mounted ||
        confirmed != true ||
        flow.api != activeApi ||
        flow.session != activeSession ||
        flow.busy) {
      return false;
    }
    // Bring loading/result feedback into view after confirming a card near the
    // bottom of a long history page.
    if (historyScroll.hasClients) historyScroll.jumpTo(0);
    await flow.cancelAppointment(value);
    return true;
  }

  Future<bool> openReschedule(
    Appointment source, {
    bool resume = false,
    BuildContext? origin,
  }) async {
    if (flow.busy || flow.session == null) return false;
    if (!resume && !flow.beginReschedule(source)) return false;
    final draft = flow.reschedule;
    if (draft == null || draft.source.id != source.id) return false;
    final session = flow.session;
    final navigator = Navigator.of(origin ?? context);
    final originRoute = origin == null ? null : ModalRoute.of(origin);
    void closeRoutesOnSuccess(BuildContext routeContext) {
      Navigator.of(routeContext).pop();
      if (originRoute?.isCurrent == true) navigator.pop();
    }

    final pushed = navigator.push(
      MaterialPageRoute<void>(
        builder: (routeContext) => RescheduleAppointmentScreen(
          flow: flow,
          draft: draft,
          onSuccessHome: !widget.settings.usesMidnightUi
              ? null
              : () {
                  if (!mounted ||
                      !identical(flow.session, session) ||
                      flow.busy ||
                      !routeContext.mounted ||
                      ModalRoute.of(routeContext)?.isCurrent != true) {
                    return;
                  }
                  closeRoutesOnSuccess(routeContext);
                  openHome();
                },
          onSuccessAppointments: !widget.settings.usesMidnightUi
              ? null
              : () {
                  if (!mounted ||
                      !identical(flow.session, session) ||
                      flow.busy ||
                      !routeContext.mounted ||
                      ModalRoute.of(routeContext)?.isCurrent != true) {
                    return;
                  }
                  closeRoutesOnSuccess(routeContext);
                  openHistory();
                },
        ),
      ),
    );
    if (!resume) unawaited(flow.loadRescheduleSlots());
    await pushed;
    return draft.replacement != null;
  }

  void loadHistoryPage(int page) {
    if (reviewBookingId != null) setState(() => reviewBookingId = null);
    // Page controls sit below the list, but loading and errors are above it.
    if (historyScroll.hasClients) historyScroll.jumpTo(0);
    flow.loadAppointments(page);
  }

  void openAppointmentDetail(int appointmentId) {
    if (flow.busy || flow.session == null || !flow.api.authenticated) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AppointmentDetailScreen(
          flow: flow,
          appointmentId: appointmentId,
          onCancel: (value, origin) =>
              confirmCancellation(value, origin: origin),
          onReschedule: (value, origin) =>
              openReschedule(value, origin: origin),
        ),
      ),
    );
  }

  Widget historyAppointment(Appointment value) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        details(value),
        if (widget.settings.usesMidnightUi)
          button(
            'Захиалгын дэлгэрэнгүй харах',
            () => openAppointmentDetail(value.id),
            secondary: true,
          ),
        if (reviewReader case final reader?) ...[
          button(
            'Туршилтын задаргаа харах',
            () => setState(() => reviewBookingId = value.id),
            secondary: true,
          ),
          if (reviewBookingId == value.id)
            PatientInvoiceReviewPanel(
              key: ValueKey(value.id),
              bookingId: value.id,
              reader: reader,
            ),
        ] else
          button(
            'Төлбөр / үнийн мэдээлэл',
            () => openPayment(value),
            secondary: true,
          ),
        if (flow.uncertainCancellations.contains(value.id)) ...[
          const Text('Цуцлалтын үр дүнг шалгана уу.'),
          button('Төлөв шалгах', () => flow.reconcileCancellation(value.id)),
        ],
        if (flow.canReschedule(value))
          button(
            'Захиалгын цаг шилжүүлэх',
            () => openReschedule(value),
            secondary: true,
          ),
        if (flow.canCancel(value))
          button(
            flow.uncertainCancellations.contains(value.id)
                ? 'Цуцлахыг дахин оролдох'
                : 'Захиалга цуцлах',
            () => confirmCancellation(value),
            semanticContext:
                'захиалга №${value.id}, ${local(value.startUtc, value.clinicTimeZoneId)}',
          ),
      ],
    ),
  );
  Widget history() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text('Өмнөх болон удахгүй болох захиалгаа эндээс харна уу.'),
      if (flow.reschedule?.uncertain == true)
        button(
          'Хүлээгдэж буй цаг шилжүүлэлтийг шалгах',
          () => openReschedule(flow.reschedule!.source, resume: true),
        ),
      const SizedBox(height: 16),
      if (flow.history != null) ...[
        Text('Хуудас ${flow.history!.page}'),
        if (flow.history!.items.isEmpty) empty('Энэ хуудсанд захиалга алга.'),
        for (final a in flow.history!.items) historyAppointment(a),
        button(
          'Өмнөх хуудас',
          () => loadHistoryPage(flow.history!.page - 1),
          enabled: flow.history!.page > 1,
        ),
        button(
          'Дараагийн хуудас',
          () => loadHistoryPage(flow.history!.page + 1),
          enabled:
              flow.history!.items.length == flow.history!.pageSize &&
              flow.history!.page < 100000,
        ),
      ],
      button(
        'Хуудсыг шинэчлэх',
        () => loadHistoryPage(flow.history?.page ?? 1),
        secondary: true,
      ),
      button(
        _sections[_sections.length - 2] == _PatientSection.booking
            ? 'Захиалгын алхам руу буцах'
            : 'Өмнөх хэсэг рүү буцах',
        navigateBack,
      ),
    ],
  );
  String get stepHint => const [
    'Үйлчлүүлэх эмнэлгээ сонгоод үргэлжлүүлнэ үү.',
    'Бүртгэлээрээ нэвтрэх эсвэл шинээр бүртгүүлнэ үү.',
    'Нэвтэрсэн бол өөрийн профайлыг авна уу. Шинэ бүртгэлтэй бол кодоо оруулна уу.',
    'Өөрийн мэдээллээ шалгаад үйлчилгээ сонгоно уу.',
    'Авах үйлчилгээгээ сонгоод эмч сонгох товчийг дарна уу.',
    'Эмчээ сонгоод боломжит огноо, цагийг харна уу.',
    'Огноогоо шалгаж, боломжит цагаас сонгоно уу.',
    'Мэдээллээ хянаад захиалгаа баталгаажуулна уу.',
  ][flow.step];

  Appointment? get _knownUpcoming {
    final indexed = <int, Appointment>{};
    final recent = flow.appointment;
    if (recent != null) indexed[recent.id] = recent;
    for (final item in flow.history?.items ?? const <Appointment>[]) {
      indexed[item.id] = item;
    }
    final now = DateTime.now();
    final values =
        indexed.values
            .where(
              (item) =>
                  item.status == 'Confirmed' && item.startUtc.isAfter(now),
            )
            .toList()
          ..sort((a, b) => a.startUtc.compareTo(b.startUtc));
    return values.firstOrNull;
  }

  Widget home() {
    if (navyBlush) {
      final upcoming = _knownUpcoming;
      return NavyBlushDashboard(
        onBook: flow.busy ? null : goToBooking,
        onHistory: flow.busy || flow.session == null ? null : openHistory,
        onServices: flow.busy ? null : goToBooking,
        upcomingTitle: upcoming?.serviceName,
        upcomingWhen: upcoming == null
            ? null
            : local(upcoming.startUtc, upcoming.clinicTimeZoneId),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClinicalPageIntro(
          eyebrow: widget.settings.isPublicDemo
              ? 'Дархан-Уул • SuvdDent'
              : 'Дархан-Уул • Suvd Dent',
          title: 'Сайн байна уу!',
          description: 'Таны инээмсэглэл бидний урам зориг.',
        ),
        if (widget.settings.isAcademic) ...[
          const SizedBox(height: 10),
          const Text(
            'Сургалтын хувилбар',
            style: TextStyle(
              color: AppColors.blue,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
        const SizedBox(height: 25),
        ClinicalHero(onBook: goToBooking, enabled: !flow.busy),
        const SizedBox(height: 26),
        Text('Үйлчилгээнүүд', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 16),
        Row(
          children: [
            ClinicalFeatureTile(
              icon: Icons.medical_services_outlined,
              label: 'Үзлэг',
              onTap: () => openEducationalInfo('Шүдний үзлэг'),
            ),
            const SizedBox(width: 8),
            ClinicalFeatureTile(
              icon: Icons.auto_awesome_outlined,
              label: 'Цэвэрлэгээ',
              onTap: () => openEducationalInfo('Шүдний чулуу цэвэрлэгээ'),
            ),
            const SizedBox(width: 8),
            ClinicalFeatureTile(
              icon: Icons.favorite_border,
              label: 'Эмчилгээ',
              onTap: () => openEducationalInfo('Цоорлын эмчилгээ'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        OutlinedButton.icon(
          onPressed: () => showModalBottomSheet<void>(
            context: context,
            showDragHandle: true,
            isScrollControlled: true,
            backgroundColor: MidnightColors.canvasOf(context),
            builder: (sheetContext) => SafeArea(
              child: FractionallySizedBox(
                heightFactor: 0.8,
                child: ListView(
                  padding: const EdgeInsets.all(22),
                  children: [
                    Text(
                      'Шүдний эмчилгээний мэдээлэл',
                      style: Theme.of(sheetContext).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Доорх нь ерөнхий танилцуулга. Үйлчилгээг захиалах '
                      'боломж эмнэлгийн бодит каталогоос хамаарна.',
                      style: TextStyle(color: AppColors.muted),
                    ),
                    const SizedBox(height: 18),
                    for (final topic in DentalKnowledge.overview)
                      ClinicalChoiceCard(
                        label: topic.name,
                        subtitle: topic.summary,
                        selected: false,
                        onTap: () {
                          Navigator.pop(sheetContext);
                          openEducationalInfo(topic.name);
                        },
                        icon: Icons.book_outlined,
                      ),
                  ],
                ),
              ),
            ),
          ),
          icon: const Icon(Icons.menu_book_outlined),
          label: const Text('Бүх төрлийн эмчилгээний тайлбар'),
        ),
        const SizedBox(height: 26),
        Text(
          'Таны дараагийн цаг',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 16),
        ClinicalInfoPanel(
          title: flow.appointment?.status == 'Confirmed'
              ? 'Таны захиалга баталгаажсан'
              : 'Одоогоор идэвхтэй захиалга харагдахгүй',
          children: [
            Text(
              flow.session == null
                  ? 'Цаг захиалахын тулд эхлээд нэвтэрнэ үү.'
                  : flow.appointment?.status != 'Confirmed'
                  ? 'Миний цаг хэсгээс захиалгаа шалгана уу.'
                  : local(
                      flow.appointment!.startUtc,
                      flow.appointment!.clinicTimeZoneId,
                    ),
              style: const TextStyle(color: AppColors.muted),
            ),
          ],
        ),
        const SizedBox(height: 24),
        Text(
          widget.settings.isSandboxCatalog
              ? 'Үйлчилгээ, эмч, цагийн мэдээлэл нь сургалтын жишээ.'
              : 'Үйлчилгээ, эмч, цагийн мэдээллийг эмнэлгийн LIVE системээс авна.',
          style: const TextStyle(fontSize: 12, color: AppColors.muted),
        ),
      ],
    );
  }

  Widget bookingReview() {
    if (flow.slot == null ||
        flow.service == null ||
        flow.doctor == null ||
        flow.availability == null ||
        flow.appointment != null ||
        flow.conflict) {
      return confirmation();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClinicalInfoPanel(
          title: 'Захиалгын дэлгэрэнгүй',
          children: [
            ClinicalDetail('Үйлчилгээ', LiveLabels.serviceName(flow.service!)),
            const Divider(),
            ClinicalDetail('Эмч', LiveLabels.doctorName(flow.doctor!)),
            const Divider(),
            ClinicalDetail('Өдөр', LiveLabels.date(flow.availability!.date)),
            const Divider(),
            ClinicalDetail(
              'Цаг',
              LiveLabels.time(
                flow.slot!.startUtc,
                flow.availability!.timeZoneId,
              ),
            ),
            const Divider(),
            ClinicalDetail(
              'Эмнэлэг',
              widget.settings.isPublicDemo
                  ? 'Дархан-Уул • SuvdDent'
                  : 'Дархан-Уул • Suvd Dent',
            ),
          ],
        ),
        const SizedBox(height: 20),
        const Card(
          color: AppColors.sky,
          child: Padding(
            padding: EdgeInsets.all(15),
            child: Text(
              'Захиалгын цаг болон таны эрхийг сервер дахин шалгана.',
              style: TextStyle(color: AppColors.blue, fontSize: 12),
            ),
          ),
        ),
        if (widget.settings.isPublicDemo)
          const Text('Үзүүлэнгийн захиалга. Бодит имэйл, SMS илгээхгүй.'),
        if ((widget.settings.isFunctionalLocal ||
                widget.settings.isPublicFunctional) &&
            !flow.uncertainBooking) ...[
          const SizedBox(height: 12),
          const Text(
            'Захиалгын баталгааг имэйлээр авах бол захиалахаасаа өмнө '
            'имэйл мэдэгдлээ зөвшөөрч, тохиргоогоо хадгалаарай.',
          ),
          button(
            'Имэйл мэдэгдэл тохируулах',
            openNotificationSettings,
            secondary: true,
          ),
        ],
        if (flow.uncertainBooking)
          const Text(
            'Өмнөх хүсэлтийн үр дүн тодорхойгүй. Ижил хүсэлтээр дахин шалгана уу.',
          ),
        const SizedBox(height: 18),
        button(
          flow.uncertainBooking
              ? 'Ижил хүсэлтээр дахин оролдох'
              : 'Захиалга баталгаажуулах',
          flow.book,
        ),
      ],
    );
  }

  Widget screen() => switch (flow.step) {
    0 => home(),
    1 => auth(),
    2 => verification(),
    3 => profile(),
    4 => services(),
    5 => doctors(),
    6 => slots(),
    _ => bookingReview(),
  };
  void selectSection(_PatientSection next) {
    if (section == next) return;
    FocusScope.of(context).unfocus();
    setState(() {
      reviewBookingId = null;
      final previous = _sections.indexOf(next);
      if (previous >= 0) {
        _sections.removeRange(previous + 1, _sections.length);
      } else {
        _sections.add(next);
      }
    });
    if (historyScroll.hasClients) historyScroll.jumpTo(0);
  }

  bool get canNavigateBack =>
      !flow.busy && (showMidnightOnboarding || section != _PatientSection.home);

  void openMidnightOnboarding() {
    if (flow.busy ||
        !usesMidnightAuth ||
        section != _PatientSection.home ||
        showMidnightOnboarding) {
      return;
    }
    setState(() => showMidnightOnboarding = true);
  }

  void navigateBack() {
    if (!canNavigateBack) return;
    if (showMidnightOnboarding) {
      setState(() => showMidnightOnboarding = false);
      return;
    }
    if (section == _PatientSection.booking &&
        (reviewingRegistrationEmail ||
            flow.step > 2 ||
            (flow.step == 2 && flow.session == null)) &&
        !flow.uncertainBooking &&
        flow.appointment == null) {
      backFromVerification();
      return;
    }
    if (section == _PatientSection.booking && flow.session == null) {
      openHome();
      if (usesMidnightAuth && !navyBlush) openMidnightOnboarding();
      return;
    }
    selectSection(_sections[_sections.length - 2]);
  }

  void openHome() {
    if (flow.busy) return;
    if (showMidnightOnboarding) {
      setState(() => showMidnightOnboarding = false);
      return;
    }
    if (flow.session == null && section != _PatientSection.home) {
      flow.logout();
      return;
    }
    selectSection(_PatientSection.home);
  }

  void openHistory() {
    if (flow.busy || flow.session == null) return;
    selectSection(_PatientSection.appointments);
    flow.loadAppointments(1);
  }

  void openProfile() {
    if (flow.busy || flow.session == null) return;
    selectSection(_PatientSection.profile);
    flow.loadProfile(advance: false);
  }

  void goToBooking() {
    if (flow.busy) return;
    if (usesMidnightAuth && section == _PatientSection.home) {
      if (!showMidnightOnboarding && !navyBlush) {
        openMidnightOnboarding();
        return;
      }
      setState(() => showMidnightOnboarding = false);
    }
    selectSection(_PatientSection.booking);
    if (flow.session == null) {
      if (flow.step == 0) flow.enterClinic();
    } else if (flow.step < 3) {
      flow.loadProfile();
    } else if (flow.step == 3 && flow.patient != null) {
      flow.loadServices();
    }
    // An existing booking draft, committed result or uncertain request is
    // resumed unchanged. Only the explicit New Booking action clears it.
  }

  Widget pageContent() {
    if (showHistory) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClinicalPageIntro(
            eyebrow: 'Өмнөх болон удахгүй болох захиалгууд',
            title: widget.settings.usesMidnightUi
                ? 'Миний цагууд'
                : 'Миний захиалгууд',
            titleKey: const ValueKey('screen-title'),
          ),
          const SizedBox(height: 25),
          // The history view must report cancellation/loading feedback too.
          // Previously this early-return path skipped the shared booking
          // feedback shown by other steps.
          if (flow.busy) ...[
            const LinearProgressIndicator(semanticsLabel: 'Ачаалж байна'),
            const SizedBox(height: 10),
            const Text('Мэдээллийг ачаалж байна…'),
          ],
          if (flow.error != null)
            Semantics(
              liveRegion: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  flow.error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            ),
          if (flow.notice != null)
            Semantics(liveRegion: true, child: Text(flow.notice!)),
          history(),
        ],
      );
    }
    if (usesMidnightAuth && (section == _PatientSection.home)) {
      if (navyBlush) {
        return NavyBlushWelcome(onContinue: flow.busy ? null : goToBooking);
      }
      return MidnightWelcome(
        onContinue: openMidnightOnboarding,
        enabled: !flow.busy,
      );
    }
    if (section == _PatientSection.home) return home();
    const bookingTitles = {
      4: 'Танд ямар үйлчилгээ хэрэгтэй вэ?',
      5: 'Эмч сонгох',
      6: 'Өдөр, цаг сонгох',
      7: 'Таны захиалгын мэдээлэл',
    };
    const bookingEyebrows = {
      4: 'АЛХАМ 01 / 04    •    Үйлчилгээ',
      5: 'АЛХАМ 02 / 04    •    Эмч',
      6: 'АЛХАМ 03 / 04    •    Боломжит цаг',
      7: 'АЛХАМ 04 / 04    •    Баталгаажуулалт',
    };
    final isBooking = !showProfile && flow.step >= 4;
    final midnight = widget.settings.usesMidnightUi;
    final midnightStep = switch (flow.step) {
      5 => 'АЛХАМ 01 / 03 · ЭМЧ',
      6 => 'АЛХАМ 02 / 03 · ӨДӨР БА ЦАГ',
      7 => 'АЛХАМ 03 / 03 · БАТАЛГААЖУУЛАЛТ',
      _ => 'ҮЙЛЧИЛГЭЭНИЙ КАТАЛОГ',
    };
    final title = reviewingRegistrationEmail
        ? emailReviewTitle
        : flow.step == 2 && flow.session != null
        ? 'Нэвтрэлт амжилттай'
        : titles[flow.step];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (navyBlush &&
            usesMidnightAuth &&
            flow.step == 1 &&
            !reviewingRegistrationEmail)
          NavyBlushAuthHeader(
            title: registering ? 'Бүртгэл үүсгэх' : 'Нэвтрэх',
            body: registering
                ? 'Баталгаажуулах код таны имэйл хаягт ирнэ.'
                : 'Имэйл хаяг эсвэл утасны дугаар, нууц үгээ оруулна уу.',
          )
        else if (usesMidnightAuth && (flow.step == 1 || flow.step == 2))
          MidnightAuthIntro(
            isPublicDemo: widget.settings.isPublicDemo,
            stage: reviewingRegistrationEmail
                ? MidnightAuthStage.emailReview
                : flow.step == 2
                ? MidnightAuthStage.otp
                : registering
                ? MidnightAuthStage.registration
                : MidnightAuthStage.login,
          )
        else
          ClinicalPageIntro(
            eyebrow:
                (isBooking
                    ? (midnight ? midnightStep : bookingEyebrows[flow.step])
                    : null) ??
                (showProfile || flow.step == 3
                    ? 'Миний бүртгэл'
                    : 'Suvd Dent · Бүртгэл'),
            title: showProfile
                ? titles[3]
                : navyBlush && flow.step == 6
                ? 'Цаг захиалах'
                : bookingTitles[flow.step] ?? title,
            titleKey: const ValueKey('screen-title'),
            description: showProfile || isBooking
                ? null
                : reviewingRegistrationEmail
                ? 'Имэйл хаягаа нягталсны дараа код хүсээрэй.'
                : flow.step == 2 && flow.session == null
                ? null
                : stepHint,
            progress: isBooking
                ? midnight
                      ? flow.step >= 5
                            ? (flow.step - 4) / 3
                            : null
                      : (flow.step - 3) / 4
                : null,
          ),
        if (isBooking && (flow.service != null || flow.doctor != null)) ...[
          const SizedBox(height: 18),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (flow.service != null)
                    Text(
                      'Сонгосон үйлчилгээ: ${LiveLabels.serviceName(flow.service!)}',
                    ),
                  if (flow.doctor != null)
                    Text(
                      'Сонгосон эмч: ${LiveLabels.doctorName(flow.doctor!)}',
                    ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 24),
        if (flow.busy) ...[
          const LinearProgressIndicator(semanticsLabel: 'Ачаалж байна'),
          const SizedBox(height: 10),
          const Text('Мэдээллийг ачаалж байна…'),
        ],
        if (flow.error != null)
          Semantics(
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                flow.error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          ),
        if (flow.notice != null)
          Semantics(liveRegion: true, child: Text(flow.notice!)),
        if (showProfile)
          profile()
        else if (flow.step == 1 || (flow.step == 2 && flow.session == null))
          TweenAnimationBuilder<double>(
            key: ValueKey((flow.step, reviewingRegistrationEmail)),
            duration: clinicalMotion(context, 180),
            tween: Tween(begin: .88, end: 1),
            builder: (context, opacity, child) =>
                Opacity(opacity: opacity, child: child),
            child: reviewingRegistrationEmail ? emailReview() : screen(),
          )
        else
          screen(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop:
        section == _PatientSection.home &&
        !showMidnightOnboarding &&
        !flow.busy,
    onPopInvokedWithResult: (didPop, result) {
      if (!didPop) navigateBack();
    },
    child: Scaffold(
      appBar: navyBlush && !canNavigateBack && flow.session == null
          ? null
          : showMidnightOnboarding
          ? AppBar(
              automaticallyImplyLeading: false,
              backgroundColor: MidnightAuthColors.canvas,
              foregroundColor: MidnightAuthColors.ink,
              leading: IconButton(
                key: const ValueKey('back-button'),
                tooltip: 'Буцах',
                onPressed: navigateBack,
                icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
              ),
              title: const Text('Танилцуулга'),
            )
          : ClinicalHeader(
              onBack: canNavigateBack ? navigateBack : null,
              actions: [
                if (flow.session != null)
                  IconButton(
                    tooltip: widget.settings.usesMidnightUi
                        ? 'Мэдэгдэл'
                        : 'Мэдэгдлийн тохиргоо',
                    onPressed: flow.busy
                        ? null
                        : widget.settings.usesMidnightUi
                        ? openAppointmentNotices
                        : openNotificationSettings,
                    icon: const Icon(Icons.notifications_outlined),
                  ),
                if (flow.session != null)
                  IconButton(
                    tooltip: 'Миний захиалгууд',
                    onPressed: flow.busy ? null : openHistory,
                    icon: const Icon(Icons.event_note_outlined),
                  ),
                if (flow.step > 0)
                  IconButton(
                    tooltip: 'Гарах / Эмнэлэг дахин сонгох',
                    onPressed: flow.busy ? null : flow.logout,
                    icon: const Icon(Icons.logout),
                  ),
              ],
            ),
      body: SafeArea(
        child: Column(
          children: [
            if (widget.settings.isPublicDemo) const _PublicDemoBanner(),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: navyBlush && flow.step != 0 ? 630 : 760,
                  ),
                  child: showMidnightOnboarding
                      ? MidnightOnboarding(
                          onStart: goToBooking,
                          enabled: !flow.busy,
                        )
                      : ListView(
                          controller: historyScroll,
                          key: ValueKey((section, flow.step)),
                          padding: EdgeInsets.fromLTRB(
                            navyBlush
                                ? (MediaQuery.sizeOf(context).width < 375
                                      ? 16
                                      : 25)
                                : MediaQuery.sizeOf(context).width < 400
                                ? 16
                                : 24,
                            navyBlush && flow.step == 0 ? 10 : 24,
                            navyBlush
                                ? (MediaQuery.sizeOf(context).width < 375
                                      ? 16
                                      : 25)
                                : MediaQuery.sizeOf(context).width < 400
                                ? 16
                                : 24,
                            30,
                          ),
                          children: [
                            if (widget.settings.usesMidnightUi)
                              TweenAnimationBuilder<double>(
                                duration: clinicalMotion(
                                  context,
                                  MidnightMotion.tab,
                                ),
                                curve: MidnightMotion.curve,
                                tween: Tween(
                                  begin:
                                      clinicalMotion(context) == Duration.zero
                                      ? 1
                                      : .94,
                                  end: 1,
                                ),
                                builder: (context, opacity, child) =>
                                    Opacity(opacity: opacity, child: child),
                                child: pageContent(),
                              )
                            else
                              pageContent(),
                          ],
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar:
          showMidnightOnboarding || (navyBlush && flow.session == null)
          ? null
          : navyBlush
          ? NavyBlushNavigation(
              index: showHistory ? 1 : section.index,
              onHome: flow.busy ? null : openHome,
              onBook: flow.busy ? null : goToBooking,
              onProfile: flow.session == null || flow.busy ? null : openProfile,
            )
          : ClinicalNavigation(
              activeIndex: section.index,
              onHome: flow.busy ? null : openHome,
              onBook: flow.busy ? null : goToBooking,
              onAppointments: flow.session == null || flow.busy
                  ? null
                  : openHistory,
              onProfile: flow.session == null || flow.busy ? null : openProfile,
            ),
    ),
  );
}

class LiveConfigurationError extends StatelessWidget {
  final String message;
  const LiveConfigurationError(this.message, {super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('NEXORA DENTAL · LIVE')),
    body: Center(
      child: Padding(padding: const EdgeInsets.all(24), child: Text(message)),
    ),
  );
}

class _PublicDemoBanner extends StatelessWidget {
  const _PublicDemoBanner();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ColoredBox(
      color: colors.secondaryContainer,
      child: SizedBox(
        width: double.infinity,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text(
            'Үзүүлэн • Зөвхөн жишээ өгөгдөл ашиглана. Бодит мэдээлэл бүү оруул.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(color: colors.onSecondaryContainer),
          ),
        ),
      ),
    );
  }
}
