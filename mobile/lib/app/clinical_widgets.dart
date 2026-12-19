import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'app_theme.dart';
import 'midnight_motion.dart';

Duration clinicalMotion(
  BuildContext context, [
  int milliseconds = MidnightMotion.selection,
]) => MidnightMotion.duration(context, milliseconds);

class _ClinicMark extends StatelessWidget {
  const _ClinicMark();

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.navy, AppColors.blue],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(12),
      ),
      child: const Icon(
        Icons.medical_services_outlined,
        color: Colors.white,
        size: 21,
      ),
    ),
  );
}

/// Presentation-only widgets matching the Nexora Dental Figma Clinical Premium
/// screens. Data, identity and booking transitions remain with the controllers.
class ClinicalHeader extends StatelessWidget implements PreferredSizeWidget {
  const ClinicalHeader({super.key, this.onBack, this.actions = const []});

  final VoidCallback? onBack;
  final List<Widget> actions;

  @override
  Size get preferredSize => const Size.fromHeight(76);

  @override
  Widget build(BuildContext context) => AppBar(
    toolbarHeight: 76,
    elevation: 0,
    backgroundColor: MidnightColors.canvasOf(context),
    leading: onBack == null
        ? const Center(child: _ClinicMark())
        : IconButton(
            key: const ValueKey('back-button'),
            tooltip: 'Буцах',
            onPressed: onBack,
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
          ),
    titleSpacing: 0,
    title: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          MidnightColors.active(context) ? 'SuvdDent' : 'Suvd Dent',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: MidnightColors.textOf(context),
            fontSize: 19,
            fontWeight: FontWeight.w800,
          ),
        ),
        Text(
          'Дархан-Уул · Төв салбар',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: MidnightColors.mutedOf(context),
            fontSize: 10,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    ),
    actions: actions,
  );
}

class ClinicalPageIntro extends StatelessWidget {
  const ClinicalPageIntro({
    super.key,
    required this.eyebrow,
    required this.title,
    this.description,
    this.progress,
    this.titleKey,
  });

  final String eyebrow;
  final String title;
  final String? description;
  final double? progress;
  final Key? titleKey;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: MidnightColors.selectedOf(context),
          borderRadius: BorderRadius.circular(50),
        ),
        child: Text(
          eyebrow,
          style: TextStyle(
            color: MidnightColors.accentOf(context),
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      const SizedBox(height: 12),
      Semantics(
        header: true,
        child: Text(
          title,
          key: titleKey,
          style:
              MediaQuery.sizeOf(context).width < 390 &&
                  MediaQuery.textScalerOf(context).scale(27) > 42
              ? Theme.of(context).textTheme.headlineMedium
                    ?.copyWith(fontSize: 20)
              : Theme.of(context).textTheme.headlineMedium,
        ),
      ),
      if (description != null) ...[
        const SizedBox(height: 12),
        Text(
          description!,
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: MidnightColors.mutedOf(context)),
        ),
      ],
      if (progress != null) ...[
        const SizedBox(height: 18),
        TweenAnimationBuilder<double>(
          tween: Tween(end: progress!.clamp(0.0, 1.0).toDouble()),
          duration: clinicalMotion(context, 220),
          builder: (context, value, child) => ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: value,
              semanticsLabel: 'Захиалгын явц',
              minHeight: 5,
              backgroundColor: MidnightColors.lineOf(context),
            ),
          ),
        ),
      ],
    ],
  );
}

class ClinicalHero extends StatelessWidget {
  const ClinicalHero({super.key, required this.onBook, this.enabled = true});
  final VoidCallback onBook;
  final bool enabled;

