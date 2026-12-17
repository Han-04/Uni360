import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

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
  bool _hasPatrolCheckpoints = false;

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
        builder: (_) => IncidentReportScreen(
          repository,
          darkAppearance: widget.darkAppearance,
        ),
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
    final dark = palette.dark;
    final innerBg = dark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.white.withValues(alpha: 0.65);
    final innerBorder = dark
        ? Colors.white.withValues(alpha: 0.1)
        : Colors.white.withValues(alpha: 0.9);
    final canManage =
        _order.displayStatus == AssignedWorkStatus.inProgress &&
        widget.actions != null &&
        path.startsWith('${widget.workerId}/${_order.id}/');
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
      child: Material(
        color: innerBg,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: widget.actions == null
              ? null
              : () => _viewEvidence(context, path, number),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: innerBorder),
            ),
            child: Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: palette.link.withValues(alpha: dark ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    video ? Icons.videocam_outlined : Icons.image_outlined,
                    size: 16,
                    color: palette.link,
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    '${video ? 'Video' : 'Photo'} $number',
                    style: TextStyle(
                      color: palette.ink,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (canManage && supportsCampusCapture)
                  IconButton(
                    tooltip: 'Replace $kind $number',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.swap_horiz_rounded, size: 18),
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
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.delete_outline_rounded, size: 18),
                    color: Theme.of(context).colorScheme.error,
                    onPressed: _editing
                        ? () => _removeEvidence(
                            context,
                            palette,
                            path,
                            kind,
                            number,
                          )
                        : null,
                  ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: palette.link,
                ),
              ],
            ),
          ),
        ),
      ),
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
    return PopScope(
      canPop: !patrol.busy,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && patrol.recording) {
          patrol.pause();
        }
      },
      child: page,
    );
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
            actions: actions,
            readPosition: widget.readPosition,
            onFacilityScanned: (updated) => setState(() {
              _facilityChecks = Future.value(updated);
            }),
            onCheckpointsLoaded: (hasCheckpoints) {
              if (!mounted || _hasPatrolCheckpoints == hasCheckpoints) return;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && _hasPatrolCheckpoints != hasCheckpoints) {
                  setState(() => _hasPatrolCheckpoints = hasCheckpoints);
                }
              });
            },
            openScanner: widget.openFacilityScanner,
          ),
          if (!_hasPatrolCheckpoints)
            WorkOrderFacilityChecks(
              readPosition: widget.readPosition,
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
          const SizedBox(height: 14),
          NeomorphicPanel(
            palette: palette,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: palette.link.withValues(
                      alpha: palette.dark ? 0.2 : 0.12,
                    ),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.report_problem_outlined,
                    size: 18,
                    color: palette.link,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Found a fault or issue on site?',
                    style: TextStyle(
                      color: palette.muted,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: palette.link,
                    side: BorderSide(
                      color: palette.link.withValues(alpha: 0.35),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  onPressed: _busy
                      ? null
                      : () => _reportIncident(context, repository),
                  icon: const Icon(Icons.add_rounded, size: 17),
                  label: const Text('Report'),
                ),
              ],
            ),
          ),
        ],
        if (widget.actions != null &&
            _order.displayStatus == AssignedWorkStatus.assigned) ...[
          const SizedBox(height: 16),
          // Keep existing Start task button design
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
          if (!phoneApp) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: palette.dark
                    ? const Color(0x26F59E0B)
                    : const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: palette.dark
                      ? const Color(0x4DF59E0B)
                      : const Color(0xFFFDE68A),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.smartphone_rounded,
                    size: 17,
                    color: palette.dark
                        ? const Color(0xFFFCD34D)
                        : const Color(0xFFB45309),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Open Uni360 on Android or iOS to verify your location and start the task.',
                      style: TextStyle(
                        color: palette.dark
                            ? const Color(0xFFFDE68A)
                            : const Color(0xFF92400E),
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
        if (inProgress) ...[
          const SizedBox(height: 16),
          NeomorphicPanel(
            palette: palette,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'COMPLETION NOTES',
                  style: TextStyle(
                    color: palette.muted,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.7,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _notes,
                  enabled: _editing,
                  maxLines: 3,
                  style: TextStyle(color: palette.ink, fontSize: 14),
                  decoration: InputDecoration(
                    labelText: 'Notes (optional)',
                    hintText: 'Add any observations or remarks…',
                    filled: true,
                    fillColor: palette.dark
                        ? Colors.white.withValues(alpha: 0.06)
                        : Colors.white.withValues(alpha: 0.62),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(
                        color: palette.dark
                            ? Colors.white.withValues(alpha: 0.14)
                            : const Color(0xFFD5E1F6),
                      ),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(
                        color: palette.dark
                            ? Colors.white.withValues(alpha: 0.14)
                            : const Color(0xFFD5E1F6),
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: palette.link, width: 1.5),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (phoneApp && !canSubmit) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: palette.dark
                    ? Colors.white.withValues(alpha: 0.06)
                    : Colors.white.withValues(alpha: 0.56),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: palette.dark
                      ? Colors.white.withValues(alpha: 0.1)
                      : Colors.white.withValues(alpha: 0.85),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    size: 16,
                    color: palette.link,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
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
                      style: TextStyle(
                        color: palette.muted,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          NeomorphicPrimaryButton(
            onPressed: canSubmit ? () => _submit(context, palette) : null,
            label: 'Submit for approval',
          ),
        ] else if (_order.notes.isNotEmpty) ...[
          const SizedBox(height: 14),
          NeomorphicPanel(
            palette: palette,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'NOTES',
                  style: TextStyle(
                    color: palette.muted,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.7,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _order.notes,
                  style: TextStyle(
                    color: palette.ink,
                    fontSize: 13.5,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _patrolControls(bool phoneApp, NeomorphicPalette palette) {
    final patrol = _patrol;
    final available = !_busy && patrol != null && !patrol.busy;
    final dark = palette.dark;
    final accent = palette.link;
    final emerald = dark ? const Color(0xFF34D399) : const Color(0xFF059669);
    final amber = dark ? const Color(0xFFFBBF24) : const Color(0xFFD97706);
    final rose = dark ? const Color(0xFFF87171) : const Color(0xFFDC2626);
    final innerBg = dark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.white.withValues(alpha: 0.56);
    final innerBorder = dark
        ? Colors.white.withValues(alpha: 0.1)
        : Colors.white.withValues(alpha: 0.85);

    final (statusLabel, statusColor) = switch (patrol) {
      final p? when p.saved => ('Synced', emerald),
      final p? when p.recording => ('Recording', emerald),
      final p? when p.hasDraft => ('Paused', amber),
      _ => ('Ready', accent),
    };

    return NeomorphicPanel(
      palette: palette,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: dark ? 0.2 : 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  patrol?.saved == true
                      ? Icons.cloud_done_rounded
                      : Icons.gps_fixed_rounded,
                  size: 20,
                  color: statusColor,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  'GPS route tracking',
                  style: TextStyle(
                    color: palette.ink,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: dark ? 0.2 : 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: statusColor,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      statusLabel,
                      style: TextStyle(
                        color: statusColor,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          if (patrol?.saved == true)
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: emerald.withValues(alpha: dark ? 0.14 : 0.08),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: emerald.withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  Icon(Icons.check_circle_rounded, size: 18, color: emerald),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Route synced. Your administrator can replay it after submission.',
                      style: TextStyle(
                        color: palette.ink,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else if (!phoneApp || patrol == null)
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: innerBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: innerBorder),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.smartphone_rounded,
                    size: 18,
                    color: palette.muted,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Open this patrol in the Uni360 Android or iOS app to record the route.',
                      style: TextStyle(
                        color: palette.muted,
                        fontSize: 13,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else if (patrol.loading)
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(color: accent),
            )
          else ...[
            if (patrol.error case final error?) ...[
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
                    Icon(Icons.error_outline_rounded, size: 18, color: rose),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        error,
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
              const SizedBox(height: 10),
            ],
            if (patrol.recording) ...[
              Container(
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: innerBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: innerBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.my_location_rounded,
                          size: 17,
                          color: emerald,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            patrol.pointCount == 0
                                ? 'Looking for an accurate GPS signal…'
                                : '${patrol.pointCount} GPS points saved',
                            style: TextStyle(
                              color: palette.ink,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      patrol.pointCount == 0
                          ? 'Move to an open area for a clearer GPS fix.'
                          : 'Recording continues while the screen is locked.',
                      style: TextStyle(
                        color: palette.muted,
                        fontSize: 12.5,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              NeomorphicPrimaryButton(
                onPressed: available && patrol.pointCount >= 2
                    ? patrol.finishAndSync
                    : null,
                icon: Icons.stop_circle_outlined,
                label: 'Finish patrol',
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 44,
                child: FilledButton.tonalIcon(
                  onPressed: available ? patrol.pause : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: innerBg,
                    foregroundColor: accent,
                    side: BorderSide(color: innerBorder),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  icon: const Icon(Icons.pause_circle_outline_rounded, size: 18),
                  label: const Text('Pause recording'),
                ),
              ),
            ] else if (patrol.finished && patrol.pointCount < 2) ...[
              Container(
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: innerBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: innerBorder),
                ),
                child: Text(
                  'Too few GPS points for a route. Move to an open area and start a new recording.',
                  style: TextStyle(
                    color: palette.muted,
                    fontSize: 13,
                    height: 1.35,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 44,
                child: FilledButton.tonalIcon(
                  onPressed: available ? patrol.resetIncompleteRecording : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: innerBg,
                    foregroundColor: accent,
                    side: BorderSide(color: innerBorder),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  icon: const Icon(Icons.restart_alt_rounded, size: 18),
                  label: const Text('Reset incomplete recording'),
                ),
              ),
            ] else ...[
              Container(
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: innerBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: innerBorder),
                ),
                child: Row(
                  children: [
                    Icon(
                      patrol.hasDraft
                          ? Icons.pause_circle_outline_rounded
                          : Icons.satellite_alt_rounded,
                      size: 18,
                      color: patrol.hasDraft ? amber : accent,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        patrol.hasDraft
                            ? '${patrol.pointCount} GPS points saved on this device'
                            : 'Record your route for the scheduled patrol duration.',
                        style: TextStyle(
                          color: palette.ink,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (!patrol.finished) ...[
                const SizedBox(height: 12),
                SizedBox(
                  height: 46,
                  child: FilledButton.tonalIcon(
                    onPressed: _editing && available ? patrol.start : null,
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
                        color: _editing && available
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
                    icon: const Icon(Icons.gps_fixed_rounded, size: 18),
                    label: Text(
                      patrol.hasDraft ? 'Resume recording' : 'Start recording',
                    ),
                  ),
                ),
              ],
              if (patrol.pointCount >= 2) ...[
                const SizedBox(height: 10),
                NeomorphicPrimaryButton(
                  onPressed: available ? patrol.finishAndSync : null,
                  icon: Icons.cloud_upload_outlined,
                  label: patrol.finished ? 'Sync GPS route' : 'Finish patrol',
                ),
              ],
              if (patrol.error != null && !patrol.hasDraft) ...[
                const SizedBox(height: 8),
                TextButton(
                  onPressed: available ? patrol.load : null,
                  child: const Text('Reload GPS recording'),
                ),
              ],
            ],
            if (patrol.busy) ...[
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(color: accent),
              ),
            ],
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
    final dark = palette.dark;
    final innerBg = dark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.white.withValues(alpha: 0.56);
    final innerBorder = dark
        ? Colors.white.withValues(alpha: 0.1)
        : Colors.white.withValues(alpha: 0.85);

    return NeomorphicPanel(
      palette: palette,
      prominent: true,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Icon + Status pill
          Row(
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
          const SizedBox(height: 14),

          // Task title
          Text(
            order.title,
            style: TextStyle(
              color: palette.ink,
              fontSize: 21,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 14),

          // Frosted schedule + location info block
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: innerBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: innerBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _metadata(
                  Icons.calendar_today_rounded,
                  '${dateLabel(order.starts)} · ${assignedWorkTime(order)}',
                  emphasize: true,
                ),
                if (showLocations)
                  for (final location in order.locations) ...[
                    const SizedBox(height: 9),
                    _metadata(Icons.place_outlined, location),
                  ],
              ],
            ),
          ),

          if (order.instructions.trim().isNotEmpty) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 14.5,
                  color: palette.link,
                ),
                const SizedBox(width: 6),
                Text(
                  'INSTRUCTIONS',
                  style: TextStyle(
                    color: palette.muted,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.7,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 7),
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: innerBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: innerBorder),
              ),
              child: Text(
                order.instructions,
                style: TextStyle(
                  color: palette.ink.withValues(alpha: 0.9),
                  fontSize: 13.5,
                  height: 1.5,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _metadata(IconData icon, String label, {bool emphasize = false}) =>
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: palette.link.withValues(alpha: palette.dark ? 0.2 : 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 14.5, color: palette.link),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                label,
                style: TextStyle(
                  color: emphasize ? palette.ink : palette.muted,
                  fontSize: 13,
                  fontWeight: emphasize ? FontWeight.w700 : FontWeight.w600,
                  height: 1.35,
                ),
              ),
            ),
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
    final dark = palette.dark;
    final total = order.checklist.length;
    final completed = order.checklist.indexed
        .where((entry) => order.isChecklistItemComplete(entry.$1))
        .length;
    final allDone = total > 0 && completed == total;
    final progress = '$completed/$total completed';
    final emerald = dark ? const Color(0xFF34D399) : const Color(0xFF059669);
    final progressColor = allDone ? emerald : palette.link;
    final attachments = <int?, List<(int, AssignedWorkEvidence)>>{};
    for (final (position, evidence) in order.evidence.indexed) {
      final index = evidence.checklistIndex;
      final group = index != null && index >= 0 && index < total ? index : null;
      (attachments[group] ??= []).add((position + 1, evidence));
    }

    return NeomorphicPanel(
      palette: palette,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header row
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: progressColor.withValues(alpha: dark ? 0.2 : 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  allDone ? Icons.task_alt_rounded : Icons.checklist_rounded,
                  size: 20,
                  color: progressColor,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Checklist',
                      style: TextStyle(
                        color: palette.ink,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.2,
                      ),
                    ),
                    if (total > 0)
                      Text(
                        'Progress',
                        style: TextStyle(
                          color: palette.muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                  ],
                ),
              ),
              if (total > 0)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4.5,
                  ),
                  decoration: BoxDecoration(
                    color: progressColor.withValues(alpha: dark ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    progress,
                    style: TextStyle(
                      color: progressColor,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
            ],
          ),
          if (total > 0) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: completed / total,
                semanticsLabel: 'Checklist progress',
                minHeight: 7,
                backgroundColor: dark
                    ? Colors.white.withValues(alpha: 0.12)
                    : const Color(0xFFCBD9F5),
                color: progressColor,
              ),
            ),
            const SizedBox(height: 14),
            for (final (index, item) in order.checklist.indexed) ...[
              if (index > 0) const SizedBox(height: 9),
              _item(context, index, item, attachments[index] ?? const []),
            ],
          ],
          if (attachments.containsKey(null) || (total == 0 && showCapture)) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Task attachments',
                    style: TextStyle(
                      color: palette.ink,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (total == 0 && showCapture) ..._captureButtons(null),
              ],
            ),
            const SizedBox(height: 6),
            for (final (number, evidence)
                in attachments[null] ?? const <(int, AssignedWorkEvidence)>[])
              evidenceTile(evidence, number),
          ],
        ],
      ),
    );
  }

  List<Widget> _captureButtons(int? index) {
    final dark = palette.dark;
    final enabled = onCapture != null;
    final bg = enabled
        ? palette.link.withValues(alpha: dark ? 0.2 : 0.12)
        : (dark
              ? Colors.white.withValues(alpha: 0.05)
              : Colors.white.withValues(alpha: 0.45));
    return [
      for (final (video, label, icon) in [
        (false, 'Take photo', Icons.photo_camera_outlined),
        (true, 'Record video', Icons.videocam_outlined),
      ])
        Padding(
          padding: const EdgeInsets.only(right: 6),
          child: Material(
            color: bg,
            borderRadius: BorderRadius.circular(10),
            child: IconButton(
              tooltip: index == null
                  ? label
                  : '$label for checklist item ${index + 1}',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints.tightFor(width: 34, height: 34),
              padding: EdgeInsets.zero,
              icon: Icon(icon, size: 18),
              color: palette.link,
              disabledColor: palette.muted.withValues(alpha: 0.48),
              onPressed: onCapture == null
                  ? null
                  : () => onCapture!(index, video: video),
            ),
          ),
        ),
    ];
  }

  Widget _item(
    BuildContext context,
    int index,
    String item,
    List<(int, AssignedWorkEvidence)> attachments,
  ) {
    final dark = palette.dark;
    final checked = order.isChecklistItemComplete(index);
    final hasError = missingEvidence.contains(index);
    final emerald = dark ? const Color(0xFF34D399) : const Color(0xFF059669);
    final innerBg = checked
        ? emerald.withValues(alpha: dark ? 0.14 : 0.08)
        : (dark
              ? Colors.white.withValues(alpha: 0.06)
              : Colors.white.withValues(alpha: 0.56));
    final innerBorder = hasError
        ? const Color(0xFFEF4444).withValues(alpha: 0.6)
        : checked
        ? emerald.withValues(alpha: dark ? 0.38 : 0.28)
        : (dark
              ? Colors.white.withValues(alpha: 0.1)
              : Colors.white.withValues(alpha: 0.85));

    return Material(
      color: innerBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: innerBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: CheckboxListTile(
                  contentPadding: const EdgeInsets.only(
                    left: 4,
                    right: 6,
                    top: 2,
                    bottom: 2,
                  ),
                  controlAffinity: ListTileControlAffinity.leading,
                  dense: true,
                  activeColor: emerald,
                  checkColor: Colors.white,
                  checkboxShape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(5),
                  ),
                  title: Text(
                    item,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      height: 1.35,
                      color: palette.ink,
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
          if (hasError)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(12, 0, 12, 10),
                child: Semantics(
                  liveRegion: true,
                  child: Row(
                    children: [
                      const Icon(
                        Icons.error_outline_rounded,
                        size: 15,
                        color: Color(0xFFEF4444),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Please provide the evidence.',
                          style: TextStyle(
                            color: dark
                                ? const Color(0xFFFCA5A5)
                                : const Color(0xFFB91C1C),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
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
