import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

import '../live/live_patient_flow.dart';
import '../live/director_catalog_screen.dart';
import '../live/doctor_self_screen.dart';
import '../live/staff_invitation_accept_screen.dart';
import '../live/models.dart';
import 'app_theme.dart';
import 'patient_flow.dart';

class NexoraDentalApp extends StatelessWidget {
  static const _appMode = String.fromEnvironment('NEXORA_APP_MODE');
  final ApiSettings settings;
  final bool useNavyBlush;
  const NexoraDentalApp({
    super.key,
    this.settings = const ApiSettings(),
    this.useNavyBlush = false,
  });

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: settings.isPublicPwa ? 'SuvdDent' : 'Suvd Dent | NEXORA',
    debugShowCheckedModeBanner: false,
    theme: useNavyBlush
        ? MidnightTheme.navyBlush
        : settings.usesMidnightUi
        ? MidnightTheme.data
        : AppTheme.light,
    home: !settings.isLive
        ? kReleaseMode
              ? const LiveConfigurationError(
                  'Suvd Dent-ийн LIVE API хаяг болон эмнэлгийн ID тохируулаагүй байна. '
                  'Release апп DEMO өгөгдөл рүү шилжихгүй.',
                )
              : const PatientFlow()
        : settings.error != null
        ? LiveConfigurationError(settings.error!)
        : !settings.isPublicPwa &&
              Uri.base.queryParameters['staff-invite'] == '1'
        ? StaffInvitationAcceptScreen(settings: settings)
        : !settings.isPublicPwa && _appMode == 'director'
        ? DirectorCatalogScreen(settings: settings)
        : !settings.isPublicPwa &&
              !settings.isAcademic &&
              !settings.isFunctionalLocal &&
              _appMode == 'doctor'
        ? DoctorSelfScreen(key: ValueKey((settings.baseUrl, settings.clinicId)), settings: settings)
        : LivePatientFlow(
            settings: settings,
            landOnHomeAfterLogin: settings.usesMidnightUi,
          ),
  );
}
