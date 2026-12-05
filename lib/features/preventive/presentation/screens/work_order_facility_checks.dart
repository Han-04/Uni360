import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/theme/neomorphic_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../../../corrective/corrective_facility_scanner.dart';
import '../../data/assigned_work_repository.dart';

class WorkOrderFacilityChecks extends StatefulWidget {
  const WorkOrderFacilityChecks({
    super.key,
    required this.order,
    required this.actions,
    required this.palette,
    required this.canScan,
    required this.checks,
    required this.onRetry,
    required this.onScanned,
    this.openScanner,
  });

  final AssignedWork order;
  final AssignedWorkActions actions;
  final NeomorphicPalette palette;
  final bool canScan;
  final AsyncSnapshot<List<FacilityCheck>> checks;
  final VoidCallback onRetry;
  final ValueChanged<List<FacilityCheck>> onScanned;
  final Future<String?> Function(BuildContext)? openScanner;

  @override
  State<WorkOrderFacilityChecks> createState() =>
      _WorkOrderFacilityChecksState();
}

class _WorkOrderFacilityChecksState extends State<WorkOrderFacilityChecks> {
  bool _scanning = false;
  String? _error;

  Future<void> _scan() async {
    if (_scanning || !widget.canScan) return;
    setState(() {
      _scanning = true;
      _error = null;
    });
    try {
      final code =
          await (widget.openScanner?.call(context) ??
              Navigator.of(context).push<String>(
                MaterialPageRoute(
                  builder: (_) => const CorrectiveFacilityScanner(),
                ),
              ));
      if (!mounted || code == null) return;
      final checks = await widget.actions.scanFacility(widget.order.id, code);
      if (mounted) widget.onScanned(checks);
    } on PostgrestException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not verify the QR. Try again.');
      }
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = widget.checks;
    final checks = snapshot.data ?? const [];
    if (snapshot.hasData && checks.isEmpty) return const SizedBox.shrink();
    final missing = checks.any((check) => check.scannedAt == null);
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: NeomorphicPanel(
        palette: widget.palette,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.order.requiresPatrolRoute
                  ? 'Patrol checkpoints'
                  : 'Facility verification',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (snapshot.connectionState != ConnectionState.done)
              const LinearProgressIndicator()
            else if (snapshot.hasError)
              TextButton(
                onPressed: widget.onRetry,
                child: const Text('Retry loading facility checks'),
              )
            else ...[
              for (final check in checks)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    check.scannedAt == null
                        ? Icons.qr_code_2
                        : Icons.check_circle_outline,
                  ),
                  title: Text(
                    widget.order.requiresPatrolRoute
                        ? '${check.position}. ${check.path}'
                        : check.path,
                  ),
                  subtitle: Text(
                    check.scannedAt == null
                        ? 'Awaiting scan'
                        : '${dateLabel(malaysiaTime(check.scannedAt!))} · ${timeLabel(malaysiaTime(check.scannedAt!))} Malaysia time',
                  ),
                ),
              if (missing &&
                  widget.order.displayStatus == AssignedWorkStatus.inProgress)
                OutlinedButton.icon(
                  onPressed: widget.canScan && !_scanning ? _scan : null,
                  icon: const Icon(Icons.qr_code_scanner),
                  label: Text(_scanning ? 'Verifying…' : 'Scan facility QR'),
                ),
              if (_error case final error?)
                Text(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
