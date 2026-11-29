import 'package:flutter/material.dart';

import 'clinical_widgets.dart' show clinicalMotion;

const midnightToothAsset = 'assets/images/midnight-tooth.webp';

abstract final class MidnightAuthColors {
  static const canvas = Color(0xFF060B16);
  static const surface = Color(0xFF0B1426);
  static const field = Color(0xFF14233C);
  static const action = Color(0xFF287BFF);
  static const ice = Color(0xFF67C7FF);
  static const ink = Color(0xFFF5F8FF);
  static const muted = Color(0xFF94A3B8);
  static const border = Color(0xFF293D58);
}

InputDecoration midnightAuthDecoration(String label) {
  OutlineInputBorder border(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: BorderSide(color: color, width: width),
      );
  return InputDecoration(
    labelText: label,
    labelStyle: const TextStyle(color: MidnightAuthColors.muted),
    floatingLabelStyle: const TextStyle(color: MidnightAuthColors.ice),
    fillColor: MidnightAuthColors.field,
    filled: true,
    enabledBorder: border(MidnightAuthColors.border),
    border: border(MidnightAuthColors.border),
    disabledBorder: border(MidnightAuthColors.border),
    focusedBorder: border(MidnightAuthColors.ice, 1.5),
  );
}

enum MidnightAuthStage { login, registration, emailReview, otp }

/// The page content never owns auth state or credentials. The live flow sends
/// all commands and retains focus, form values, recovery, and navigation.
class MidnightAuthIntro extends StatelessWidget {
  final MidnightAuthStage stage;

  const MidnightAuthIntro({super.key, required this.stage});

  @override
  Widget build(BuildContext context) {
    final (title, subtitle, section, icon) = switch (stage) {
      MidnightAuthStage.login => (
        'Эргээд тавтай морил',
        'Цагийн захиалга, мэдээллээ нэг дороос хараарай.',
        'ХУВИЙН БҮРТГЭЛ',
        Icons.shield_outlined,
      ),
      MidnightAuthStage.registration => (
        'Бүртгэл үүсгэх',
        'Кодыг таны имэйл хаяг руу илгээнэ.',
        '01 / БҮРТГЭЛИЙН МЭДЭЭЛЭЛ',
        Icons.mail_outline_rounded,
      ),
      MidnightAuthStage.emailReview => (
        'Имэйл хаягаа баталгаажуулна уу',
        'Имэйл хаягаа нягталсны дараа код хүсээрэй.',
        '02 / ИМЭЙЛ БАТАЛГААЖУУЛАХ',
        Icons.mark_email_read_outlined,
      ),
      MidnightAuthStage.otp => (
        'Зургаан оронтой код',
        'Имэйлээр ирсэн кодоо оруулна уу.',
        '02 / ИМЭЙЛ БАТАЛГААЖУУЛАХ',
        Icons.lock_outline_rounded,
      ),
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            key: const ValueKey('screen-title'),
            style: _heading(context),
          ),
        ),
        const SizedBox(height: 7),
        Text(subtitle, style: const TextStyle(color: MidnightAuthColors.muted)),
        const SizedBox(height: 20),
        _AuthRule(icon: icon, label: section),
      ],
    );
  }
}

class _AuthRule extends StatelessWidget {
  final IconData icon;
  final String label;
  const _AuthRule({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        ExcludeSemantics(
          child: Icon(icon, size: 14, color: MidnightAuthColors.ice),
        ),
        const SizedBox(width: 7),
        Expanded(
          flex: 2,
          child: Text(
            label,
            style: const TextStyle(
              color: MidnightAuthColors.ice,
              letterSpacing: 1.15,
              fontWeight: FontWeight.w700,
              fontSize: 11,
              height: 1.4,
            ),
          ),
        ),
        const SizedBox(width: 8),
        const Expanded(
          child: Divider(height: 1, color: MidnightAuthColors.border),
        ),
      ],
    );
  }
}

TextStyle _heading(BuildContext context) =>
    (Theme.of(context).textTheme.headlineMedium ?? const TextStyle()).copyWith(
      color: MidnightAuthColors.ink,
      fontWeight: FontWeight.w700,
      fontSize: 29,
      height: 1.13,
    );

/// An entry screen inside the existing scroll container. It never claims
/// login or booking; the next step still uses the original auth controller.
class MidnightWelcome extends StatelessWidget {
  final VoidCallback onContinue;
  final bool enabled;
  const MidnightWelcome({
    super.key,
    required this.onContinue,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final wide = constraints.maxWidth >= 560;
      final intro = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _BrandLabel(),
          const SizedBox(height: 21),
          Semantics(
            header: true,
            child: Text(
              'SuvdDent',
              style: _heading(context).copyWith(fontSize: 37),
            ),
          ),
          const SizedBox(height: 5),
          const Text(
            'Шүдний тусламж, таны гарт.',
            style: TextStyle(color: MidnightAuthColors.muted, fontSize: 16),
          ),
        ],
      );
      final details = [
        const Text(
          'Таны шүдний эрүүл мэнд',
          style: TextStyle(
            color: MidnightAuthColors.ink,
            fontWeight: FontWeight.w700,
            fontSize: 19,
          ),
        ),
        const SizedBox(height: 7),
        const Text(
          'Цаг захиалга · Үйлчилгээ · Мэдээлэл',
          style: TextStyle(color: MidnightAuthColors.muted),
        ),
        const SizedBox(height: 22),
        MidnightPressFeedback(
          enabled: enabled,
          child: FilledButton(
            key: const ValueKey('midnight-welcome-continue'),
            style: FilledButton.styleFrom(
              backgroundColor: MidnightAuthColors.action,
              foregroundColor: MidnightAuthColors.canvas,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              minimumSize: const Size(48, 52),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(13),
              ),
            ),
            onPressed: enabled ? onContinue : null,
            child: const Text(
              'Үргэлжлүүлэх',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ];
      final introduction = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [intro, const SizedBox(height: 24), ...details],
      );
      if (wide) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(child: introduction),
            const SizedBox(width: 26),
            const Expanded(child: _ToothArtwork()),
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          intro,
          const SizedBox(height: 18),
          const _ToothArtwork(),
          const SizedBox(height: 22),
          ...details,
        ],
      );
    },
  );
}

