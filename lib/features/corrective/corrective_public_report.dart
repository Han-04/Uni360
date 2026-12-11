import 'package:flutter/material.dart';

import 'corrective_facility_scanner.dart';
import 'corrective_repository.dart';
import 'incident_report_screen.dart';

class CorrectivePublicReport extends StatefulWidget {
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
  State<CorrectivePublicReport> createState() => _CorrectivePublicReportState();
}

class _CorrectivePublicReportState extends State<CorrectivePublicReport> {
  ({String facilityId, CorrectiveRow location})? _reportingLocation;

  Future<void> _openReport(String facilityId) async {
    final location = await widget.repository.reportingLocation(facilityId);
    if (!mounted) return;
    if (location == null) {
      throw const CorrectiveException(
        'This Reporting QR location is inactive.',
      );
    }
    setState(
      () => _reportingLocation = (facilityId: facilityId, location: location),
    );
  }

  @override
  Widget build(BuildContext context) {
    final report = _reportingLocation;
    if (report == null) {
      return CorrectiveFacilityScanner.publicReport(
        onReportingCode: _openReport,
      );
    }
    return IncidentReportScreen.publicReport(
      widget.repository,
      facilityId: report.facilityId,
      location: report.location,
      darkAppearance: widget.darkAppearance,
      onGuestRegister: widget.onRegister,
    );
  }
}
