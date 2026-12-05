import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/widgets/facility_qr_painter.dart';
import 'corrective_pdf_download_stub.dart'
    if (dart.library.js_interop) 'corrective_pdf_download_web.dart';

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
    builder: (_) => _RoomQrDialog(roomId, roomPath, link),
  );
}

class _RoomQrDialog extends StatefulWidget {
  const _RoomQrDialog(this.roomId, this.roomPath, this.link);
  final String roomId, roomPath, link;

  @override
  State<_RoomQrDialog> createState() => _RoomQrDialogState();
}

class _RoomQrDialogState extends State<_RoomQrDialog> {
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
                'Report a campus fault',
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
              pw.Text('Scan with your phone camera to open the report form.'),
            ],
          ),
        ),
      );
      final bytes = await pdf.save();
      if (mounted) {
        downloadCorrectivePdf('uni360-room-${widget.roomId}-qr.pdf', bytes);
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
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Room reporting QR'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(widget.roomPath, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          Semantics(
            label: 'Reporting QR for ${widget.roomPath}',
            image: true,
            child: CustomPaint(
              size: const Size.square(192),
              painter: FacilityQrPainter(widget.link),
            ),
          ),
          const SizedBox(height: 12),
          SelectableText(widget.link),
          if (const {
            'localhost',
            '127.0.0.1',
            '::1',
            '',
          }.contains(Uri.parse(widget.link).host)) ...[
            const SizedBox(height: 12),
            const Text(
              'Use the deployed Uni360 address before printing QR codes for phones.',
            ),
          ],
          if (_message case final message?) Text(message),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Close'),
      ),
      OutlinedButton.icon(
        onPressed: _copy,
        icon: const Icon(Icons.copy_outlined),
        label: const Text('Copy link'),
      ),
      if (kIsWeb)
        FilledButton.icon(
          onPressed: _exporting ? null : _download,
          icon: const Icon(Icons.download_outlined),
          label: const Text('Download QR'),
        ),
    ],
  );
}