class _BrandLabel extends StatelessWidget {
  const _BrandLabel();

  @override
  Widget build(BuildContext context) => const Wrap(
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 9,
    runSpacing: 7,
    children: [
      DecoratedBox(
        decoration: BoxDecoration(
          color: MidnightAuthColors.field,
          borderRadius: BorderRadius.all(Radius.circular(9)),
        ),
        child: Padding(
          padding: EdgeInsets.all(8),
          child: ExcludeSemantics(
            child: Icon(
              Icons.medical_services_outlined,
              size: 18,
              color: MidnightAuthColors.ice,
            ),
          ),
        ),
      ),
      Text(
        'SUVDDENT / ДАРХАН',
        style: TextStyle(
          color: MidnightAuthColors.ink,
          fontWeight: FontWeight.w700,
          fontSize: 12,
          letterSpacing: 1.1,
        ),
      ),
    ],
  );
}

/// Functional Midnight introduction. The scrollable content and pinned action
/// remain independently reachable in short viewports or at large text sizes.
class MidnightOnboarding extends StatelessWidget {
  final VoidCallback onStart;
  final bool enabled;

  const MidnightOnboarding({
    super.key,
    required this.onStart,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final gutter = MediaQuery.sizeOf(context).width < 400 ? 20.0 : 24.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            padding: EdgeInsets.fromLTRB(gutter, 14, gutter, 18),
            children: [
              Semantics(
                header: true,
                child: Text('Цаг захиалах амархан', style: _heading(context)),
              ),
              const SizedBox(height: 8),
              const Text(
                'Үйлчилгээгээ сонгоод өөрт таарах цагтаа үзүүлээрэй.',
                style: TextStyle(color: MidnightAuthColors.muted),
              ),
              const SizedBox(height: 22),
              Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: 480),
                  child: _ToothArtwork(aspectRatio: 342 / 217, showBrand: true),
                ),
              ),
              const SizedBox(height: 26),
              const DecoratedBox(
                decoration: BoxDecoration(
                  color: Color(0xFF132A49),
                  borderRadius: BorderRadius.all(Radius.circular(12)),
                ),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 14, vertical: 17),
                  child: Text(
                    'Үйлчилгээ · Эмч · Цаг',
                    style: TextStyle(
                      color: MidnightAuthColors.ice,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 22),
          child: MidnightPressFeedback(
            enabled: enabled,
            child: FilledButton(
              key: const ValueKey('midnight-onboarding-start'),
              style: FilledButton.styleFrom(
                backgroundColor: MidnightAuthColors.action,
                foregroundColor: MidnightAuthColors.canvas,
                minimumSize: const Size(48, 52),
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
              ),
              onPressed: enabled ? onStart : null,
              child: const Text('Эхлэх'),
            ),
          ),
        ),
      ],
    );
  }
}

class _ToothArtwork extends StatelessWidget {
  const _ToothArtwork({this.aspectRatio = 1.14, this.showBrand = false});
  final double aspectRatio;
  final bool showBrand;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(19),
    child: DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        border: Border.all(color: MidnightAuthColors.border),
        borderRadius: BorderRadius.circular(19),
      ),
      child: AspectRatio(
        aspectRatio: aspectRatio,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.asset(
              midnightToothAsset,
              fit: BoxFit.cover,
              excludeFromSemantics: true,
              filterQuality: FilterQuality.medium,
            ),
            if (showBrand)
              const Positioned(
                left: 18,
                right: 12,
                bottom: 12,
                child: Text(
                  'SUVDDENT / ДАРХАН',
                  style: TextStyle(
                    color: MidnightAuthColors.ice,
                    fontSize: 11,
                    letterSpacing: 1.6,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Keeps the underlying Material button, its keyboard behavior and semantics.
/// A pointer cancel (scroll or gesture takeover) does not leave a pressed state.
class MidnightPressFeedback extends StatefulWidget {
  final Widget child;
  final bool enabled;
  const MidnightPressFeedback({
    super.key,
    required this.child,
    this.enabled = true,
  });

  @override
  State<MidnightPressFeedback> createState() => _MidnightPressFeedbackState();
}

class _MidnightPressFeedbackState extends State<MidnightPressFeedback> {
  final Set<int> _pointers = {};

  @override
  void didUpdateWidget(covariant MidnightPressFeedback oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled) _pointers.clear();
  }

  void _release(PointerEvent event) {
    if (_pointers.remove(event.pointer)) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final duration = clinicalMotion(context, 130);
    if (duration == Duration.zero) return widget.child;
    return Listener(
      onPointerDown: (event) {
        if (widget.enabled && _pointers.add(event.pointer)) setState(() {});
      },
      onPointerUp: _release,
      onPointerCancel: _release,
      child: AnimatedScale(
        scale: _pointers.isNotEmpty && widget.enabled ? .984 : 1,
        duration: duration,
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}
