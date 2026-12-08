import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/neomorphic_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/common.dart';
import '../../../../shared/account/account_controller.dart';
import '../../../corrective/corrective_mobile.dart' show CorrectiveJobScreen;
import '../../../corrective/corrective_repository.dart';
import '../../../corrective/corrective_widgets.dart' show correctivePage;
import '../../../corrective/incident_report_screen.dart';
import '../../data/assigned_work_repository.dart';
import '../../data/campus_position.dart';
import '../../data/patrol_recorder.dart';
import '../../data/patrol_route.dart';
import '../widgets/assigned_work_status_badge.dart';
import 'work_evidence_camera.dart';
import 'work_evidence_preview.dart';
import 'work_evidence_video_review.dart';
import 'work_order_result.dart';
import 'work_order_facility_checks.dart';

const _campusPatrolMapAsset = 'assets/tasks/tar-umt-fixed-patrol-map.png';

String assignedWorkTime(AssignedWork order) {
  final end = sameDay(order.starts, order.ends)
      ? timeLabel(order.ends)
      : '${dateLabel(order.ends)} ${timeLabel(order.ends)}';
  return '${timeLabel(order.starts)} – $end';
}

class AssignedWorkDetails extends StatefulWidget {
  const AssignedWorkDetails({
    super.key,
    required this.initial,
    required this.workerId,
    this.actions,
    this.corrective,
    this.accounts,
    this.darkAppearance,
    this.patrolRoutes,
    this.readPosition = readCampusPosition,
    this.openFacilityScanner,
  });

  final AssignedWork initial;
  final String workerId;
  final AssignedWorkActions? actions;
  final AccountController? accounts;
  final ValueNotifier<bool>? darkAppearance;
  final CorrectiveRepository? corrective;
  final PatrolRouteRepository? patrolRoutes;
  final Future<CampusPosition> Function() readPosition;
  final Future<String?> Function(BuildContext)? openFacilityScanner;

  @override
  State<AssignedWorkDetails> createState() => _AssignedWorkDetailsState();
}

class _AssignedWorkDetailsState extends State<AssignedWorkDetails> {
  late AssignedWork _order = widget.initial;
  late final _notes = TextEditingController(text: widget.initial.notes);
  bool _busy = false;
  final _missingEvidence = <int>{};
  String? _error;
  bool get _editing =>
      !_busy &&
      widget.actions != null &&
      _order.displayStatus == AssignedWorkStatus.inProgress;
  Timer? _dayRefresh;
  PatrolRecorder? _patrol;
  late Future<List<FacilityCheck>>? _facilityChecks = _loadFacilityChecks();
  late Future<bool>? _campusPatrolMap = _loadCampusPatrolMap();

  Future<List<FacilityCheck>>? _loadFacilityChecks() =>
      widget.actions?.facilityChecks(_order.id);

  Future<bool>? _loadCampusPatrolMap() {
    if (!_order.requiresPatrolRoute) return null;
    if (widget.actions case final WorkOrderPatrolMapAccess access) {
      return access.hasCampusPatrolMap(_order.id);
    }
    return null;
  }

  void _refreshFacilityChecks() => setState(() {
    _facilityChecks = _loadFacilityChecks();
  });

  @override
  void initState() {
    super.initState();
    if (widget.patrolRoutes case final repository?
        when widget.initial.requiresPatrolRoute) {
      _patrol = PatrolRecorder(
        repository: repository,
        orderId: widget.initial.id,
        workerId: widget.workerId,
        plannedDuration: widget.initial.ends.difference(widget.initial.starts),
        mayRecord: () =>
            mounted &&
            (widget.accounts == null ||
                widget.accounts!.account?.id == widget.workerId),
        onRecordingChanged: (recording) =>
            widget.accounts?.setPatrolRecording(widget.workerId, recording),
      )..addListener(_updatePatrol);
      widget.accounts?.addListener(_accountChanged);
      unawaited(_patrol!.load());
    }
    _dayRefresh = Timer.periodic(
      const Duration(minutes: 1),
      (_) => setState(() {}),
    );
  }

