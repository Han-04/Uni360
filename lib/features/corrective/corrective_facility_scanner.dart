import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/widgets/curved_back_button.dart';
import 'corrective_repository.dart';
import 'corrective_widgets.dart';

class CorrectiveFacilityScanner extends StatefulWidget {
  const CorrectiveFacilityScanner({super.key, this.showScanWindow = false})
    : onReportingCode = null;

  const CorrectiveFacilityScanner.publicReport({
    super.key,
    required Future<void> Function(String facilityId) this.onReportingCode,
  }) : showScanWindow = true;

  final bool showScanWindow;
  final Future<void> Function(String facilityId)? onReportingCode;

  @override
  State<CorrectiveFacilityScanner> createState() =>
      _CorrectiveFacilityScannerState();
}

class _CorrectiveFacilityScannerState extends State<CorrectiveFacilityScanner> {
  final _scanner = MobileScannerController(formats: [BarcodeFormat.qrCode]);
  bool _finished = false;
  bool _checking = false;
  String? _lastFacility, _error;

  void _detect(BarcodeCapture capture) {
    if (_finished || _checking) return;
    final codes = capture.barcodes
        .map((barcode) => barcode.rawValue)
        .nonNulls
        .where((value) => value.isNotEmpty);
    if (codes.isEmpty) return;

    if (widget.onReportingCode == null) {
      _finished = true;
      Navigator.of(context).pop(codes.first);
      return;
    }

    final facility = codes.map(reportingQrFacility).nonNulls.firstOrNull;
    if (facility == null) {
      const message =
          'This QR code is unverified. Scan the Reporting QR displayed at the facility.';
      if (_error == message) return;
      setState(() {
        _lastFacility = null;
        _error = message;
      });
    } else if (facility != _lastFacility) {
      unawaited(_checkReportingCode(facility));
    }
  }

  Future<void> _checkReportingCode(String facility) async {
    if (_checking || _finished) return;
    setState(() {
      _lastFacility = facility;
      _checking = true;
      _error = null;
    });
    try {
      await widget.onReportingCode!(facility);
      _finished = true;
    } on Exception catch (error) {
      if (mounted) {
        setState(() {
          _checking = false;
          _error = correctiveError(error);
        });
      }
    }
  }

  @override
  void dispose() {
    unawaited(_scanner.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reporting = widget.onReportingCode != null;
    final lastFacility = _lastFacility;
    return Scaffold(
      appBar: AppBar(
        leading: CurvedBackButton.forRoute(context),
        title: Text(reporting ? 'Public incident report' : 'Scan facility QR'),
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          final side = math.min(280.0, math.min(size.width, size.height) * .68);
          final window = widget.showScanWindow
              ? Rect.fromCenter(
                  center: size.center(Offset.zero),
                  width: side,
                  height: side,
                )
              : null;
          return Stack(
            fit: StackFit.expand,
            children: [
              MobileScanner(
                controller: _scanner,
                scanWindow: window,
                onDetect: _detect,
                errorBuilder: (_, error) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      error.errorCode == MobileScannerErrorCode.permissionDenied
                          ? (reporting
                                ? 'Allow camera access to scan the Reporting QR.'
                                : 'Allow camera access in device settings to scan the facility QR.')
                          : 'The QR scanner could not start. Go back and try again.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ),
              if (window != null)
                IgnorePointer(
                  child: ScanWindowOverlay(
                    controller: _scanner,
                    scanWindow: window,
                    borderRadius: BorderRadius.circular(20),
                    borderWidth: 3,
                  ),
                ),
              Align(
                alignment: Alignment.bottomCenter,
                child: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Semantics(
                      liveRegion: reporting,
                      child: CorrectiveMessage(
                        _error ??
                            (reporting
                                ? (_checking
                                      ? 'Checking the Reporting QR…'
                                      : 'Center the Reporting QR in the box.')
                                : 'Point the camera at the Uni360 QR code displayed at this facility.'),
                        icon: _error == null
                            ? Icons.qr_code
                            : Icons.warning_amber_rounded,
                        onRetry: _error == null || lastFacility == null
                            ? null
                            : () => _checkReportingCode(lastFacility),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
