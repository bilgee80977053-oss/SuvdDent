import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

import '../live/live_patient_flow.dart';
import '../live/director_catalog_screen.dart';
import '../live/staff_invitation_accept_screen.dart';
import '../live/models.dart';
import 'app_theme.dart';
import 'patient_flow.dart';

class NexoraDentalApp extends StatelessWidget {
  static const _appMode = String.fromEnvironment('NEXORA_APP_MODE');
  final ApiSettings settings;
  const NexoraDentalApp({super.key, this.settings = const ApiSettings()});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: settings.isPublicDemo ? 'SuvdDent' : 'Suvd Dent | NEXORA',
    debugShowCheckedModeBanner: false,
    theme: settings.usesMidnightUi ? MidnightTheme.data : AppTheme.light,
    home: !settings.isLive
        ? kReleaseMode
              ? const LiveConfigurationError(
                  'Suvd Dent-ийн LIVE API хаяг болон эмнэлгийн ID тохируулаагүй байна. '
                  'Release апп DEMO өгөгдөл рүү шилжихгүй.',
                )
              : const PatientFlow()
        : settings.error != null
        ? LiveConfigurationError(settings.error!)
        : !settings.isPublicDemo &&
              Uri.base.queryParameters['staff-invite'] == '1'
        ? StaffInvitationAcceptScreen(settings: settings)
        : !settings.isPublicDemo && _appMode == 'director'
        ? DirectorCatalogScreen(settings: settings)
        : LivePatientFlow(
            settings: settings,
            landOnHomeAfterLogin: settings.usesMidnightUi,
          ),
  );
}
