import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/neomorphic_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/common.dart';
import '../../../../shared/account/account_controller.dart';
import '../../data/assigned_work_repository.dart';
import '../../data/campus_position.dart';
import '../../data/patrol_recorder.dart';
import '../../data/patrol_route.dart';
import 'work_evidence_camera.dart';
import 'work_evidence_preview.dart';
import 'work_evidence_video_review.dart';
import 'worker_location_verification.dart';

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
    this.accounts,
    this.darkAppearance,
    this.patrolRoutes,
    this.readPosition = readCampusPosition,
  });

  final AssignedWork initial;
  final String workerId;
  final AssignedWorkActions? actions;
  final AccountController? accounts;
  final ValueNotifier<bool>? darkAppearance;
  final PatrolRouteRepository? patrolRoutes;
  final Future<CampusPosition> Function() readPosition;

  @override
  State<AssignedWorkDetails> createState() => _AssignedWorkDetailsState();
}

class _AssignedWorkDetailsState extends State<AssignedWorkDetails> {
  late AssignedWork _order = widget.initial;
  late final _notes = TextEditingController(text: widget.initial.notes);
  bool _busy = false;
  bool _verifyAgain = false;
  String? _error;
  bool get _editing =>
      !_busy &&
      widget.actions != null &&
      _order.displayStatus == AssignedWorkStatus.inProgress;
  Timer? _dayRefresh;
  PatrolRecorder? _patrol;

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

  Future<void> _startTask() => _change((actions) async {
    await actions.start(_order.id);
    if (mounted &&
        (widget.accounts == null ||
            widget.accounts!.account?.id == widget.workerId)) {
      await _patrol?.start();
    }
  });

