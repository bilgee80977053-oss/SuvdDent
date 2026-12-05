import 'package:flutter/material.dart';

import 'app_theme.dart';
import 'clinical_widgets.dart';

const navyBlushWelcomeAsset = 'assets/images/v3-suvd-welcome.png';
const navyBlushOfficialAsset = 'assets/images/v3-suvd-official.png';

const _clinicName = 'SUVD DENTAL CLINIC';

TextStyle? _subtle(BuildContext context) =>
    Theme.of(context).textTheme.bodyMedium
        ?.copyWith(color: NavyBlushColors.muted);

class NavyBlushEnter extends StatelessWidget {
  const NavyBlushEnter({
    super.key,
    required this.child,
    this.distance = 24,
    this.milliseconds = 420,
  });

  final Widget child;
  final double distance;
  final int milliseconds;

  @override
  Widget build(BuildContext context) {
    final duration = clinicalMotion(context, milliseconds);
    if (duration == Duration.zero) return child;
    return TweenAnimationBuilder<double>(
      duration: duration,
      curve: Curves.easeOutCubic,
      tween: Tween(begin: 0, end: 1),
      builder: (context, value, content) => Transform.translate(
        offset: Offset(0, (1 - value) * distance),
        child: Opacity(opacity: .82 + .18 * value, child: content),
      ),
      child: child,
    );
  }
}

class NavyBlushWelcome extends StatelessWidget {
  const NavyBlushWelcome({super.key, this.onContinue});
  final VoidCallback? onContinue;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final wide = constraints.maxWidth >= 640;
      final hero = DecoratedBox(
        decoration: BoxDecoration(
          color: NavyBlushColors.hero,
          borderRadius: BorderRadius.circular(28),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(25, 30, 25, 48),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _Brand(),
              const SizedBox(height: 37),
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 316),
                  child: AspectRatio(
                    aspectRatio: 316 / 313,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        FractionallySizedBox(
                          widthFactor: 190 / 316,
                          heightFactor: 250 / 313,
                          child: Image.asset(
                            navyBlushOfficialAsset,
                            fit: BoxFit.contain,
                            excludeFromSemantics: true,
                          ),
                        ),
                        Image.asset(
                          navyBlushWelcomeAsset,
                          fit: BoxFit.cover,
                          semanticLabel: 'SUVD DENTAL CLINIC лого',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      final introduction = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Шүдний эмчид\nцаг захиалах',
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                fontSize: 34,
                height: 1.19,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 17),
          Text(
            'Үзлэгийн цаг захиалах, захиалгаа шалгах, өөрчлөх, цуцлах боломжтой.',
            style: _subtle(context),
          ),
          const SizedBox(height: 31),
          NavyBlushEnter(
            distance: 10,
            child: MidnightPress(
              enabled: onContinue != null,
              child: FilledButton(
                key: const ValueKey('v3-welcome-continue'),
                onPressed: onContinue,
                style: FilledButton.styleFrom(
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 15,
                  ),
                  minimumSize: const Size(48, 58),
                ),
                child: const Text('Үргэлжлүүлэх  →'),
              ),
            ),
          ),
        ],
      );
      return wide
          ? Row(
              children: [
                Expanded(child: hero),
                const SizedBox(width: 28),
                Expanded(child: introduction),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [hero, const SizedBox(height: 18), introduction],
            );
    },
  );
}

class _Brand extends StatelessWidget {
  const _Brand();

  @override
  Widget build(BuildContext context) => const Text(
    _clinicName,
    style: TextStyle(
      color: NavyBlushColors.accent,
      fontSize: 13,
      letterSpacing: .12,
      fontWeight: FontWeight.w700,
    ),
  );
}

