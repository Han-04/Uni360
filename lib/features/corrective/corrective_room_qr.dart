import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/widgets/facility_qr_painter.dart';
import 'corrective_pdf_download_stub.dart'
    if (dart.library.js_interop) 'corrective_pdf_download_web.dart';

Future<void> downloadFacilityCheckInQr({
  required String facilityId,
  required String facilityPath,
  required String code,
}) async {
  const navy = PdfColor.fromInt(0xFF0F172A);
  const indigo = PdfColor.fromInt(0xFF4F46E5);
  const softIndigo = PdfColor.fromInt(0xFFEEF2FF);
  final pdf = pw.Document(title: 'Uni360 Facility Check-In — $facilityPath');
  pdf.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a5,
      margin: const pw.EdgeInsets.all(24),
      build: (_) => pw.Container(
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: navy, width: 1.5),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Container(
              color: navy,
              padding: const pw.EdgeInsets.fromLTRB(22, 18, 22, 18),
              child: pw.Row(
                children: [
                  pw.Container(width: 6, height: 26, color: indigo),
                  pw.SizedBox(width: 12),
                  pw.Text(
                    'Uni360',
                    style: pw.TextStyle(
                      color: PdfColors.white,
                      fontSize: 24,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
            pw.Container(
              color: softIndigo,
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 20,
                vertical: 16,
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'Facility check-in',
                    style: pw.TextStyle(
                      color: indigo,
                      fontSize: 13,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.SizedBox(height: 5),
                  pw.Text(
                    facilityPath,
                    maxLines: 3,
                    style: pw.TextStyle(
                      color: navy,
                      fontSize: 18,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
            pw.Expanded(
              child: pw.Center(
                child: pw.Padding(
                  padding: const pw.EdgeInsets.all(24),
                  child: pw.BarcodeWidget(
                    barcode: pw.Barcode.qrCode(),
                    data: code,
                    width: 208,
                    height: 208,
                    color: PdfColors.black,
                  ),
                ),
              ),
            ),
            pw.Container(
              padding: const pw.EdgeInsets.fromLTRB(22, 15, 22, 19),
              decoration: const pw.BoxDecoration(
                border: pw.Border(top: pw.BorderSide(color: indigo, width: 2)),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'Scan with the Uni360 worker app',
                    style: pw.TextStyle(
                      color: navy,
                      fontSize: 14,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.SizedBox(height: 5),
                  pw.Text(
                    'Open your assigned incident and tap Scan facility QR and check in.',
                    style: const pw.TextStyle(color: navy, fontSize: 11),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
  final label = facilityPath.toLowerCase().replaceAll(
    RegExp(r'[^a-z0-9]+'),
    '-',
  );
  final suffix = facilityId.split('-').first;
  downloadCorrectivePdf('uni360-$label-$suffix-check-in.pdf', await pdf.save());
}

void showCorrectiveRoomQr(
  BuildContext context, {
  required String roomId,
  required String roomPath,
}) {
  final configured = Uri.tryParse(
    const String.fromEnvironment('UNI360_PUBLIC_REPORT_URL'),
  );
  final base =
      configured != null &&
          (configured.scheme == 'https' || configured.scheme == 'http') &&
          configured.host.isNotEmpty
      ? configured
      : Uri.base;
  final link = Uri(
    scheme: base.scheme,
    host: base.host,
    port: base.hasPort ? base.port : null,
    path: base.path,
    queryParameters: {'reportFacility': roomId},
  ).toString();
  showDialog<void>(
    context: context,
    builder: (_) => _FacilityQrDialog(roomId, roomPath, link, reporting: true),
  );
}

void showFacilityWorkQr(
  BuildContext context, {
  required String facilityId,
  required String facilityPath,
  required String code,
}) => showDialog<void>(
  context: context,
  builder: (_) => _FacilityQrDialog(facilityId, facilityPath, code),
);

class _FacilityQrDialog extends StatefulWidget {
  const _FacilityQrDialog(
    this.roomId,
    this.roomPath,
    this.link, {
    this.reporting = false,
  });
  final String roomId, roomPath, link;
  final bool reporting;

  @override
  State<_FacilityQrDialog> createState() => _FacilityQrDialogState();
}

class _FacilityQrDialogState extends State<_FacilityQrDialog> {
  bool _exporting = false;
  String? _message;

  Future<void> _copy() async {
    try {
      await Clipboard.setData(ClipboardData(text: widget.link));
      if (mounted) setState(() => _message = 'Reporting link copied.');
    } on PlatformException {
      if (mounted) {
        setState(() => _message = 'Select the link to copy it manually.');
      }
    }
  }

  Future<void> _download() async {
    setState(() => _exporting = true);
    try {
      final pdf = pw.Document();
      pdf.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a5,
          build: (_) => pw.Column(
            mainAxisAlignment: pw.MainAxisAlignment.center,
            children: [
              pw.Text(
                widget.reporting
                    ? 'Report a campus fault'
                    : 'Uni360 work verification',
                style: pw.TextStyle(fontSize: 22),
              ),
              pw.SizedBox(height: 12),
              pw.Text(widget.roomPath, textAlign: pw.TextAlign.center),
              pw.SizedBox(height: 20),
              pw.Padding(
                padding: const pw.EdgeInsets.all(16),
                child: pw.BarcodeWidget(
                  barcode: pw.Barcode.qrCode(),
                  data: widget.link,
                  width: 180,
                  height: 180,
                ),
              ),
              pw.Text(
                widget.reporting
                    ? 'Scan with your phone camera to open the report form.'
                    : 'Open your Uni360 work order and tap Scan facility QR.',
              ),
            ],
          ),
        ),
      );
      final bytes = await pdf.save();
      if (mounted) {
        final type = widget.reporting ? 'room' : 'facility-work';
        downloadCorrectivePdf('uni360-$type-${widget.roomId}-qr.pdf', bytes);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _message = 'Could not download the QR. Try again.');
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLocalhost =
        widget.reporting &&
        const {
          'localhost',
          '127.0.0.1',
          '::1',
          '',
        }.contains(Uri.parse(widget.link).host);
    final accent = widget.reporting
        ? const Color(0xFF059669)
        : const Color(0xFF4F46E5);
    final accentSoft = widget.reporting
        ? const Color(0xFFECFDF5)
        : const Color(0xFFEEF2FF);
    final accentBorder = widget.reporting
        ? const Color(0xFFA7F3D0)
        : const Color(0xFFC7D2FE);

    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: accentSoft,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: accentBorder),
                    ),
                    child: Icon(
                      widget.reporting
                          ? Icons.qr_code_rounded
                          : Icons.qr_code_2_rounded,
                      color: accent,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.reporting
                              ? 'Room reporting QR'
                              : 'Facility work QR',
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          widget.reporting
                              ? 'Scan with any phone camera to submit a fault report.'
                              : 'Scan from a Uni360 work order to verify this location.',
                          style: const TextStyle(
                            fontSize: 13,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              // Location path chip
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.place_outlined, size: 16, color: accent),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        widget.roomPath,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              // QR Frame
              Center(
                child: Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x0D0F172A),
                        blurRadius: 16,
                        offset: Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Semantics(
                    label: 'QR code for ${widget.roomPath}',
                    image: true,
                    child: CustomPaint(
                      size: const Size.square(200),
                      painter: FacilityQrPainter(widget.link),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              if (widget.reporting)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: SelectableText(
                    widget.link,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFF334155),
                    ),
                  ),
                )
              else
                const Text(
                  'Workers scan this code inside their assigned work order.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
                ),
              if (isLocalhost) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: const Color(0xFFFDE68A)),
                  ),
                  child: const Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        size: 17,
                        color: Color(0xFFD97706),
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Use the deployed Uni360 address before printing QR codes for phones.',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF92400E),
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (_message case final message?) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: message.startsWith('Could not')
                        ? const Color(0xFFFEF2F2)
                        : const Color(0xFFECFDF5),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: message.startsWith('Could not')
                          ? const Color(0xFFFECACA)
                          : const Color(0xFFA7F3D0),
                    ),
                  ),
                  child: Text(
                    message,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: message.startsWith('Could not')
                          ? const Color(0xFFB91C1C)
                          : const Color(0xFF047857),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 22),
              // Actions
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.end,
                children: [
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF64748B),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text(
                      'Close',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                  if (widget.reporting)
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF334155),
                        side: const BorderSide(color: Color(0xFFCBD5E1)),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: _copy,
                      icon: const Icon(Icons.copy_rounded, size: 17),
                      label: const Text(
                        'Copy link',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                  if (kIsWeb)
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF4F46E5),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 13,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: _exporting ? null : _download,
                      icon: _exporting
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.download_rounded, size: 18),
                      label: Text(
                        _exporting ? 'Preparing PDF…' : 'Download QR',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
