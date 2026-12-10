import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/theme/neomorphic_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../../../corrective/corrective_facility_scanner.dart';
import '../../data/assigned_work_repository.dart';
import '../../data/campus_position.dart';
import '../widgets/tarumt_patrol_map.dart';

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
    this.readPosition = readCampusPosition,
  });

  final AssignedWork order;
  final AssignedWorkActions actions;
  final NeomorphicPalette palette;
  final bool canScan;
  final AsyncSnapshot<List<FacilityCheck>> checks;
  final VoidCallback onRetry;
  final ValueChanged<List<FacilityCheck>> onScanned;
  final Future<String?> Function(BuildContext)? openScanner;
  final Future<CampusPosition> Function() readPosition;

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
      final position = await widget.readPosition();
      if (!mounted) return;
      final checks = await widget.actions.scanFacility(
        widget.order.id,
        code,
        position,
      );
      if (mounted) widget.onScanned(checks);
    } on PostgrestException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on FormatException catch (error) {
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
    final palette = widget.palette;
    final dark = palette.dark;
    final innerBg = dark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.white.withValues(alpha: 0.56);
    final innerBorder = dark
        ? Colors.white.withValues(alpha: 0.1)
        : Colors.white.withValues(alpha: 0.85);
    final accent = palette.link;
    final emerald = dark ? const Color(0xFF34D399) : const Color(0xFF059669);
    final amber = dark ? const Color(0xFFFCD34D) : const Color(0xFFB45309);

    final scannedCount = checks.where((c) => c.scannedAt != null).length;
    final missing = checks.any((check) => check.scannedAt == null);
    final allVerified = checks.isNotEmpty && !missing;
    final scanEnabled =
        widget.order.displayStatus == AssignedWorkStatus.inProgress &&
        widget.canScan &&
        !_scanning;

    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: NeomorphicPanel(
        palette: palette,
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Card Header
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: (allVerified ? emerald : accent).withValues(
                      alpha: dark ? 0.2 : 0.12,
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    allVerified
                        ? Icons.verified_rounded
                        : Icons.qr_code_scanner_rounded,
                    size: 20,
                    color: allVerified ? emerald : accent,
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Text(
                    widget.order.requiresPatrolRoute
                        ? 'Patrol checkpoints'
                        : 'Facility verification',
                    style: TextStyle(
                      color: palette.ink,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.2,
                    ),
                  ),
                ),
                if (snapshot.connectionState == ConnectionState.done &&
                    !snapshot.hasError &&
                    checks.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: (allVerified ? emerald : amber).withValues(
                        alpha: dark ? 0.2 : 0.14,
                      ),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      allVerified
                          ? 'Verified'
                          : (checks.length == 1
                                ? 'Pending'
                                : '$scannedCount/${checks.length} scanned'),
                      style: TextStyle(
                        color: allVerified ? emerald : amber,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),

            if (snapshot.connectionState != ConnectionState.done)
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(color: accent),
              )
            else if (snapshot.hasError)
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: innerBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: innerBorder),
                ),
                child: Column(
                  children: [
                    Text(
                      'Could not load facility verification details.',
                      style: TextStyle(color: palette.muted, fontSize: 13),
                    ),
                    const SizedBox(height: 8),
                    FilledButton.tonalIcon(
                      onPressed: widget.onRetry,
                      icon: const Icon(Icons.refresh_rounded, size: 17),
                      label: const Text('Retry loading facility checks'),
                    ),
                  ],
                ),
              )
            else ...[
              for (var i = 0; i < checks.length; i++) ...[
                if (i > 0) const SizedBox(height: 8),
                _facilityCheckTile(
                  checks[i],
                  palette: palette,
                  innerBg: innerBg,
                  innerBorder: innerBorder,
                  accent: accent,
                  emerald: emerald,
                ),
              ],
              if (missing &&
                  (widget.order.displayStatus ==
                          AssignedWorkStatus.inProgress ||
                      widget.order.displayStatus ==
                          AssignedWorkStatus.assigned)) ...[
                const SizedBox(height: 12),
                SizedBox(
                  height: 46,
                  child: FilledButton.tonalIcon(
                    onPressed: scanEnabled ? _scan : null,
                    style: FilledButton.styleFrom(
                      backgroundColor: accent.withValues(
                        alpha: dark ? 0.24 : 0.14,
                      ),
                      foregroundColor: accent,
                      disabledBackgroundColor: innerBg,
                      disabledForegroundColor: palette.muted.withValues(
                        alpha: 0.6,
                      ),
                      side: BorderSide(
                        color: scanEnabled
                            ? accent.withValues(alpha: 0.38)
                            : innerBorder,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    icon: _scanning
                        ? SizedBox(
                            width: 17,
                            height: 17,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: accent,
                            ),
                          )
                        : const Icon(Icons.qr_code_scanner_rounded, size: 19),
                    label: Text(_scanning ? 'Verifying…' : 'Scan facility QR'),
                  ),
                ),
                if (widget.order.displayStatus == AssignedWorkStatus.assigned)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: innerBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: innerBorder),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.info_outline_rounded,
                            size: 16,
                            color: palette.muted,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              widget.order.requiresPatrolRoute
                                  ? 'Tap Start patrol below to enable the in-app QR scanner.'
                                  : 'Tap Start task below to enable the in-app QR scanner.',
                              style: TextStyle(
                                color: palette.muted,
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
              if (_error case final error?) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: dark
                        ? const Color(0x33EF4444)
                        : const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: const Color(0xFFEF4444).withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.error_outline_rounded,
                        size: 17,
                        color: Color(0xFFEF4444),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          error,
                          style: TextStyle(
                            color: dark
                                ? const Color(0xFFFCA5A5)
                                : const Color(0xFFB91C1C),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _facilityCheckTile(
    FacilityCheck check, {
    required NeomorphicPalette palette,
    required Color innerBg,
    required Color innerBorder,
    required Color accent,
    required Color emerald,
  }) {
    final scanned = check.scannedAt != null;
    final dark = palette.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        color: scanned
            ? emerald.withValues(alpha: dark ? 0.14 : 0.08)
            : innerBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: scanned
              ? emerald.withValues(alpha: dark ? 0.38 : 0.28)
              : innerBorder,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: (scanned ? emerald : accent).withValues(
                alpha: dark ? 0.2 : 0.12,
              ),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              scanned ? Icons.check_circle_rounded : Icons.qr_code_2_rounded,
              size: 19,
              color: scanned ? emerald : accent,
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.order.requiresPatrolRoute
                      ? '${check.position}. ${check.path}'
                      : check.path,
                  style: TextStyle(
                    color: palette.ink,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  scanned
                      ? '${dateLabel(malaysiaTime(check.scannedAt!))} · ${timeLabel(malaysiaTime(check.scannedAt!))}'
                      : 'Awaiting scan',
                  style: TextStyle(
                    color: scanned ? emerald : palette.muted,
                    fontSize: 12,
                    fontWeight: scanned ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class WorkOrderPatrolCheckpointsPanel extends StatefulWidget {
  const WorkOrderPatrolCheckpointsPanel({
    super.key,
    required this.order,
    required this.palette,
    required this.canScan,
    this.actions,
    this.onFacilityScanned,
    this.onCheckpointsLoaded,
    this.openScanner,
    this.readPosition = readCampusPosition,
  });

  final AssignedWork order;
  final NeomorphicPalette palette;
  final bool canScan;
  final AssignedWorkActions? actions;
  final ValueChanged<List<FacilityCheck>>? onFacilityScanned;
  final ValueChanged<bool>? onCheckpointsLoaded;
  final Future<String?> Function(BuildContext)? openScanner;
  final Future<CampusPosition> Function() readPosition;

  @override
  State<WorkOrderPatrolCheckpointsPanel> createState() =>
      _WorkOrderPatrolCheckpointsPanelState();
}

class _WorkOrderPatrolCheckpointsPanelState
    extends State<WorkOrderPatrolCheckpointsPanel> {
  Future<List<PatrolCheckpoint>>? _checkpoints;
  bool _scanning = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _checkpoints = _load();
  }

  Future<List<PatrolCheckpoint>> _load() async {
    try {
      final raw = await Supabase.instance.client.rpc<dynamic>(
        'work_order_patrol_checkpoints',
        params: {'target_order': widget.order.id},
      );
      final parsed = parsePatrolCheckpoints(raw);
      widget.onCheckpointsLoaded?.call(parsed.isNotEmpty);
      return parsed;
    } catch (_) {
      widget.onCheckpointsLoaded?.call(false);
      return const [];
    }
  }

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
      CampusPosition? position;
      try {
        position = await widget.readPosition();
      } catch (_) {
        // Let the backend decide if the scanned checkpoint requires GPS geofencing.
      }
      final raw = await Supabase.instance.client.rpc<dynamic>(
        'scan_patrol_checkpoint_qr',
        params: {
          'target_order': widget.order.id,
          'scanned_code': code,
          if (position != null) ...{
            'latitude': position.latitude,
            'longitude': position.longitude,
            'accuracy': position.accuracy,
          },
        },
      );
      // Also record the matching Facility QR check-in in one scan so the
      // worker does not have to scan the same facility QR twice.
      if (position != null && widget.actions != null) {
        try {
          final updatedChecks = await widget.actions!.scanFacility(
            widget.order.id,
            code,
            position,
          );
          if (mounted) {
            widget.onFacilityScanned?.call(updatedChecks);
          }
        } catch (_) {
          // Checkpoint may not be the work order's primary target facility;
          // ignore safely so checkpoint verification still completes.
        }
      }
      if (mounted) {
        final parsed = parsePatrolCheckpoints(raw);
        widget.onCheckpointsLoaded?.call(parsed.isNotEmpty);
        setState(() {
          _checkpoints = Future.value(parsed);
        });
      }
    } on PostgrestException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Could not verify the checkpoint QR. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<PatrolCheckpoint>>(
      future: _checkpoints,
      builder: (context, snapshot) {
        final checkpoints = snapshot.data ?? const [];
        if (checkpoints.isEmpty) return const SizedBox.shrink();
        final scannedCount = checkpoints.where((c) => c.isScanned).length;
        final nextExpected = checkpoints
            .where((c) => !c.isScanned)
            .map((c) => c.order)
            .firstOrNull;
        final palette = widget.palette;
        final dark = palette.dark;
        final accent = palette.link;
        final emerald = dark
            ? const Color(0xFF34D399)
            : const Color(0xFF059669);
        final amber = dark ? const Color(0xFFFBBF24) : const Color(0xFFD97706);
        final rose = dark ? const Color(0xFFF87171) : const Color(0xFFDC2626);
        final innerBg = dark
            ? Colors.white.withValues(alpha: 0.06)
            : Colors.white.withValues(alpha: 0.56);
        final innerBorder = dark
            ? Colors.white.withValues(alpha: 0.1)
            : Colors.white.withValues(alpha: 0.85);
        final allScanned = scannedCount == checkpoints.length;
        final scanEnabled =
            widget.order.displayStatus == AssignedWorkStatus.inProgress &&
            widget.canScan &&
            !_scanning;

        return Padding(
          padding: const EdgeInsets.only(top: 14),
          child: NeomorphicPanel(
            palette: palette,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Header
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: (allScanned ? emerald : accent).withValues(
                          alpha: dark ? 0.2 : 0.12,
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        allScanned
                            ? Icons.verified_rounded
                            : Icons.route_rounded,
                        size: 20,
                        color: allScanned ? emerald : accent,
                      ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Text(
                        'Patrol checkpoints',
                        style: TextStyle(
                          color: palette.ink,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.2,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: (allScanned ? emerald : amber).withValues(
                          alpha: dark ? 0.2 : 0.14,
                        ),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        allScanned
                            ? 'All verified'
                            : '$scannedCount/${checkpoints.length} scanned',
                        style: TextStyle(
                          color: allScanned ? emerald : amber,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Campus patrol map
                Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: innerBorder),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: TarumtPatrolMapCanvas(
                    checkpoints: checkpoints,
                    nextExpectedOrder: nextExpected,
                  ),
                ),

                // Scan button matching Scan facility QR
                if (nextExpected != null &&
                    (widget.order.displayStatus ==
                            AssignedWorkStatus.inProgress ||
                        widget.order.displayStatus ==
                            AssignedWorkStatus.assigned)) ...[
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 46,
                    child: FilledButton.tonalIcon(
                      onPressed: scanEnabled ? _scan : null,
                      style: FilledButton.styleFrom(
                        backgroundColor: accent.withValues(
                          alpha: dark ? 0.24 : 0.14,
                        ),
                        foregroundColor: accent,
                        disabledBackgroundColor: innerBg,
                        disabledForegroundColor: palette.muted.withValues(
                          alpha: 0.6,
                        ),
                        side: BorderSide(
                          color: scanEnabled
                              ? accent.withValues(alpha: 0.38)
                              : innerBorder,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      icon: _scanning
                          ? SizedBox(
                              width: 17,
                              height: 17,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: accent,
                              ),
                            )
                          : const Icon(Icons.qr_code_scanner_rounded, size: 19),
                      label: Text(
                        _scanning
                            ? 'Verifying checkpoint…'
                            : 'Scan checkpoint #$nextExpected QR',
                      ),
                    ),
                  ),
                  if (widget.order.displayStatus ==
                      AssignedWorkStatus.assigned) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: innerBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: innerBorder),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.info_outline_rounded,
                            size: 16,
                            color: palette.muted,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Tap Start patrol below to enable the in-app QR scanner.',
                              style: TextStyle(
                                color: palette.muted,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],

                if (_error case final message?) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: rose.withValues(alpha: dark ? 0.18 : 0.1),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: rose.withValues(alpha: 0.35)),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.error_outline_rounded,
                          size: 18,
                          color: rose,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            message,
                            style: TextStyle(
                              color: rose,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),

                // Checkpoint tiles
                for (var i = 0; i < checkpoints.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  () {
                    final cp = checkpoints[i];
                    final isNext = !cp.isScanned && cp.order == nextExpected;
                    final badgeColor = !cp.isScanned
                        ? (isNext ? accent : palette.muted)
                        : (cp.outOfOrder ? amber : emerald);
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 11,
                      ),
                      decoration: BoxDecoration(
                        color: innerBg,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isNext
                              ? accent.withValues(alpha: 0.42)
                              : (cp.isScanned
                                    ? badgeColor.withValues(alpha: 0.35)
                                    : innerBorder),
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 30,
                            height: 30,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: badgeColor,
                            ),
                            child: Text(
                              '${cp.order}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  cp.label,
                                  style: TextStyle(
                                    color: palette.ink,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  !cp.isScanned
                                      ? (isNext
                                            ? 'Next checkpoint · Awaiting QR scan'
                                            : 'Awaiting QR scan')
                                      : '${timeLabel(malaysiaTime(cp.scannedAt!))}${cp.outOfOrder ? ' · Out of order' : ' · Verified'}',
                                  style: TextStyle(
                                    color: cp.isScanned
                                        ? badgeColor
                                        : palette.muted,
                                    fontSize: 12,
                                    fontWeight: cp.isScanned
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Icon(
                            !cp.isScanned
                                ? Icons.qr_code_2_rounded
                                : cp.outOfOrder
                                ? Icons.warning_amber_rounded
                                : Icons.check_circle_rounded,
                            size: 20,
                            color: !cp.isScanned ? palette.muted : badgeColor,
                          ),
                        ],
                      ),
                    );
                  }(),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