class NavyBlushAuthHeader extends StatelessWidget {
  const NavyBlushAuthHeader({
    super.key,
    required this.title,
    required this.body,
  });
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      PositionedDirectional(
        top: 0,
        end: 0,
        child: ExcludeSemantics(
          child: Container(
            width: 108,
            height: 138,
            decoration: BoxDecoration(
              color: NavyBlushColors.elevated,
              borderRadius: BorderRadius.circular(40),
            ),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(2, 37, 12, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _Brand(),
            const SizedBox(height: 24),
            NavyBlushEnter(
              distance: 20,
              milliseconds: 500,
              child: Semantics(
                header: true,
                child: Text(
                  title,
                  key: const ValueKey('screen-title'),
                  style: Theme.of(context).textTheme.headlineMedium
                      ?.copyWith(fontSize: 36, fontWeight: FontWeight.w700),
                ),
              ),
            ),
            const SizedBox(height: 44),
            Text(body, style: _subtle(context)),
          ],
        ),
      ),
    ],
  );
}

class NavyBlushDashboard extends StatelessWidget {
  const NavyBlushDashboard({
    super.key,
    required this.onBook,
    required this.onHistory,
    required this.onServices,
    this.upcomingTitle,
    this.upcomingWhen,
  });

  final VoidCallback? onBook;
  final VoidCallback? onHistory;
  final VoidCallback? onServices;
  final String? upcomingTitle;
  final String? upcomingWhen;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const _Brand(),
      const SizedBox(height: 13),
      NavyBlushEnter(
        distance: 19,
        child: Semantics(
          header: true,
          child: Text(
            'Сайн байна уу!',
            key: const ValueKey('v3-dashboard'),
            style: Theme.of(context).textTheme.headlineMedium
                ?.copyWith(fontSize: 31),
          ),
        ),
      ),
      const SizedBox(height: 5),
      Text('Захиалсан цаг, үйлчилгээний мэдээлэл', style: _subtle(context)),
      const SizedBox(height: 31),
      NavyBlushEnter(
        distance: 32,
        milliseconds: 500,
        child: Material(
          color: NavyBlushColors.action,
          borderRadius: BorderRadius.circular(27),
          child: MidnightPress(
            enabled: onHistory != null,
            child: InkWell(
              onTap: onHistory,
              borderRadius: BorderRadius.circular(27),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'ИРЭХ ҮЗЛЭГ',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          ),
                        ),
                        Container(
                          width: 49,
                          height: 49,
                          decoration: BoxDecoration(
                            color: NavyBlushColors.accent,
                            borderRadius: BorderRadius.circular(15),
                          ),
                          child: const Icon(
                            Icons.event_outlined,
                            color: NavyBlushColors.canvas,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      upcomingTitle ?? 'Таны дараагийн үзлэг',
                      style: Theme.of(context).textTheme.titleLarge
                          ?.copyWith(fontSize: 23),
                    ),
                    const SizedBox(height: 9),
                    Text(
                      upcomingWhen ?? 'Захиалсан цагаа «Миний захиалга» хэсгээс шалгана уу.',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 27),
      Text(
        'Үйлчилгээ, цаг захиалга',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: 10),
      LayoutBuilder(
        builder: (context, constraints) {
          final booking = _BentoAction(
            title: 'Цаг авах',
            large: true,
            action: onBook,
          );
          final options = [
            _BentoAction(title: 'Миний захиалга', action: onHistory),
            _BentoAction(title: 'Үйлчилгээ', action: onServices),
          ];
          if (constraints.maxWidth < 265 ||
              MediaQuery.textScalerOf(context).scale(14) > 22) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                booking,
                const SizedBox(height: 9),
                options.first,
                const SizedBox(height: 9),
                options.last,
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: booking),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  children: [
                    options.first,
                    const SizedBox(height: 11),
                    options.last,
                  ],
                ),
              ),
            ],
          );
        },
      ),
      const SizedBox(height: 14),
      const Card(
        child: Padding(
          padding: EdgeInsets.all(17),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'ЦАГ ЗАХИАЛАХ',
                style: TextStyle(
                  fontSize: 12,
                  color: NavyBlushColors.accent,
                  fontWeight: FontWeight.w700,
                ),
              ),
              SizedBox(height: 6),
              Text('Эмчийн сул цагаас сонгоно уу.'),
            ],
          ),
        ),
      ),
    ],
  );
}