  @override
  void dispose() {
    _dayRefresh?.cancel();
    widget.accounts?.removeListener(_accountChanged);
    _patrol?.removeListener(_updatePatrol);
    _patrol?.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _updatePatrol() {
    if (mounted) setState(() {});
  }

  void _accountChanged() {
    if (widget.accounts?.account?.id != widget.workerId) _patrol?.pause();
  }

  Future<void> _startTask(
    BuildContext context,
    NeomorphicPalette palette,
  ) async {
    CampusPosition? position;
    String? failure;
    final started = await _change((actions) async {
      final fix = await widget.readPosition();
      if (!mounted) return;
      position = fix;
      await actions.start(_order.id, fix);
      if (mounted &&
          (widget.accounts == null ||
              widget.accounts!.account?.id == widget.workerId)) {
        await _patrol?.start();
      }
    }, onFailure: (message) => failure = message);
    if (!mounted || !context.mounted || (!started && failure == null)) return;
    final stamp = _order.startedAt;
    await showDialog<void>(
      context: context,
      builder: (_) => WorkOrderResult(
        palette: palette,
        title: started ? 'Task Started' : 'Could not start task',
        position: started ? null : position,
        recordedAt: started && stamp != null ? malaysiaTime(stamp) : null,
        error: failure,
      ),
    );
  }

  Future<bool> _change(
    Future<void> Function(AssignedWorkActions) action, {
    ValueChanged<String>? onFailure,
  }) async {
    final actions = widget.actions;
    if (actions == null || _busy) return false;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action(actions);
      if (!mounted) return false;
      final order = await actions.loadOrder(widget.workerId, _order.id);
      if (!mounted) return false;
      setState(() {
        _order = order;
        _missingEvidence.removeWhere(order.hasEvidenceFor);
      });
      return true;
    } catch (error) {
      if (!mounted) return false;
      final message = switch (error) {
        PostgrestException(code: '42501' || '23514', :final message) => message,
        FormatException(:final message) => message,
        _ => 'Could not finish the request. Refresh and try again.',
      };
      if (onFailure != null) {
        onFailure(message);
      } else {
        setState(() => _error = message);
      }
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _checkItem(int index, bool checked) async {
    if (checked && !_order.hasEvidenceFor(index)) {
      setState(() => _missingEvidence.add(index));
      return;
    }
    await _change(
      (actions) => actions.checkItem(_order.id, index, checked),
      onFailure: (message) => setState(() {
        if (message == 'Please provide the evidence.') {
          _missingEvidence.add(index);
        } else {
          _error = message;
        }
      }),
    );
  }

  Future<void> _captureEvidence(
    BuildContext context,
    int? checklistIndex, {
    required bool video,
    String? replacesPath,
  }) => _change((actions) async {
    final navigator = Navigator.of(context);
    final theme = InheritedTheme.capture(from: context, to: navigator.context);
    while (mounted && navigator.mounted) {
      final camera = MaterialPageRoute<File>(
        builder: (_) => theme.wrap(
          WorkEvidenceCamera(
            darkAppearance: widget.darkAppearance,
            recordVideo: video,
          ),
        ),
      );
      final evidence = await navigator.push(camera);
      if (evidence == null) return;
      try {
        await camera.completed;
        if (!mounted || !navigator.mounted) return;
        if (video) {
          final preview = MaterialPageRoute<EvidenceVideoChoice>(
            builder: (_) => theme.wrap(
              WorkEvidenceVideoReview(
                recording: evidence,
                darkAppearance: widget.darkAppearance,
              ),
            ),
          );
          final choice = await navigator.push(preview);
          await preview.completed;
          if (choice == EvidenceVideoChoice.retake) continue;
          if (choice != EvidenceVideoChoice.upload || !mounted) return;
        }
        final bytes = await evidence.readAsBytes();
        if (!mounted) return;
        final attach = video ? actions.attachVideo : actions.attachPhoto;
        await attach(
          widget.workerId,
          _order.id,
          bytes,
          checklistIndex: checklistIndex,
          replacesPath: replacesPath,
        );
        return;
      } finally {
        await discardCapturedEvidence(evidence);
      }
    }
  });

  Future<bool?> _confirmWorkOrderAction(
    BuildContext context,
    NeomorphicPalette palette, {
    required String title,
    required String message,
    required String confirmLabel,
    required IconData icon,
    required IconData confirmIcon,
  }) => showDialog<bool>(
    context: context,
    builder: (context) => Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(24),
      constraints: const BoxConstraints(maxWidth: 360),
      child: NeomorphicPanel(
        palette: palette,
        prominent: true,
        padding: const EdgeInsets.all(22),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: NeomorphicIconTile(icon),
              ),
              const SizedBox(height: 14),
              Text(
                title,
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: palette.muted),
              ),
              const SizedBox(height: 20),
              NeomorphicPrimaryButton(
                onPressed: () => Navigator.pop(context, true),
                label: confirmLabel,
                icon: confirmIcon,
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () => Navigator.pop(context, false),
                style: OutlinedButton.styleFrom(
                  foregroundColor: palette.link,
                  side: BorderSide(color: palette.muted.withValues(alpha: .45)),
                  shape: const StadiumBorder(),
                ),
                child: const Text('Cancel'),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Future<void> _submit(BuildContext context, NeomorphicPalette palette) async {
    final accepted = await _confirmWorkOrderAction(
      context,
      palette,
      title: 'Submit for approval?',
      message: 'Uni360 will check your location again before sending the checklist and evidence to your administrator.',
      confirmLabel: 'Submit',
      icon: Icons.fact_check_outlined,
      confirmIcon: Icons.send_rounded,
    );
    if (accepted != true || !mounted || !context.mounted) return;
    final submitted = await _change((actions) async {
      final fix = await widget.readPosition();
      if (!mounted) return;
      await actions.submit(_order.id, _notes.text, fix);
    });
    if (!submitted || !mounted || !context.mounted) return;
    final stamp = _order.submittedAt;
    await showDialog<void>(
      context: context,
      builder: (_) => WorkOrderResult(
        palette: palette,
        title: 'Task Submitted for Approval',
        recordedAt: stamp == null ? null : malaysiaTime(stamp),
      ),
    );
  }

  void _viewEvidence(BuildContext context, String path, int number) {
    final actions = widget.actions!;
    final video = isEvidenceVideo(path);
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => InheritedTheme.captureAll(
          context,
          WorkEvidencePreview(
            loadPhotoUrl: () => actions.evidenceUrl(path),
            photoLabel: video
                ? 'Evidence video $number'
                : 'Evidence photo $number',
            video: video,
            darkAppearance: widget.darkAppearance,
          ),
        ),
      ),
    );
  }

  Future<void> _reportIncident(
    BuildContext context,
    CorrectiveRepository repository,
  ) async {
    final navigator = Navigator.of(context);
    final theme = Theme.of(context);
    final result = await navigator.push(
      correctivePage<IncidentReportResult>(
        context,
        builder: (_) => IncidentReportScreen(repository),
      ),
    );
    if (!mounted || !context.mounted || result?.openDetails != true) return;
    final account = widget.accounts?.account;
    if (account == null || account.id != widget.workerId) return;
    await navigator.push(
      correctivePage<void>(
        context,
        theme: theme,
        builder: (_) => CorrectiveJobScreen(
          repository: repository,
          account: account,
          id: result!.id,
        ),
      ),
    );
  }

  Widget _evidenceTile(
    BuildContext context,
    NeomorphicPalette palette,
    AssignedWorkEvidence evidence,
    int number,
  ) {
    final path = evidence.path;
    final video = isEvidenceVideo(path);
    final kind = video ? 'video' : 'photo';
    final canManage =
        _order.displayStatus == AssignedWorkStatus.inProgress &&
        widget.actions != null &&
        path.startsWith('${widget.workerId}/${_order.id}/');
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      leading: Icon(
        video ? Icons.videocam_outlined : Icons.image_outlined,
        color: palette.link,
      ),
      title: Text('${video ? 'Video' : 'Photo'} $number'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (canManage && supportsCampusCapture)
            IconButton(
              tooltip: 'Replace $kind $number',
              icon: const Icon(Icons.swap_horiz_rounded),
              color: palette.link,
              onPressed: _editing
                  ? () => _captureEvidence(
                      context,
                      evidence.checklistIndex,
                      video: video,
                      replacesPath: path,
                    )
                  : null,
            ),
          if (canManage)
            IconButton(
              tooltip: 'Remove $kind $number',
              icon: const Icon(Icons.delete_outline),
              color: Theme.of(context).colorScheme.error,
              onPressed: _editing
                  ? () => _removeEvidence(context, palette, path, kind, number)
                  : null,
            ),
          Icon(Icons.chevron_right, color: palette.link),
        ],
      ),
      onTap: widget.actions == null
          ? null
          : () => _viewEvidence(context, path, number),
    );
  }

  Future<void> _removeEvidence(
    BuildContext context,
    NeomorphicPalette palette,
    String path,
    String kind,
    int number,
  ) async {
    final confirmed = await _confirmWorkOrderAction(
      context,
      palette,
      title: 'Remove $kind $number?',
      message:
          'You can ${kind == 'photo' ? 'take' : 'record'} a replacement $kind before submitting.',
      confirmLabel: 'Remove $kind',
      icon: Icons.delete_outline,
      confirmIcon: Icons.delete_rounded,
    );
    if (confirmed != true || !mounted || !_editing) return;
    await _change(
      (actions) => actions.removeEvidence(widget.workerId, _order.id, path),
    );
  }

  @override
  Widget build(BuildContext context) {
    final page = NeomorphicPage(
      title: 'Work order',
      darkAppearance: widget.darkAppearance,
      actions: [
        if (widget.actions != null)
          IconButton(
            tooltip: 'Refresh work order',
            icon: const Icon(Icons.refresh),
            onPressed: _busy
                ? null
                : () {
                    _refreshFacilityChecks();
                    setState(() {
                      _campusPatrolMap = _loadCampusPatrolMap();
                    });
                    _change((_) async {});
                  },
          ),
      ],
      builder: (context, palette) => FutureBuilder<List<FacilityCheck>>(
        future: _facilityChecks,
        builder: (context, checks) => FutureBuilder<bool>(
          future: _campusPatrolMap,
          builder: (context, map) => _details(
            context,
            palette,
            checks,
            showCampusMap: map.data == true,
          ),
        ),
      ),
    );
    final patrol = _patrol;
    if (patrol == null) return page;
    return PopScope(canPop: !patrol.recording && !patrol.busy, child: page);
  }

  Widget _details(
    BuildContext context,
    NeomorphicPalette palette,
    AsyncSnapshot<List<FacilityCheck>> checks, {
    required bool showCampusMap,
  }) {
    final inProgress = _order.displayStatus == AssignedWorkStatus.inProgress;
    final assigned = _order.displayStatus == AssignedWorkStatus.assigned;
    final phoneApp = supportsCampusCapture;
    final canUseMobileActions = _editing && phoneApp;
    final qrVerified =
        checks.connectionState == ConnectionState.done &&
        (checks.data?.every((check) => check.scannedAt != null) ?? false);
    final canSubmit =
        canUseMobileActions &&
        qrVerified &&
        _order.checklist.indexed.every(
          (entry) => _order.isChecklistItemComplete(entry.$1),
        ) &&
        _order.hasCameraEvidence &&
        (!_order.requiresPatrolRoute || _patrol?.saved == true);
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        _WorkOrderSummary(
          order: _order,
          palette: palette,
          showLocations: !showCampusMap,
        ),
        if (showCampusMap) ...[
          const SectionHeading('Patrol checkpoint map'),
          NeomorphicPanel(
            palette: palette,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.asset(
                    _campusPatrolMapAsset,
                    semanticLabel:
                        'Numbered TAR UMT patrol map with 14 checkpoints',
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Follow checkpoints 1–14 in order, then return to TARUMT Arena.',
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.zoom_in),
                  label: const Text('Open full map'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => NeomorphicPage(
                        title: 'Patrol checkpoint map',
                        darkAppearance: widget.darkAppearance,
                        builder: (_, _) => InteractiveViewer(
                          maxScale: 5,
                          child: Center(
                            child: Image.asset(
                              _campusPatrolMapAsset,
                              semanticLabel: 'Numbered TAR UMT patrol map with 14 checkpoints',
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (_order.displayStatus == AssignedWorkStatus.overdue)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: NeomorphicPanel(
              palette: palette,
              child: const Text(
                'The scheduled day has passed. Contact your administrator about this overdue task.',
              ),
            ),
          ),
        if (_busy) ...[
          const SizedBox(height: 12),
          LinearProgressIndicator(
            color: palette.link,
            semanticsLabel: 'Updating work order',
          ),
        ],
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: NeomorphicPanel(
              palette: palette,
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          ),
        if (_order.feedback.isNotEmpty) ...[
          const SectionHeading('Review feedback'),
          NeomorphicPanel(palette: palette, child: Text(_order.feedback)),
        ],
        if (_order.requiresPatrolRoute &&
            (inProgress ||
                ((_order.status == AssignedWorkStatus.inProgress ||
                        _order.status == AssignedWorkStatus.assigned) &&
                    _patrol?.hasDraft == true))) ...[
          const SectionHeading('GPS route'),
          _patrolControls(phoneApp, palette),
        ],
        if (widget.actions case final actions?) ...[
          WorkOrderPatrolCheckpointsPanel(
            order: _order,
            palette: palette,
            canScan: canUseMobileActions,
            openScanner: widget.openFacilityScanner,
          ),
          WorkOrderFacilityChecks(
            order: _order,
            actions: actions,
            palette: palette,
            canScan: canUseMobileActions,
            checks: checks,
            onRetry: _refreshFacilityChecks,
            onScanned: (updated) => setState(() {
              _facilityChecks = Future.value(updated);
            }),
            openScanner: widget.openFacilityScanner,
          ),
        ],
        if (_order.checklist.isNotEmpty ||
            inProgress ||
            _order.evidence.isNotEmpty) ...[
          const SizedBox(height: 14),
          _WorkOrderChecklist(
            order: _order,
            palette: palette,
            missingEvidence: _missingEvidence,
            showCapture: widget.actions != null && (assigned || inProgress),
            onCapture: canUseMobileActions
                ? (index, {required video}) =>
                      _captureEvidence(context, index, video: video)
                : null,
            evidenceTile: (evidence, number) =>
                _evidenceTile(context, palette, evidence, number),
            onChanged: _editing ? _checkItem : null,
          ),
          if (inProgress && !phoneApp) ...[
            const SizedBox(height: 8),
            const Text(
              'Capture photos and videos in the Uni360 Android or iOS app.',
            ),
          ],
        ],
        if (widget.corrective case final repository?) ...[
          const SizedBox(height: 12),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () => _reportIncident(context, repository),
              icon: const Icon(Icons.add),
              label: const Text('Report'),
            ),
          ),
        ],
        if (widget.actions != null &&
            _order.displayStatus == AssignedWorkStatus.assigned) ...[
          const SizedBox(height: 16),
          NeomorphicPrimaryButton(
            onPressed:
                _busy ||
                    !phoneApp ||
                    _patrol?.recording == true ||
                    (_order.requiresPatrolRoute &&
                        (_patrol == null || _patrol!.loading))
                ? null
                : () => _startTask(context, palette),
            label: _order.requiresPatrolRoute ? 'Start patrol' : 'Start task',
          ),
          if (!phoneApp)
            const Text(
              'Open Uni360 on Android or iOS to verify your location and start the task.',
            ),
        ],
        if (inProgress) ...[
          const SizedBox(height: 16),
          TextField(
            controller: _notes,
            enabled: _editing,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Notes (optional)'),
          ),
          const SizedBox(height: 12),
          if (phoneApp && !canSubmit) ...[
            Text(
              checks.hasError
                  ? 'Retry loading facility checks before submitting.'
                  : checks.connectionState != ConnectionState.done
                  ? 'Checking facility QR progress…'
                  : !qrVerified
                  ? _order.requiresPatrolRoute
                        ? 'Scan every patrol checkpoint QR before submitting.'
                        : 'Scan the required facility QR before submitting.'
                  : _order.requiresPatrolRoute && _patrol?.saved != true
                  ? 'Finish and sync your GPS route before submitting.'
                  : _order.checklist.isEmpty
                  ? 'Attach a photo or video before submitting.'
                  : 'Attach a photo or video to each checklist item and mark it complete.',
              style: TextStyle(color: palette.muted),
            ),
            const SizedBox(height: 12),
          ],
          NeomorphicPrimaryButton(
            onPressed: canSubmit ? () => _submit(context, palette) : null,
            label: 'Submit for approval',
          ),
        ] else if (_order.notes.isNotEmpty) ...[
          const SectionHeading('Notes'),
          NeomorphicPanel(palette: palette, child: Text(_order.notes)),
        ],
      ],
    );
  }

  Widget _patrolControls(bool phoneApp, NeomorphicPalette palette) {
    final patrol = _patrol;
    final available = !_busy && patrol != null && !patrol.busy;
    return NeomorphicPanel(
      palette: palette,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (patrol?.saved == true)
            const Text(
              'Route synced. Your administrator can replay it after submission.',
            )
          else if (!phoneApp || patrol == null)
            const Text(
              'Open this patrol in the Uni360 Android or iOS app to record the route.',
            )
          else if (patrol.loading)
            LinearProgressIndicator(color: palette.link)
          else ...[
            if (patrol.error case final error?) ...[
              Text(error, style: TextStyle(color: palette.muted)),
              const SizedBox(height: 8),
            ],
            if (patrol.recording) ...[
              Text(
                patrol.pointCount == 0
                    ? 'Looking for an accurate GPS signal. Move to an open area.'
                    : 'Recording · ${patrol.pointCount} GPS points saved',
              ),
              const Text('Recording continues while the screen is locked.'),
              FilledButton.icon(
                onPressed: available && patrol.pointCount >= 2
                    ? patrol.finishAndSync
                    : null,
                icon: const Icon(Icons.stop_circle_outlined),
                label: const Text('Finish patrol'),
              ),
              TextButton(
                onPressed: available ? patrol.pause : null,
                child: const Text('Pause recording'),
              ),
            ] else if (patrol.finished && patrol.pointCount < 2) ...[
              const Text(
                'Too few GPS points for a route. Move to an open area and start a new recording.',
              ),
              OutlinedButton(
                onPressed: available ? patrol.resetIncompleteRecording : null,
                child: const Text('Reset incomplete recording'),
              ),
            ] else ...[
              if (patrol.hasDraft)
                Text('${patrol.pointCount} GPS points saved on this device')
              else
                const Text(
                  'Record your route for the scheduled patrol duration.',
                ),
              if (!patrol.finished)
                OutlinedButton.icon(
                  onPressed: _editing && available ? patrol.start : null,
                  icon: const Icon(Icons.gps_fixed),
                  label: Text(
                    patrol.hasDraft ? 'Resume recording' : 'Start recording',
                  ),
                ),
              if (patrol.pointCount >= 2)
                FilledButton.icon(
                  onPressed: available ? patrol.finishAndSync : null,
                  icon: const Icon(Icons.cloud_upload_outlined),
                  label: Text(
                    patrol.finished ? 'Sync GPS route' : 'Finish patrol',
                  ),
                ),
              if (patrol.error != null && !patrol.hasDraft)
                TextButton(
                  onPressed: available ? patrol.load : null,
                  child: const Text('Reload GPS recording'),
                ),
            ],
            if (patrol.busy) LinearProgressIndicator(color: palette.link),
          ],
        ],
      ),
    );
  }
}

