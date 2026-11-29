import 'package:flutter/material.dart';

import '../app/clinical_widgets.dart';
import '../app/midnight_motion.dart';

/// Render only following a server-verified Confirmed appointment response.
class AppointmentSuccessActions extends StatelessWidget {
  const AppointmentSuccessActions({
    super.key,
    required this.onHome,
    required this.onAppointments,
  });

  final VoidCallback? onHome;
  final VoidCallback? onAppointments;

  @override
  Widget build(BuildContext context) {
    final duration = clinicalMotion(context, MidnightMotion.success);
    return TweenAnimationBuilder<double>(
      duration: duration,
      tween: Tween(begin: duration == Duration.zero ? 1 : .86, end: 1),
      curve: MidnightMotion.curve,
      builder: (context, opacity, child) =>
          Opacity(opacity: opacity, child: child),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            liveRegion: true,
            child: Text(
              'Таны захиалга баталгаажлаа!',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          ),
          const SizedBox(height: 8),
          const Text('Та нүүр хэсэг рүү буцах уу?'),
          const SizedBox(height: 16),
          MidnightPress(
            enabled: onHome != null,
            child: FilledButton(
              onPressed: onHome,
              child: const Text('Нүүр хэсэг рүү буцах'),
            ),
          ),
          const SizedBox(height: 8),
          MidnightPress(
            enabled: onAppointments != null,
            child: OutlinedButton(
              onPressed: onAppointments,
              child: const Text('Миний цагуудыг харах'),
            ),
          ),
        ],
      ),
    );
  }
}