class _BentoAction extends StatelessWidget {
  const _BentoAction({required this.title, this.action, this.large = false});
  final String title;
  final VoidCallback? action;
  final bool large;

  @override
  Widget build(BuildContext context) => NavyBlushEnter(
    distance: large ? 26 : 20,
    milliseconds: large ? 520 : 550,
    child: Material(
      color: large ? NavyBlushColors.elevated : NavyBlushColors.surface,
      borderRadius: BorderRadius.circular(21),
      child: MidnightPress(
        enabled: action != null,
        child: InkWell(
          onTap: action,
          borderRadius: BorderRadius.circular(21),
          child: Container(
            constraints: BoxConstraints(minHeight: large ? 171 : 80),
            padding: const EdgeInsets.all(14),
            child: large
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.north_east_rounded,
                        color: NavyBlushColors.accent,
                      ),
                      const SizedBox(height: 57),
                      Text(
                        title,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ],
                  )
                : Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Icon(Icons.north_east_rounded, size: 14),
                    ],
                  ),
          ),
        ),
      ),
    ),
  );
}

class NavyBlushProfileCard extends StatelessWidget {
  const NavyBlushProfileCard({
    super.key,
    required this.fullName,
    required this.phone,
  });
  final String fullName;
  final String phone;

  @override
  Widget build(BuildContext context) => NavyBlushEnter(
    distance: 30,
    milliseconds: 550,
    child: Card(
      color: NavyBlushColors.elevated,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 22, 18, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const CircleAvatar(
                  radius: 34,
                  backgroundColor: NavyBlushColors.accent,
                  foregroundColor: NavyBlushColors.canvas,
                  child: Icon(Icons.person_outline_rounded, size: 34),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        fullName,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 4),
                      Text('Бүртгэлийн мэдээлэл', style: _subtle(context)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            Text(phone, style: _subtle(context)),
          ],
        ),
      ),
    ),
  );
}

class NavyBlushProfileAction extends StatelessWidget {
  const NavyBlushProfileAction({super.key, required this.label, this.onTap});
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 9),
    child: NavyBlushEnter(
      distance: 14,
      child: Material(
        color: NavyBlushColors.surface,
        borderRadius: BorderRadius.circular(16),
        child: MidnightPress(
          enabled: onTap != null,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(16),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 17),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Icon(
                    Icons.north_east_rounded,
                    size: 15,
                    color: NavyBlushColors.accent,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class NavyBlushNavigation extends StatelessWidget {
  const NavyBlushNavigation({
    super.key,
    required this.index,
    this.onHome,
    this.onBook,
    this.onProfile,
  });
  final int index;
  final VoidCallback? onHome;
  final VoidCallback? onBook;
  final VoidCallback? onProfile;

  @override
  Widget build(BuildContext context) {
    final items = [
      ('Нүүр', 0, onHome),
      ('Цаг авах', 1, onBook),
      ('Миний', 3, onProfile),
    ];
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(20, 4, 20, 10),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 500),
          child: Material(
            color: NavyBlushColors.surface,
            borderRadius: BorderRadius.circular(24),
            child: Row(
              children: [
                for (final (label, id, action) in items)
                  Expanded(
                    child: Semantics(
                      selected: id == index,
                      label: id == 3 ? 'Миний мэдээлэл' : null,
                      child: TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: id == index
                              ? NavyBlushColors.accent
                              : NavyBlushColors.muted,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 3,
                            vertical: 15,
                          ),
                        ),
                        onPressed: action,
                        child: Text(
                          label,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: id == index
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