class _WorkOrderSummary extends StatelessWidget {
  const _WorkOrderSummary({
    required this.order,
    required this.palette,
    required this.showLocations,
  });

  final AssignedWork order;
  final NeomorphicPalette palette;
  final bool showLocations;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return NeomorphicPanel(
      palette: palette,
      prominent: true,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              NeomorphicIconTile(
                order.requiresPatrolRoute
                    ? Icons.route_outlined
                    : Icons.assignment_outlined,
              ),
              const SizedBox(width: 12),
              Flexible(
                child: AssignedWorkStatusBadge(status: order.displayStatus),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            order.title,
            style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          _metadata(
            Icons.calendar_today_outlined,
            '${dateLabel(order.starts)} · ${assignedWorkTime(order)}',
          ),
          if (showLocations)
            for (final location in order.locations) ...[
              const SizedBox(height: 7),
              _metadata(Icons.place_outlined, location),
            ],
          if (order.instructions.trim().isNotEmpty) ...[
            Divider(height: 24, color: palette.muted.withValues(alpha: .25)),
            Text(
              'Instructions',
              style: text.titleSmall?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 5),
            Text(
              order.instructions,
              style: text.bodyMedium?.copyWith(height: 1.45),
            ),
          ],
        ],
      ),
    );
  }

  Widget _metadata(IconData icon, String label) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(icon, size: 17, color: palette.link),
      const SizedBox(width: 8),
      Expanded(
        child: Text(label, style: TextStyle(color: palette.muted)),
      ),
    ],
  );
}