  Future<void> _change(
    Future<void> Function(AssignedWorkActions) action, {
    bool checksLocation = false,
  }) async {
    final actions = widget.actions;
    if (actions == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action(actions);
      final order = await actions.loadOrder(widget.workerId, _order.id);
      if (mounted) {
        setState(() {
          _order = order;
          if (checksLocation) _verifyAgain = false;
        });
      }
    } on PostgrestException catch (error) {
      if (mounted) {
        setState(() {
          if (checksLocation) _verifyAgain = true;
          _error = ['42501', '23514'].contains(error.code)
              ? error.message
              : 'Could not save the work order. Refresh and try again.';
        });
      }
    } on FormatException catch (error) {
      if (mounted) {
        setState(() {
          if (checksLocation) _verifyAgain = true;
          _error = error.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          if (checksLocation) _verifyAgain = true;
          _error = 'Could not finish the request. Refresh and try again.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verifyLocation(BuildContext context) =>
      _change((actions) async {
        final orderId = _order.id;
        Future<void>? verification;
        _verifyAgain = true;
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => WorkerLocationVerification(
              readPosition: widget.readPosition,
              verifyPosition: (position) =>
                  verification = actions.verifyLocation(orderId, position),
              darkAppearance: widget.darkAppearance,
            ),
          ),
        );
        // The worker can close the map while the last server check is still pending.
        try {
          if (verification case final request?) {
            await request;
            _verifyAgain = false;
          }
        } on Exception {
          // The map displays the verification error and allows another attempt.
        }
      });

  Future<void> _captureEvidence(BuildContext context, {required bool video}) =>
      _change((actions) async {
        final navigator = Navigator.of(context);
        final theme = InheritedTheme.capture(
          from: context,
          to: navigator.context,
        );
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
            await attach(widget.workerId, _order.id, bytes);
            return;
          } finally {
            await discardCapturedEvidence(evidence);
          }
        }
      });

  Future<void> _submit(BuildContext context) async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Submit for approval?'),
        content: const Text(
          'Uni360 will check your location again before sending the checklist and evidence to your administrator.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Submit'),
          ),
        ],
      ),
    );
    if (accepted == true && mounted) {
      await _change((actions) async {
        await actions.submit(
          _order.id,
          _notes.text,
          await widget.readPosition(),
        );
      }, checksLocation: true);
    }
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
            onPressed: _busy ? null : () => _change((_) async {}),
          ),
      ],
      builder: _details,
    );
    final patrol = _patrol;
    if (patrol == null) return page;
    return PopScope(canPop: !patrol.recording && !patrol.busy, child: page);
  }

  Widget _details(BuildContext context, NeomorphicPalette palette) {
    final inProgress = _order.displayStatus == AssignedWorkStatus.inProgress;
    final verified = _order.locationVerifiedAt != null && !_verifyAgain;
    final phoneApp = supportsCampusCapture;
    final canUseMobileActions = _editing && phoneApp;
    final canSubmit =
        canUseMobileActions &&
        verified &&
        _order.checkedItems.length == _order.checklist.length &&
        _order.hasCameraEvidence &&
        (!_order.requiresPatrolRoute || _patrol?.saved == true);
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        _WorkOrderSummary(order: _order, palette: palette),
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
        if (inProgress || _order.locationVerifiedAt != null) ...[
          const SectionHeading('Location verification'),
          NeomorphicPanel(
            palette: palette,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  verified ? 'Verified inside TAR UMT Kuala Lumpur campus' : 'Verify that you are inside TAR UMT Kuala Lumpur campus.',
                ),
                if (inProgress) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: canUseMobileActions
                        ? () => _verifyLocation(context)
                        : null,
                    icon: const Icon(Icons.my_location),
                    label: Text(verified ? 'Verify again' : 'Verify location'),
                  ),
                  if (!phoneApp)
                    const Text(
                      'GPS verification requires the Uni360 Android or iOS app.',
                    ),
                ],
              ],
            ),
          ),
        ],
        if (_order.checklist.isNotEmpty) ...[
          const SizedBox(height: 14),
          _WorkOrderChecklist(
            order: _order,
            palette: palette,
            onChanged: _editing
                ? (index, checked) => _change(
                    (actions) => actions.checkItem(_order.id, index, checked),
                  )
                : null,
          ),
        ],
        if (widget.actions != null &&
            _order.displayStatus == AssignedWorkStatus.assigned) ...[
          const SizedBox(height: 16),
          NeomorphicPrimaryButton(
            onPressed:
                _busy ||
                    _patrol?.recording == true ||
                    (_order.requiresPatrolRoute &&
                        (!phoneApp || _patrol == null || _patrol!.loading))
                ? null
                : _startTask,
            label: _order.requiresPatrolRoute ? 'Start patrol' : 'Start task',
          ),
          if (_order.requiresPatrolRoute && !phoneApp)
            const Text(
              'Open this patrol in the Uni360 Android or iOS app to record the route.',
            ),
        ],
        if (inProgress || _order.evidencePaths.isNotEmpty) ...[
          const SectionHeading('Evidence'),
          NeomorphicPanel(
            palette: palette,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, path) in _order.evidencePaths.indexed)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      isEvidenceVideo(path)
                          ? Icons.videocam_outlined
                          : Icons.image_outlined,
                      color: palette.link,
                    ),
                    title: Text(
                      '${isEvidenceVideo(path) ? 'Video' : 'Photo'} ${index + 1}',
                    ),
                    trailing: Icon(Icons.chevron_right, color: palette.link),
                    onTap: widget.actions == null
                        ? null
                        : () => _viewEvidence(context, path, index + 1),
                  ),
                if (inProgress) ...[
                  OutlinedButton.icon(
                    onPressed: canUseMobileActions
                        ? () => _captureEvidence(context, video: false)
                        : null,
                    icon: const Icon(Icons.photo_camera_outlined),
                    label: const Text('Take photo'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: canUseMobileActions
                        ? () => _captureEvidence(context, video: true)
                        : null,
                    icon: const Icon(Icons.videocam_outlined),
                    label: const Text('Record video'),
                  ),
                  if (!phoneApp)
                    const Text(
                      'Capture photos and videos in the Uni360 Android or iOS app.',
                    ),
                ],
              ],
            ),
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
              _order.requiresPatrolRoute && _patrol?.saved != true
                  ? 'Finish and sync your GPS route before submitting.'
                  : 'Before submitting, verify your campus location, complete the checklist and attach at least one photo or video.',
              style: TextStyle(color: palette.muted),
            ),
            const SizedBox(height: 12),
          ],
          NeomorphicPrimaryButton(
            onPressed: canSubmit ? () => _submit(context) : null,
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
  const _WorkOrderSummary({required this.order, required this.palette});

  final AssignedWork order;
  final NeomorphicPalette palette;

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
  });

  final AssignedWork order;
  final void Function(int index, bool checked)? onChanged;
  final NeomorphicPalette palette;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final total = order.checklist.length;
    final completed = order.checkedItems
        .where((index) => index >= 0 && index < total)
        .length;
    final progress = '$completed/$total completed';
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
            _item(context, index, item),
          ],
        ],
      ),
    );
  }

  Widget _item(BuildContext context, int index, String item) {
    final checked = order.checkedItems.contains(index);
    return Material(
      color: checked
          ? Theme.of(context).colorScheme.secondaryContainer
          : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: palette.muted.withValues(alpha: .35)),
      ),
      clipBehavior: Clip.antiAlias,
      child: CheckboxListTile(
        contentPadding: const EdgeInsets.only(left: 2, right: 10),
        controlAffinity: ListTileControlAffinity.leading,
        dense: true,
        activeColor: WorkerColors.blue,
        checkColor: Colors.white,
        title: Text(
          item,
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: checked ? palette.muted : palette.ink),
        ),
        value: checked,
        onChanged: onChanged == null
            ? null
            : (value) => onChanged!(index, value == true),
      ),
    );
  }
}

class AssignedWorkStatusBadge extends StatelessWidget {
  const AssignedWorkStatusBadge({super.key, required this.status});

  final AssignedWorkStatus status;

  @override
  Widget build(BuildContext context) {
    final (ink, background) = switch (status) {
      AssignedWorkStatus.assigned => (WorkerColors.deepBlue, WorkerColors.tint),
      AssignedWorkStatus.overdue => (
        const Color(0xFF9C2525),
        const Color(0xFFFFE4E4),
      ),
      AssignedWorkStatus.inProgress => (
        const Color(0xFF825000),
        const Color(0xFFFFEECF),
      ),
      AssignedWorkStatus.submitted => (
        const Color(0xFF5936A9),
        const Color(0xFFF1E9FF),
      ),
      AssignedWorkStatus.completed => (
        const Color(0xFF146345),
        const Color(0xFFDDF6E9),
      ),
    };
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: background,
        shape: const StadiumBorder(),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Text(
          status.label,
          style: TextStyle(
            color: ink,
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
