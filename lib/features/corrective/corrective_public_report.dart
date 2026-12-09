import 'package:flutter/material.dart';

import 'corrective_repository.dart';
import 'incident_report_screen.dart';

class CorrectivePublicReport extends StatelessWidget {
  const CorrectivePublicReport({
    super.key,
    required this.repository,
    required this.onRegister,
    this.darkAppearance,
  });

  final CorrectiveRepository repository;
  final ValueChanged<String> onRegister;
  final ValueNotifier<bool>? darkAppearance;

  @override
  Widget build(BuildContext context) => IncidentReportScreen(
    repository,
    darkAppearance: darkAppearance,
    onGuestRegister: onRegister,
  );
}