class _WorkOrderChecklist extends StatelessWidget {
  const _WorkOrderChecklist({
    required this.order,
    required this.onChanged,
    required this.palette,
    required this.showCapture,
    required this.missingEvidence,
    required this.onCapture,
    required this.evidenceTile,
  });

  final AssignedWork order;
  final void Function(int index, bool checked)? onChanged;
  final NeomorphicPalette palette;
  final bool showCapture;
  final Set<int> missingEvidence;
  final void Function(int? index, {required bool video})? onCapture;
  final Widget Function(AssignedWorkEvidence evidence, int number) evidenceTile;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final total = order.checklist.length;
    final completed = order.checklist.indexed
        .where((entry) => order.isChecklistItemComplete(entry.$1))
        .length;
    final progress = '$completed/$total completed';
    final attachments = <int?, List<(int, AssignedWorkEvidence)>>{};
    for (final (position, evidence) in order.evidence.indexed) {
      final index = evidence.checklistIndex;
      final group = index != null && index >= 0 && index < total ? index : null;
      (attachments[group] ??= []).add((position + 1, evidence));
    }
    return NeomorphicPanel(
      palette: palette,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Checklist',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          if (total > 0) ...[
            const SizedBox(height: 8),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 12,
              children: [
                Text('Progress', style: TextStyle(color: palette.muted)),
                Text(
                  progress,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ],
            ),
            const SizedBox(height: 7),
            LinearProgressIndicator(
              value: completed / total,
              semanticsLabel: 'Checklist progress',
              minHeight: 6,
              borderRadius: BorderRadius.circular(8),
              backgroundColor: palette.muted.withValues(alpha: .26),
              color: palette.link,
            ),
            const SizedBox(height: 14),
            for (final (index, item) in order.checklist.indexed) ...[
              if (index > 0) const SizedBox(height: 7),
              _item(context, index, item, attachments[index] ?? const []),
            ],
          ],
          if (attachments.containsKey(null) || (total == 0 && showCapture)) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                const Expanded(child: Text('Task attachments')),
                if (total == 0 && showCapture) ..._captureButtons(null),
              ],
            ),
            for (final (number, evidence)
                in attachments[null] ?? const <(int, AssignedWorkEvidence)>[])
              evidenceTile(evidence, number),
          ],
        ],
      ),
    );
  }

  List<Widget> _captureButtons(int? index) => [
    for (final (video, label, icon) in [
      (false, 'Take photo', Icons.photo_camera_outlined),
      (true, 'Record video', Icons.videocam_outlined),
    ])
      IconButton(
        tooltip: index == null
            ? label
            : '$label for checklist item ${index + 1}',
        icon: Icon(icon),
        color: palette.link,
        onPressed: onCapture == null
            ? null
            : () => onCapture!(index, video: video),
      ),
  ];

  Widget _item(
    BuildContext context,
    int index,
    String item,
    List<(int, AssignedWorkEvidence)> attachments,
  ) {
    final checked = order.isChecklistItemComplete(index);
    return Material(
      color: checked
          ? Theme.of(context).colorScheme.secondaryContainer
          : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: palette.muted.withValues(alpha: .35)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: CheckboxListTile(
                  contentPadding: const EdgeInsets.only(left: 2, right: 10),
                  controlAffinity: ListTileControlAffinity.leading,
                  dense: true,
                  activeColor: WorkerColors.blue,
                  checkColor: Colors.white,
                  title: Text(
                    item,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: checked ? palette.muted : palette.ink,
                    ),
                  ),
                  value: checked,
                  onChanged: onChanged == null
                      ? null
                      : (value) => onChanged!(index, value == true),
                ),
              ),
              if (showCapture) ..._captureButtons(index),
            ],
          ),
          if (missingEvidence.contains(index))
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(12, 0, 12, 9),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    'Please provide the evidence.',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ),
            ),
          for (final (number, evidence) in attachments)
            evidenceTile(evidence, number),
        ],
      ),
    );
  }
}