  @override
  Widget build(BuildContext context) => MidnightColors.active(context)
      ? _MidnightBookingHero(onBook: onBook, enabled: enabled)
      : ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [AppColors.heroDark, AppColors.heroBlue],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Stack(
              children: [
                const Positioned(
                  top: -60,
                  right: -46,
                  child: IgnorePointer(
                    child: ExcludeSemantics(
                      child: Icon(
                        Icons.blur_circular_rounded,
                        size: 245,
                        color: Color(0x245FE0F8),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.calendar_month_outlined,
                        color: AppColors.heroLight,
                        size: 25,
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Шүдний үзлэгт\nцаг захиалах',
                        style: TextStyle(
                          fontSize: 27,
                          height: 1.13,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'Үйлчилгээ, эмч, өөрт тохирох цагаа сонгоорой.',
                        style: TextStyle(
                          color: AppColors.heroLight,
                          fontSize: 14,
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: 18),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: enabled ? onBook : null,
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: AppColors.navy,
                            minimumSize: const Size(0, 48),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(13),
                            ),
                          ),
                          label: const Text('Цаг сонгох'),
                          icon: const Icon(
                            Icons.arrow_forward_rounded,
                            size: 19,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
}

class ClinicalFeatureTile extends StatelessWidget {
  const ClinicalFeatureTile({
    super.key,
    required this.icon,
    required this.label,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(15),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 6),
          child: Column(
            children: [
              Icon(icon, color: MidnightColors.accentOf(context), size: 26),
              const SizedBox(height: 12),
              Text(
                label,
                maxLines: 2,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  color: MidnightColors.textOf(context),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class ClinicalChoiceCard extends StatelessWidget {
  const ClinicalChoiceCard({
    super.key,
    required this.label,
    required this.subtitle,
    required this.selected,
    required this.onTap,
    this.leadingText,
    this.icon,
  });

  final String label;
  final String subtitle;
  final bool selected;
  final VoidCallback? onTap;
  final String? leadingText;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected
            ? MidnightColors.selectedOf(context)
            : MidnightColors.surfaceOf(context),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: selected
                ? MidnightColors.accentOf(context)
                : MidnightColors.lineOf(context),
            width: selected ? 1.5 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: MidnightPress(
          enabled: onTap != null,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Container(
                    width: 50,
                    height: 55,
                    decoration: BoxDecoration(
                      color: selected
                          ? MidnightColors.selectedOf(context)
                          : MidnightColors.panelOf(context),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Center(
                      child: icon == null
                          ? Text(
                              leadingText ?? '',
                              style: TextStyle(
                                color: MidnightColors.accentOf(context),
                                fontWeight: FontWeight.w800,
                                fontSize: 18,
                              ),
                            )
                          : Icon(icon, color: MidnightColors.accentOf(context)),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          style: TextStyle(
                            color: MidnightColors.textOf(context),
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 7),
                        Text(
                          subtitle,
                          style: TextStyle(
                            color: MidnightColors.mutedOf(context),
                            fontSize: 12,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: 22,
                    child: AnimatedSwitcher(
                      duration: clinicalMotion(
                        context,
                        MidnightMotion.selection,
                      ),
                      child: Icon(
                        selected
                            ? Icons.check_circle_rounded
                            : Icons.chevron_right,
                        key: ValueKey(selected),
                        color: MidnightColors.accentOf(context),
                        size: 22,
                      ),
                    ),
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

/// A two-week date grid based on today's device calendar. Server-side
/// availability still validates the clinic's timezone and allowable horizon.
class ClinicalCalendarPicker extends StatelessWidget {
  const ClinicalCalendarPicker({
    super.key,
    required this.currentDay,
    required this.selectedDate,
    required this.onSelected,
    this.enabled = true,
  });

  final DateTime currentDay;
  final DateTime selectedDate;
  final ValueChanged<DateTime> onSelected;
  final bool enabled;

  static const _weekdays = ['Да', 'Мя', 'Лх', 'Пү', 'Ба', 'Бя', 'Ня'];

  @override
  Widget build(BuildContext context) {
    // Calendar fields only. Device DST must not shift adjacent grid cells.
    final today = DateTime.utc(currentDay.year, currentDay.month, currentDay.day);
    final monday = today.subtract(Duration(days: today.weekday - 1));
    final last = today.add(const Duration(days: 30));
    final selected = DateTime.utc(
      selectedDate.year,
      selectedDate.month,
      selectedDate.day,
    );
    return Card(
      child: Padding(
        padding: EdgeInsets.all(NavyBlushColors.active(context) ? 8 : 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${selected.year} оны ${selected.month}-р сар',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 18),
            LayoutBuilder(
              builder: (context, constraints) {
                const spacing = 5.0;
                final midnight = MidnightColors.active(context);
                final dayWidth = NavyBlushColors.active(context) ? 40 : 48;
                final columns = midnight
                    ? ((constraints.maxWidth + spacing) / (dayWidth + spacing))
                          .floor()
                          .clamp(1, 7)
                    : 7;
                final compact = columns < 7;
                final scaledLine = MediaQuery.textScalerOf(context).scale(14);
                return Column(
                  children: [
                    if (!compact) ...[
                      Row(
                        children: [
                          for (final label in _weekdays)
                            Expanded(
                              child: Center(
                                child: Text(
                                  label,
                                  style: TextStyle(
                                    color: MidnightColors.mutedOf(context),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                    ],
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: 14,
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        mainAxisSpacing: 8,
                        crossAxisSpacing: spacing,
                        mainAxisExtent: midnight
                            ? (compact ? scaledLine * 2.2 + 8 : scaledLine + 8)
                                  .clamp(48.0, double.infinity)
                            : null,
                      ),
                      itemBuilder: (context, index) {
                        final date = monday.add(Duration(days: index));
                        final selectable =
                            enabled &&
                            !date.isBefore(today) &&
                            !date.isAfter(last);
                        final isSelected = date == selected;
                        final color = isSelected
                            ? MidnightColors.onSolidOf(context)
                            : selectable
                            ? MidnightColors.textOf(context)
                            : MidnightColors.mutedOf(context);
                        return Semantics(
                          selected: isSelected,
                          enabled: selectable,
                          label:
                              '${date.year} оны ${date.month}-р сарын ${date.day}',
                          child: Material(
                            color: isSelected
                                ? MidnightColors.solidOf(context)
                                : NavyBlushColors.active(context)
                                ? NavyBlushColors.elevated
                                : MidnightColors.panelOf(context),
                            borderRadius: BorderRadius.circular(11),
                            child: MidnightPress(
                              enabled: selectable,
                              child: InkWell(
                                onTap: selectable
                                    ? () => onSelected(date)
                                    : null,
                                borderRadius: BorderRadius.circular(11),
                                child: Center(
                                  child: ExcludeSemantics(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (compact)
                                          Text(
                                            _weekdays[index % 7],
                                            style: TextStyle(
                                              color: color,
                                              fontSize: 11,
                                            ),
                                          ),
                                        Text(
                                          '${date.day}',
                                          style: TextStyle(
                                            color: color,
                                            fontSize: midnight ? 14 : null,
                                            fontWeight: isSelected
                                                ? FontWeight.w800
                                                : FontWeight.w500,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class ClinicalInfoPanel extends StatelessWidget {
  const ClinicalInfoPanel({
    super.key,
    required this.title,
    required this.children,
  });
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 18),
          ...children,
        ],
      ),
    ),
  );
}

class ClinicalDetail extends StatelessWidget {
  const ClinicalDetail(this.label, this.value, {super.key});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final keyText = Text(
      label,
      style: TextStyle(color: MidnightColors.mutedOf(context), fontSize: 13),
    );
    final valueText = Text(
      value,
      style: TextStyle(
        color: MidnightColors.textOf(context),
        fontSize: 14,
        fontWeight: FontWeight.w700,
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final enlarged = MediaQuery.textScalerOf(context).scale(14) >= 23;
          if (constraints.maxWidth < 270 || enlarged) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [keyText, const SizedBox(height: 4), valueText],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 112, child: keyText),
              Expanded(child: valueText),
            ],
          );
        },
      ),
    );
  }
}

class ClinicalNavigation extends StatelessWidget {
  const ClinicalNavigation({
    super.key,
    required this.activeIndex,
    this.onHome,
    this.onBook,
    this.onAppointments,
    this.onProfile,
  });

  final int activeIndex;
  final VoidCallback? onHome;
  final VoidCallback? onBook;
  final VoidCallback? onAppointments;
  final VoidCallback? onProfile;

  @override
  Widget build(BuildContext context) {
    final midnight = MidnightColors.active(context);
    final items = [
      (Icons.home_outlined, 'Нүүр', onHome, 'Нүүр'),
      (
        midnight
            ? Icons.medical_services_outlined
            : Icons.calendar_month_outlined,
        midnight ? 'Үйлчилгээ' : 'Захиалга',
        onBook,
        midnight ? 'Үйлчилгээ' : 'Цаг',
      ),
      (
        midnight ? Icons.calendar_month_outlined : Icons.favorite_outline,
        midnight ? 'Миний цагууд' : 'Миний цаг',
        onAppointments,
        'Цагууд',
      ),
      (
        Icons.person_outline_rounded,
        midnight ? 'Миний мэдээлэл' : 'Профайл',
        onProfile,
        'Мэдээлэл',
      ),
    ];
    final compactLabels =
        MediaQuery.sizeOf(context).width < 430 &&
        MediaQuery.textScalerOf(context).scale(11) >= 18;
    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          color: MidnightColors.panelOf(context),
          border: Border(
            top: BorderSide(color: MidnightColors.lineOf(context)),
          ),
        ),
        child: Row(
          children: [
            for (var i = 0; i < items.length; i++)
              Expanded(
                child: Semantics(
                  selected: activeIndex == i,
                  button: true,
                  enabled: items[i].$3 != null,
                  child: Material(
                    color: MidnightColors.panelOf(context),
                    child: InkWell(
                      onTap: items[i].$3,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: 8,
                          horizontal: 2,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AnimatedContainer(
                              duration: clinicalMotion(
                                context,
                                MidnightMotion.tab,
                              ),
                              curve: MidnightMotion.curve,
                              padding: const EdgeInsets.symmetric(
                                vertical: 4,
                                horizontal: 12,
                              ),
                              decoration: BoxDecoration(
                                color: activeIndex == i
                                    ? MidnightColors.selectedOf(context)
                                    : MidnightColors.panelOf(context),
                                borderRadius: BorderRadius.circular(24),
                              ),
                              child: Icon(
                                items[i].$1,
                                size: 23,
                                color: activeIndex == i
                                    ? MidnightColors.accentOf(context)
                                    : MidnightColors.mutedOf(context),
                              ),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              compactLabels ? items[i].$4 : items[i].$2,
                              semanticsLabel: compactLabels
                                  ? items[i].$2
                                  : null,
                              textAlign: TextAlign.center,
                              maxLines: midnight ? 2 : 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: midnight ? 10 : 11,
                                fontWeight: activeIndex == i
                                    ? FontWeight.w800
                                    : FontWeight.w500,
                                color: activeIndex == i
                                    ? MidnightColors.textOf(context)
                                    : MidnightColors.mutedOf(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Visual press feedback only: the caller's real InkWell/button owns focus,
/// semantics and its single action. A pointer cancel restores the resting state.
class MidnightPress extends StatefulWidget {
  const MidnightPress({
    super.key,
    required this.child,
    this.enabled = true,
    this.onlyMidnight = true,
  });

  final Widget child;
  final bool enabled, onlyMidnight;

  @override
  State<MidnightPress> createState() => _MidnightPressState();
}

class _MidnightPressState extends State<MidnightPress> {
  final Set<int> _pressed = {};

  @override
  void didUpdateWidget(covariant MidnightPress oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled) _pressed.clear();
  }

  void _release(PointerEvent event) {
    if (_pressed.remove(event.pointer)) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if ((widget.onlyMidnight && !MidnightColors.active(context)) ||
        clinicalMotion(context) == Duration.zero) {
      _pressed.clear();
      return widget.child;
    }
    return Listener(
      onPointerDown: (event) {
        if (widget.enabled &&
            clinicalMotion(context) != Duration.zero &&
            event.buttons & kPrimaryButton != 0 &&
            _pressed.add(event.pointer)) {
          setState(() {});
        }
      },
      onPointerUp: _release,
      onPointerCancel: _release,
      child: AnimatedScale(
        scale: _pressed.isNotEmpty && clinicalMotion(context) != Duration.zero
            ? .98
            : 1,
        duration: clinicalMotion(
          context,
          _pressed.isNotEmpty ? MidnightMotion.press : MidnightMotion.release,
        ),
        curve: MidnightMotion.curve,
        child: widget.child,
      ),
    );
  }
}

class _MidnightBookingHero extends StatelessWidget {
  const _MidnightBookingHero({required this.onBook, required this.enabled});

  final VoidCallback onBook;
  final bool enabled;

  @override
  Widget build(BuildContext context) => MidnightPress(
    enabled: enabled,
    child: Material(
      color: MidnightColors.panel,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: const BorderSide(color: MidnightColors.line),
      ),
      child: InkWell(
        onTap: enabled ? onBook : null,
        child: LayoutBuilder(
          builder: (context, box) {
            final artWidth = MediaQuery.textScalerOf(context).scale(22) > 31
                ? 0.0
                : (box.maxWidth * .43).clamp(0.0, 230.0);
            return ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 160),
              child: Stack(
                children: [
                  if (artWidth > 0)
                    Positioned(
                      right: 0,
                      top: 0,
                      bottom: 0,
                      width: artWidth,
                      child: ExcludeSemantics(
                        child: Image.asset(
                          'assets/images/midnight-tooth.webp',
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        ),
                      ),
                    ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(17, 18, artWidth + 12, 16),
                    child: const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'ЦАГИЙН ЗАХИАЛГА',
                          style: TextStyle(
                            fontSize: 10,
                            letterSpacing: 1.15,
                            fontWeight: FontWeight.w700,
                            color: MidnightColors.ice,
                          ),
                        ),
                        SizedBox(height: 12),
                        Text(
                          'Үзлэгийн цаг захиалах',
                          style: TextStyle(
                            fontSize: 23,
                            height: 1.12,
                            fontWeight: FontWeight.w800,
                            color: MidnightColors.text,
                          ),
                        ),
                        SizedBox(height: 12),
                        Icon(
                          Icons.arrow_forward_rounded,
                          color: MidnightColors.ice,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    ),
  );
}
