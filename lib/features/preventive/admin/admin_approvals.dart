import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/assigned_work_repository.dart' show isEvidenceVideo;
import '../data/campus_position.dart';
import '../data/patrol_route.dart';
import '../presentation/widgets/campus_map.dart';
import '../presentation/widgets/tarumt_patrol_map.dart';
import '../presentation/widgets/work_evidence_video.dart';
import 'admin_data.dart';
import 'admin_location_picker.dart' show ModernAdminPalette;
import 'admin_widgets.dart';

typedef _Evidence = ({String path, String? url, int? checklistIndex});

class AdminApprovals extends StatefulWidget {
  const AdminApprovals({super.key, required this.data});
  final AdminData data;

  @override
  State<AdminApprovals> createState() => _AdminApprovalsState();
}

class _AdminApprovalsState extends State<AdminApprovals> {
  AdminData get data => widget.data;
  int page = 0;
  bool showingHistory = false;
  final _searchController = TextEditingController();
  String _appliedSearch = '';
  String? selected;
  late var listing = load();
  Future<(AdminRow, List<_Evidence>, PatrolRoute?, List<PatrolCheckpoint>)>?
  submission;
  Future<List<AdminRow>>? locations;
  Future<List<AdminRow>>? qrChecks;
  Map<String, AdminRow> workers = {};
  final penalized = <String>{};

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<List<AdminRow>> load() async {
    final search = _appliedSearch.trim();
    List<String>? filteredWorkerIds;
    if (search.isNotEmpty) {
      if (workers.isEmpty) {
        workers = await data.workerDirectory();
      }
      filteredWorkerIds = data.matchingWorkerIds(workers, search);
      if (filteredWorkerIds.isEmpty) {
        return const [];
      }
    }
    final rows = showingHistory
        ? await (() async {
            var filtered = data
                .table('preventive_work_order')
                .select('$orderFields,submitted_at,review_note')
                .isFilter('cancelled_at', null)
                .eq('status', 'completed');
            if (filteredWorkerIds != null) {
              filtered = filtered.inFilter('worker_id', filteredWorkerIds);
            }
            return adminRows(
              await filtered
                  .order('scheduled_for', ascending: false)
                  .order('id')
                  .range(page * 25, (page + 1) * 25),
            );
          })()
        : await (() async {
            var filtered = data
                .table('preventive_work_order')
                .select('$orderFields,submitted_at')
                .isFilter('cancelled_at', null)
                .eq('status', 'submitted');
            if (filteredWorkerIds != null) {
              filtered = filtered.inFilter('worker_id', filteredWorkerIds);
            }
            return adminRows(
              await filtered
                  .order('submitted_at', ascending: true)
                  .order('id')
                  .range(page * 25, (page + 1) * 25),
            );
          })();
    if (rows.isNotEmpty && workers.isEmpty) {
      workers = await data.workerDirectory();
    }
    return rows;
  }

  void _applySearch() {
    final next = _searchController.text.trim();
    if (next == _appliedSearch && page == 0) return;
    _appliedSearch = next;
    page = 0;
    reload();
  }

  void _clearSearch() {
    _searchController.clear();
    if (_appliedSearch.isEmpty) {
      setState(() {});
      return;
    }
    _appliedSearch = '';
    page = 0;
    reload();
  }

  void _setHistoryMode(bool value) {
    if (showingHistory == value) return;
    showingHistory = value;
    page = 0;
    selected = null;
    reload();
  }

  void reload() {
    final next = load();
    setState(() {
      listing = next;
    });
  }

  Future<(AdminRow, List<_Evidence>, PatrolRoute?, List<PatrolCheckpoint>)>
  loadSubmission(String id, {bool readOnly = false}) async {
    var query = data
        .table('preventive_work_order')
        .select(
          '$orderFields,submitted_at,review_note,instructions,checklist,checked_items,worker_notes,location_verified_at,requires_patrol_route,preventive_work_evidence(path,checklist_item_index)',
        )
        .isFilter('cancelled_at', null)
        .eq('id', id);
    if (!readOnly) {
      query = query.eq('status', 'submitted');
    }
    final row = await query.maybeSingle();
    if (row == null) {
      throw FormatException(
        readOnly
            ? 'This work order record is no longer available.'
            : 'This task is no longer awaiting review.',
      );
    }
    if (workers.isEmpty) {
      workers = await data.workerDirectory();
    }
    final evidence = await Future.wait(
      adminRows(row['preventive_work_evidence']).map((evidence) async {
        final path = evidence['path'] as String;
        final checklistIndex = evidence['checklist_item_index'] as int?;
        try {
          final url = await data.client.storage
              .from('preventive-work-evidence')
              .createSignedUrl(path, 300);
          return (path: path, url: url, checklistIndex: checklistIndex);
        } catch (_) {
          return (path: path, url: null, checklistIndex: checklistIndex);
        }
      }),
    );
    PatrolRoute? route;
    final workerId = row['worker_id'] as String?;
    if (row['requires_patrol_route'] == true && workerId != null) {
      try {
        route = await PatrolRouteRepository(data.client).load(id, workerId);
      } catch (_) {
        route = null;
      }
    }
    List<PatrolCheckpoint> patrolCheckpoints = const [];
    try {
      patrolCheckpoints = parsePatrolCheckpoints(
        await data.workOrderPatrolCheckpoints(id),
      );
    } catch (_) {
      patrolCheckpoints = const [];
    }
    return (row, evidence, route, patrolCheckpoints);
  }

  void open(String id, {bool readOnly = false}) => setState(() {
    selected = id;
    submission = loadSubmission(id, readOnly: readOnly);
    locations = null;
    qrChecks = null;
  });

  void close() => setState(() {
    selected = null;
    listing = load();
  });

  String _initials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return '${parts.first[0]}${parts[1][0]}'.toUpperCase();
  }

  Future<void> penalize(AdminRow row) async {
    final id = row['id'] as String;
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AttitudePenaltyDialog(
        title: (row['title'] ?? '').toString(),
        worker: workerLabel(workers[row['worker_id']]),
        onConfirm: (reason) => data.penalizeWorkSubmission(id, reason),
      ),
    );
    if (saved != true || !mounted) return;
    setState(() => penalized.add(id));
    adminMessage(context, 'Attitude penalty recorded.');
  }

  Future<void> review(AdminRow row, bool approve) async {
    final title = (row['title'] ?? '').toString();
    final worker = workerLabel(workers[row['worker_id']]);
    final location = orderLocation(row);
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => approve
          ? _ApproveWorkDialog(
              title: title,
              worker: worker,
              location: location,
              onConfirm: () => data.client.rpc(
                'review_work_submission',
                params: {
                  'target_order': row['id'],
                  'approve': true,
                  'feedback': null,
                },
              ),
            )
          : _ReturnForChangesDialog(
              title: title,
              worker: worker,
              location: location,
              onConfirm: (feedback) => data.client.rpc(
                'review_work_submission',
                params: {
                  'target_order': row['id'],
                  'approve': false,
                  'feedback': feedback,
                },
              ),
            ),
    );
    if (saved == true && mounted) {
      page = 0;
      close();
      adminMessage(
        context,
        approve
            ? 'Work order completed.'
            : 'Work order returned to the worker.',
      );
    }
  }

  void _openEvidenceDialog({
    required String title,
    required Widget media,
    String? checklistLabel,
  }) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: ModernAdminPalette.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 780, maxHeight: 740),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 18, 14, 14),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: ModernAdminPalette.indigoSoft,
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(
                          color: ModernAdminPalette.indigoBorder,
                        ),
                      ),
                      child: const Icon(
                        Icons.perm_media_outlined,
                        color: ModernAdminPalette.indigo,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: ModernAdminPalette.ink,
                            ),
                          ),
                          if (checklistLabel != null &&
                              checklistLabel.isNotEmpty)
                            Text(
                              checklistLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: ModernAdminPalette.inkMuted,
                              ),
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 20,
                        color: ModernAdminPalette.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: ModernAdminPalette.border),
              Flexible(
                child: ColoredBox(
                  color: ModernAdminPalette.canvas,
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Center(child: media),
                  ),
                ),
              ),
              const Divider(height: 1, color: ModernAdminPalette.border),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 22,
                  vertical: 12,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: ModernAdminPalette.indigo,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 12,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      child: const Text(
                        'Close',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openGpsMapDialog({
    required String label,
    required CampusPosition position,
    required String accuracy,
    required String verifiedStamp,
  }) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: ModernAdminPalette.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: ModernAdminPalette.indigoSoft,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: ModernAdminPalette.indigoBorder,
                        ),
                      ),
                      child: const Icon(
                        Icons.location_on_outlined,
                        color: ModernAdminPalette.indigo,
                        size: 21,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            label,
                            style: const TextStyle(
                              fontSize: 18.5,
                              fontWeight: FontWeight.w800,
                              color: ModernAdminPalette.ink,
                            ),
                          ),
                          Text(
                            'Verified $verifiedStamp · $accuracy',
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: ModernAdminPalette.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 20,
                        color: ModernAdminPalette.inkMuted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: CampusMap(
                    label:
                        'TAR UMT campus boundary and recorded worker location',
                    aspectRatio: 1.55,
                    position: position,
                    showVerificationBoundary: true,
                    dark: Theme.of(context).brightness == Brightness.dark,
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.subtle,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: ModernAdminPalette.border),
                  ),
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 6,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '${position.latitude.toStringAsFixed(5)}, ${position.longitude.toStringAsFixed(5)} · $accuracy',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: ModernAdminPalette.inkSecondary,
                        ),
                      ),
                      TextButton(
                        onPressed: () => launchUrl(
                          Uri.https('www.openstreetmap.org', '/copyright'),
                        ),
                        child: const Text('© OpenStreetMap contributors'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: ModernAdminPalette.indigo,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 12,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      child: const Text(
                        'Close',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _evidenceCard(_Evidence item, int index, List<String> checklist) {
    final checklistLabel =
        item.checklistIndex != null &&
            item.checklistIndex! >= 0 &&
            item.checklistIndex! < checklist.length
        ? checklist[item.checklistIndex!]
        : null;
    final url = item.url;
    final isVideo = isEvidenceVideo(item.path);

    return Container(
      width: 240,
      decoration: BoxDecoration(
        color: ModernAdminPalette.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: ModernAdminPalette.border),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A0F172A),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (url == null)
            Container(
              height: 150,
              color: ModernAdminPalette.roseSoft,
              padding: const EdgeInsets.all(14),
              alignment: Alignment.center,
              child: const Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.broken_image_outlined,
                    size: 28,
                    color: ModernAdminPalette.rose,
                  ),
                  SizedBox(height: 6),
                  Text(
                    'Could not open attachment. Reopen to retry.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      color: ModernAdminPalette.roseDark,
                    ),
                  ),
                ],
              ),
            )
          else if (isVideo)
            InkWell(
              onTap: () => _openEvidenceDialog(
                title: 'Evidence video ${index + 1}',
                checklistLabel: checklistLabel,
                media: SizedBox(
                  height: 380,
                  width: 640,
                  child: WorkEvidenceVideo(url: url),
                ),
              ),
              child: Container(
                height: 150,
                color: ModernAdminPalette.ink,
                alignment: Alignment.center,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: ModernAdminPalette.indigo,
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: const Icon(
                        Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: 28,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Play video ${index + 1}',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            InkWell(
              onTap: () => _openEvidenceDialog(
                title: 'Evidence photo ${index + 1}',
                checklistLabel: checklistLabel,
                media: InteractiveViewer(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.network(
                      url,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const Text(
                        'Could not load this photo. Reopen the submission to retry.',
                      ),
                    ),
                  ),
                ),
              ),
              child: Stack(
                children: [
                  Container(
                    height: 150,
                    width: double.infinity,
                    color: ModernAdminPalette.subtle,
                    child: Image.network(
                      url,
                      fit: BoxFit.cover,
                      semanticLabel: 'Evidence photo ${index + 1}',
                      errorBuilder: (_, _, _) => const Center(
                        child: Text(
                          'Could not load photo',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: ModernAdminPalette.inkMuted,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    right: 8,
                    bottom: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xCC0F172A),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.zoom_in_rounded,
                            size: 14,
                            color: Colors.white,
                          ),
                          SizedBox(width: 4),
                          Text(
                            'Expand',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isVideo ? 'Video ${index + 1}' : 'Photo ${index + 1}',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: ModernAdminPalette.ink,
                  ),
                ),
                if (checklistLabel != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    checklistLabel,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: ModernAdminPalette.inkMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionCard({
    required IconData icon,
    required String title,
    String? subtitle,
    Widget? trailing,
    required Widget child,
  }) => Container(
    decoration: BoxDecoration(
      color: ModernAdminPalette.surface,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: ModernAdminPalette.border),
      boxShadow: ModernAdminPalette.cardShadow,
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          color: ModernAdminPalette.canvas,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: ModernAdminPalette.indigoSoft,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: ModernAdminPalette.indigoBorder),
                ),
                child: Icon(icon, size: 18, color: ModernAdminPalette.indigo),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: ModernAdminPalette.ink,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: ModernAdminPalette.inkMuted,
                        ),
                      ),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
        ),
        const Divider(height: 1, color: ModernAdminPalette.border),
        child,
      ],
    ),
  );

  Widget locationChecks(String id) => _sectionCard(
    icon: Icons.my_location_rounded,
    title: 'Location checks',
    subtitle: 'GPS readings verified on campus · Malaysia time',
    child: AdminLoad(
      locations ??= data.workOrderLocations(id),
      (rows) {
        if (rows.isEmpty) {
          return const Padding(
            padding: EdgeInsets.all(20),
            child: Text(
              'No GPS readings were saved for this work order.',
              style: TextStyle(fontSize: 13.5, color: ModernAdminPalette.inkMuted),
            ),
          );
        }
        return Column(
          children: [
            Container(
              color: ModernAdminPalette.subtle.withValues(alpha: 0.55),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
              child: const Row(
                children: [
                  Expanded(flex: 3, child: _ApprovalHeader('ACTION')),
                  Expanded(flex: 3, child: _ApprovalHeader('VERIFIED')),
                  Expanded(flex: 2, child: _ApprovalHeader('GPS ACCURACY')),
                  SizedBox(
                    width: 148,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: _ApprovalHeader('ACTIONS'),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: ModernAdminPalette.border),
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0)
                const Divider(height: 1, color: ModernAdminPalette.border),
              _buildLocationRow(rows[i]),
            ],
          ],
        );
      },
      retry: () => setState(() => locations = data.workOrderLocations(id)),
    ),
  );

  Widget _buildLocationRow(AdminRow row) {
    final isStart = row['event'] == 'start';
    final label = isStart ? 'Task started' : 'Submitted for approval';
    final position = CampusPosition(
      (row['latitude'] as num).toDouble(),
      (row['longitude'] as num).toDouble(),
      (row['accuracy'] as num).toDouble(),
      DateTime.parse(row['fix_at'] as String),
    );
    final accuracy = '±${position.accuracy.toStringAsFixed(1)} m';
    final verifiedStamp = malaysiaStamp(row['verified_at']);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Row(
              children: [
                Icon(
                  isStart
                      ? Icons.play_circle_outline_rounded
                      : Icons.check_circle_outline_rounded,
                  size: 17,
                  color: isStart
                      ? ModernAdminPalette.indigo
                      : ModernAdminPalette.emerald,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    label,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: ModernAdminPalette.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              verifiedStamp,
              style: const TextStyle(
                fontSize: 13,
                color: ModernAdminPalette.inkSecondary,
              ),
            ),
          ),
          Expanded(
            flex: 2,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: ModernAdminPalette.emeraldSoft,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: ModernAdminPalette.emeraldBorder),
                ),
                child: Text(
                  accuracy,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: ModernAdminPalette.emeraldDark,
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            width: 148,
            child: Align(
              alignment: Alignment.centerRight,
              child: FilledButton.tonalIcon(
                style: FilledButton.styleFrom(
                  backgroundColor: ModernAdminPalette.indigoSoft,
                  foregroundColor: ModernAdminPalette.indigoDark,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 15,
                    vertical: 11,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: () => _openGpsMapDialog(
                  label: label,
                  position: position,
                  accuracy: accuracy,
                  verifiedStamp: verifiedStamp,
                ),
                icon: const Icon(Icons.location_on_outlined, size: 17),
                label: const Text(
                  'View map',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget qrScanReview(String id) => _sectionCard(
    icon: Icons.qr_code_scanner_rounded,
    title: 'Facility QR checks',
    subtitle: 'Server timestamps · Malaysia time',
    child: AdminLoad(
      qrChecks ??= data.workOrderQrChecks(id),
      (rows) {
        if (rows.isEmpty) {
          return const Padding(
            padding: EdgeInsets.all(20),
            child: Text(
              'No facility checkpoints are available for this work order.',
              style: TextStyle(fontSize: 13.5, color: ModernAdminPalette.inkMuted),
            ),
          );
        }
        return Column(
          children: [
            Container(
              color: ModernAdminPalette.subtle.withValues(alpha: 0.55),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
              child: const Row(
                children: [
                  SizedBox(
                    width: 110,
                    child: _ApprovalHeader('SCAN ORDER'),
                  ),
                  Expanded(flex: 4, child: _ApprovalHeader('FACILITY')),
                  SizedBox(
                    width: 190,
                    child: _ApprovalHeader('VERIFIED AT'),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: ModernAdminPalette.border),
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0)
                const Divider(height: 1, color: ModernAdminPalette.border),
              Builder(
                builder: (_) {
                  final row = rows[i];
                  final scanned = row['scanned_at'] is String;
                  final stampText = scanned
                      ? malaysiaStamp(row['scanned_at']!, includeSeconds: true)
                      : null;
                  return Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 13,
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 110,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: ModernAdminPalette.indigoSoft,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                '#${row['sequence']}',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                  color: ModernAdminPalette.indigoDark,
                                ),
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 4,
                          child: Text(
                            (row['facility_path'] ?? '').toString(),
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: ModernAdminPalette.ink,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 190,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: scanned
                                ? Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: ModernAdminPalette.emeraldSoft,
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(
                                        color: ModernAdminPalette.emeraldBorder,
                                      ),
                                    ),
                                    child: Text(
                                      stampText!,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: ModernAdminPalette.emeraldDark,
                                      ),
                                    ),
                                  )
                                : Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: ModernAdminPalette.amberSoft,
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(
                                        color: ModernAdminPalette.amberBorder,
                                      ),
                                    ),
                                    child: const Text(
                                      'Awaiting scan',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: ModernAdminPalette.amberDark,
                                      ),
                                    ),
                                  ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ],
        );
      },
      retry: () => setState(() => qrChecks = data.workOrderQrChecks(id)),
    ),
  );

  Widget detail(
    AdminRow row,
    List<_Evidence> evidence,
    PatrolRoute? route,
    List<PatrolCheckpoint> patrolCheckpoints,
  ) {
    final checklist = (row['checklist'] as List).cast<String>();
    final checked = (row['checked_items'] as List).cast<int>();
    final instructions = (row['instructions'] ?? '').toString().trim();
    final workerNotes = (row['worker_notes'] ?? '').toString().trim();
    final isPenalized = penalized.contains(row['id']);
    final canApprove =
        evidence.isNotEmpty && evidence.every((item) => item.url != null);
    final allChecked =
        checklist.isNotEmpty && checked.length >= checklist.length;

    return Padding(
      padding: const EdgeInsets.only(bottom: 36),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Top Hero Review Card
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: ModernAdminPalette.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: ModernAdminPalette.border),
              boxShadow: ModernAdminPalette.cardShadow,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 16,
                  runSpacing: 14,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: ModernAdminPalette.indigoSoft,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: ModernAdminPalette.indigoBorder,
                            ),
                          ),
                          child: const Icon(
                            Icons.fact_check_outlined,
                            color: ModernAdminPalette.indigo,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Flexible(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 10,
                                runSpacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    (row['title'] ?? '').toString(),
                                    style: const TextStyle(
                                      fontSize: 23,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.5,
                                      color: ModernAdminPalette.ink,
                                    ),
                                  ),
                                  Builder(
                                    builder: (_) {
                                      final status = (row['status'] ?? '')
                                          .toString();
                                      final isCompleted = status == 'completed';
                                      final isSubmitted = status == 'submitted';
                                      final label = isSubmitted
                                          ? 'Awaiting approval'
                                          : isCompleted
                                          ? 'Approved'
                                          : 'Returned';
                                      final bg = isCompleted
                                          ? ModernAdminPalette.emeraldSoft
                                          : ModernAdminPalette.amberSoft;
                                      final border = isCompleted
                                          ? ModernAdminPalette.emeraldBorder
                                          : ModernAdminPalette.amberBorder;
                                      final dot = isCompleted
                                          ? ModernAdminPalette.emerald
                                          : ModernAdminPalette.amber;
                                      final fg = isCompleted
                                          ? ModernAdminPalette.emeraldDark
                                          : ModernAdminPalette.amberDark;
                                      return Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: bg,
                                          borderRadius: BorderRadius.circular(
                                            20,
                                          ),
                                          border: Border.all(color: border),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.circle,
                                              size: 7,
                                              color: dot,
                                            ),
                                            const SizedBox(width: 6),
                                            Text(
                                              label,
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                                color: fg,
                                              ),
                                            ),
                                          ],
                                        ),
                                      );
                                    },
                                  ),
                                ],
                              ),
                              const SizedBox(height: 5),
                              Text(
                                '${workerLabel(workers[row['worker_id']])} · ${orderLocation(row)}',
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w500,
                                  color: ModernAdminPalette.inkMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (row['status'] == 'submitted')
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: isPenalized
                                  ? ModernAdminPalette.inkMuted
                                  : ModernAdminPalette.roseDark,
                              backgroundColor: isPenalized
                                  ? ModernAdminPalette.subtle
                                  : ModernAdminPalette.roseSoft,
                              side: BorderSide(
                                color: isPenalized
                                    ? ModernAdminPalette.border
                                    : ModernAdminPalette.roseBorder,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 15,
                                vertical: 13,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(11),
                              ),
                            ),
                            onPressed: isPenalized ? null : () => penalize(row),
                            icon: Icon(
                              isPenalized
                                  ? Icons.check_circle_outline_rounded
                                  : Icons.gavel_rounded,
                              size: 17,
                            ),
                            label: Text(
                              isPenalized
                                  ? 'Penalty recorded'
                                  : 'Record penalty',
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: ModernAdminPalette.emerald,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 14,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(11),
                              ),
                            ),
                            onPressed: canApprove
                                ? () => review(row, true)
                                : null,
                            icon: const Icon(
                              Icons.check_circle_outline_rounded,
                              size: 18,
                            ),
                            label: const Text(
                              'Approve completion',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                const Divider(height: 1, color: ModernAdminPalette.border),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    _metaChip(
                      Icons.schedule_rounded,
                      'Scheduled · ${malaysiaStamp(row['scheduled_for'])}',
                    ),
                    if (row['submitted_at'] case final String submitted)
                      _metaChip(
                        Icons.upload_file_rounded,
                        'Submitted · ${malaysiaStamp(submitted)} (Malaysia time)',
                      ),
                    if (row['location_verified_at'] case final String verified)
                      _metaChip(
                        Icons.verified_outlined,
                        'Campus verified · ${malaysiaStamp(verified)}',
                        emerald: true,
                      ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),
          locationChecks(row['id'] as String),
          const SizedBox(height: 20),
          qrScanReview(row['id'] as String),

          if (patrolCheckpoints.isNotEmpty || route != null) ...[
            const SizedBox(height: 20),
            PatrolRouteReplayPlayer(
              checkpoints: patrolCheckpoints,
              route: route,
            ),
          ] else if (row['requires_patrol_route'] == true) ...[
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: ModernAdminPalette.amberSoft,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: ModernAdminPalette.amberBorder),
              ),
              child: const Row(
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    color: ModernAdminPalette.amberDark,
                    size: 19,
                  ),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'No GPS route is available for this patrol.',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: ModernAdminPalette.amberDark,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          if (instructions.isNotEmpty) ...[
            const SizedBox(height: 20),
            _sectionCard(
              icon: Icons.notes_rounded,
              title: 'Task instructions',
              subtitle: 'Guidelines attached to this work order',
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Text(
                  instructions,
                  style: const TextStyle(
                    fontSize: 14,
                    color: ModernAdminPalette.inkSecondary,
                    height: 1.5,
                  ),
                ),
              ),
            ),
          ],

          const SizedBox(height: 20),
          // Checklist Verification Card
          _sectionCard(
            icon: Icons.checklist_rtl_rounded,
            title: 'Checklist verification',
            subtitle: 'Completed items submitted by the worker',
            trailing: checklist.isEmpty
                ? null
                : Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: allChecked
                          ? ModernAdminPalette.emeraldSoft
                          : ModernAdminPalette.amberSoft,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: allChecked
                            ? ModernAdminPalette.emeraldBorder
                            : ModernAdminPalette.amberBorder,
                      ),
                    ),
                    child: Text(
                      '${checked.length} / ${checklist.length} checked',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: allChecked
                            ? ModernAdminPalette.emeraldDark
                            : ModernAdminPalette.amberDark,
                      ),
                    ),
                  ),
            child: checklist.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(20),
                    child: Text(
                      'This task has no checklist.',
                      style: TextStyle(
                        fontSize: 13.5,
                        color: ModernAdminPalette.inkMuted,
                      ),
                    ),
                  )
                : Column(
                    children: [
                      for (final (index, item) in checklist.indexed) ...[
                        if (index > 0)
                          const Divider(
                            height: 1,
                            color: ModernAdminPalette.border,
                          ),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 13,
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 26,
                                height: 26,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: checked.contains(index)
                                      ? ModernAdminPalette.emeraldSoft
                                      : ModernAdminPalette.subtle,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: checked.contains(index)
                                        ? ModernAdminPalette.emeraldBorder
                                        : ModernAdminPalette.border,
                                  ),
                                ),
                                child: Icon(
                                  checked.contains(index)
                                      ? Icons.check_rounded
                                      : Icons.remove_rounded,
                                  size: 16,
                                  color: checked.contains(index)
                                      ? ModernAdminPalette.emeraldDark
                                      : ModernAdminPalette.inkFaint,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  item,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: checked.contains(index)
                                        ? ModernAdminPalette.ink
                                        : ModernAdminPalette.inkMuted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
          ),

          if (workerNotes.isNotEmpty) ...[
            const SizedBox(height: 20),
            _sectionCard(
              icon: Icons.chat_bubble_outline_rounded,
              title: 'Worker notes',
              subtitle: 'Remarks recorded during submission',
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.canvas,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: ModernAdminPalette.border),
                  ),
                  child: Text(
                    workerNotes,
                    style: const TextStyle(
                      fontSize: 13.5,
                      color: ModernAdminPalette.inkSecondary,
                      height: 1.5,
                    ),
                  ),
                ),
              ),
            ),
          ],

          const SizedBox(height: 20),
          // Evidence Gallery Card
          _sectionCard(
            icon: Icons.photo_library_outlined,
            title: 'Submitted evidence',
            subtitle: 'Click any photo or video to inspect full size',
            trailing: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: evidence.isEmpty
                    ? ModernAdminPalette.roseSoft
                    : ModernAdminPalette.indigoSoft,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: evidence.isEmpty
                      ? ModernAdminPalette.roseBorder
                      : ModernAdminPalette.indigoBorder,
                ),
              ),
              child: Text(
                '${evidence.length} ${evidence.length == 1 ? 'file' : 'files'}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: evidence.isEmpty
                      ? ModernAdminPalette.roseDark
                      : ModernAdminPalette.indigoDark,
                ),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: evidence.isEmpty
                  ? const Text(
                      'No evidence is available.',
                      style: TextStyle(
                        fontSize: 13.5,
                        color: ModernAdminPalette.inkMuted,
                      ),
                    )
                  : Wrap(
                      spacing: 14,
                      runSpacing: 14,
                      children: [
                        for (final (index, item) in evidence.indexed)
                          _evidenceCard(item, index, checklist),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _metaChip(IconData icon, String text, {bool emerald = false}) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: emerald
              ? ModernAdminPalette.emeraldSoft
              : ModernAdminPalette.subtle,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: emerald
                ? ModernAdminPalette.emeraldBorder
                : ModernAdminPalette.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 15,
              color: emerald
                  ? ModernAdminPalette.emeraldDark
                  : ModernAdminPalette.inkMuted,
            ),
            const SizedBox(width: 6),
            Text(
              text,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: emerald
                    ? ModernAdminPalette.emeraldDark
                    : ModernAdminPalette.inkSecondary,
              ),
            ),
          ],
        ),
      );

  Widget _buildQueueTable(List<AdminRow> visibleRows) {
    const scheduledWidth = 148.0;
    const submittedWidth = 152.0;
    const actionsWidth = 144.0;
    const minTaskWidth = 160.0;
    const minWorkerWidth = 190.0;
    const minLocationWidth = 210.0;
    const horizontalPadding = 32.0;
    const minTableWidth =
        horizontalPadding +
        minTaskWidth +
        minWorkerWidth +
        minLocationWidth +
        scheduledWidth +
        submittedWidth +
        actionsWidth;

    return LayoutBuilder(
      builder: (context, constraints) {
        final tableWidth = constraints.maxWidth > minTableWidth
            ? constraints.maxWidth
            : minTableWidth;
        final content = SizedBox(
          width: tableWidth,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                color: ModernAdminPalette.canvas,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    const Expanded(flex: 2, child: _ApprovalHeader('TASK')),
                    const Expanded(flex: 3, child: _ApprovalHeader('WORKER')),
                    const Expanded(flex: 3, child: _ApprovalHeader('LOCATION')),
                    const SizedBox(
                      width: scheduledWidth,
                      child: _ApprovalHeader('SCHEDULED'),
                    ),
                    SizedBox(
                      width: submittedWidth,
                      child: _ApprovalHeader(
                        showingHistory ? 'RESULT' : 'SUBMITTED',
                      ),
                    ),
                    const SizedBox(
                      width: actionsWidth,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: _ApprovalHeader('ACTIONS'),
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: ModernAdminPalette.border),
              for (var i = 0; i < visibleRows.length; i++) ...[
                if (i > 0)
                  const Divider(height: 1, color: ModernAdminPalette.border),
                _buildQueueRow(
                  visibleRows[i],
                  scheduledWidth: scheduledWidth,
                  submittedWidth: submittedWidth,
                  actionsWidth: actionsWidth,
                ),
              ],
            ],
          ),
        );

        if (constraints.maxWidth >= minTableWidth) return content;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: content,
        );
      },
    );
  }

  Widget _buildQueueRow(
    AdminRow row, {
    required double scheduledWidth,
    required double submittedWidth,
    required double actionsWidth,
  }) {
    final worker = workers[row['worker_id']];
    final workerName = (worker?['full_name'] ?? workerLabel(worker)).toString();
    final empId = (worker?['employee_id'] ?? '').toString();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Task
          Expanded(
            flex: 2,
            child: Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Text(
                (row['title'] ?? '').toString(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: ModernAdminPalette.ink,
                ),
              ),
            ),
          ),
          // Worker
          Expanded(
            flex: 3,
            child: Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: ModernAdminPalette.indigoSoft,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Text(
                      _initials(workerName),
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: ModernAdminPalette.indigoDark,
                      ),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          workerName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: ModernAdminPalette.ink,
                          ),
                        ),
                        if (empId.isNotEmpty)
                          Text(
                            empId,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: ModernAdminPalette.inkMuted,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          // Location
          Expanded(
            flex: 3,
            child: Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Text(
                orderLocation(row),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  color: ModernAdminPalette.inkSecondary,
                ),
              ),
            ),
          ),
          // Scheduled
          SizedBox(
            width: scheduledWidth,
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.subtle,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text(
                    malaysiaStamp(row['scheduled_for']),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: ModernAdminPalette.inkSecondary,
                    ),
                  ),
                ),
              ),
            ),
          ),
          // Submitted / Review Result
          SizedBox(
            width: submittedWidth,
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: showingHistory
                    ? Builder(
                        builder: (_) {
                          final isCompleted = row['status'] == 'completed';
                          final note = (row['review_note'] ?? '')
                              .toString()
                              .trim();
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: isCompleted
                                      ? ModernAdminPalette.emeraldSoft
                                      : ModernAdminPalette.amberSoft,
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: isCompleted
                                        ? ModernAdminPalette.emeraldBorder
                                        : ModernAdminPalette.amberBorder,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.circle,
                                      size: 6.5,
                                      color: isCompleted
                                          ? ModernAdminPalette.emerald
                                          : ModernAdminPalette.amber,
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      isCompleted ? 'Approved' : 'Returned',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: isCompleted
                                            ? ModernAdminPalette.emeraldDark
                                            : ModernAdminPalette.amberDark,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (note.isNotEmpty) ...[
                                const SizedBox(height: 3),
                                Text(
                                  note,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: ModernAdminPalette.inkMuted,
                                  ),
                                ),
                              ],
                            ],
                          );
                        },
                      )
                    : Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: ModernAdminPalette.indigoSoft,
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: Text(
                          malaysiaStamp(row['submitted_at']),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: ModernAdminPalette.indigoDark,
                          ),
                        ),
                      ),
              ),
            ),
          ),
          // Review / View Action
          SizedBox(
            width: actionsWidth,
            child: Align(
              alignment: Alignment.centerRight,
              child: showingHistory
                  ? OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: ModernAdminPalette.inkSecondary,
                        backgroundColor: ModernAdminPalette.surface,
                        side: const BorderSide(
                          color: ModernAdminPalette.border,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: () =>
                          open(row['id'] as String, readOnly: true),
                      icon: const Icon(
                        Icons.visibility_outlined,
                        size: 17,
                        color: ModernAdminPalette.indigo,
                      ),
                      label: const Text(
                        'View',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    )
                  : FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        backgroundColor: ModernAdminPalette.indigoSoft,
                        foregroundColor: ModernAdminPalette.indigoDark,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 15,
                          vertical: 11,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: () => open(row['id'] as String),
                      icon: const Icon(Icons.fact_check_outlined, size: 17),
                      label: const Text(
                        'Review',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (selected case final id?) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: ModernAdminPalette.inkSecondary,
                backgroundColor: ModernAdminPalette.surface,
                side: const BorderSide(color: ModernAdminPalette.border),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: close,
              icon: const Icon(
                Icons.arrow_back_rounded,
                size: 17,
                color: ModernAdminPalette.indigo,
              ),
              label: Text(
                showingHistory
                    ? 'Back to Review history'
                    : 'Back to Task approvals',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          AdminLoad(
            submission!,
            (result) => detail(result.$1, result.$2, result.$3, result.$4),
            retry: () => open(id, readOnly: showingHistory),
          ),
        ],
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showingHistory)
            Container(
              margin: const EdgeInsets.only(bottom: 16),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: ModernAdminPalette.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: ModernAdminPalette.border),
              ),
              child: Wrap(
                spacing: 4,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _setHistoryMode(false),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.fact_check_outlined,
                            size: 15,
                            color: ModernAdminPalette.indigo,
                          ),
                          SizedBox(width: 6),
                          Text(
                            'Task approvals',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: ModernAdminPalette.inkSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: 16,
                    color: ModernAdminPalette.inkFaint,
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: ModernAdminPalette.indigoSoft,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text(
                      'History',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: ModernAdminPalette.indigoDark,
                      ),
                    ),
                  ),
                ],
              ),
            ),

          // Modern Hero Header
          SizedBox(
            width: double.infinity,
            child: Wrap(
              spacing: 16,
              runSpacing: 14,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: ModernAdminPalette.indigoSoft,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: ModernAdminPalette.indigoBorder,
                        ),
                      ),
                      child: Icon(
                        showingHistory
                            ? Icons.history_rounded
                            : Icons.fact_check_outlined,
                        color: ModernAdminPalette.indigo,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          showingHistory ? 'Review history' : 'Task approvals',
                          style: const TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.6,
                            color: ModernAdminPalette.ink,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          showingHistory
                              ? 'Previously approved work orders.'
                              : 'Review submitted checklists, QR checks, and visual evidence.',
                          style: const TextStyle(
                            fontSize: 14,
                            color: ModernAdminPalette.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        backgroundColor: ModernAdminPalette.indigoSoft,
                        foregroundColor: ModernAdminPalette.indigoDark,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 14,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: reload,
                      icon: const Icon(Icons.refresh_rounded, size: 19),
                      label: const Text(
                        'Refresh',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                    ),
                    if (showingHistory)
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: ModernAdminPalette.inkSecondary,
                          backgroundColor: ModernAdminPalette.surface,
                          side: const BorderSide(
                            color: ModernAdminPalette.border,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 14,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () => _setHistoryMode(false),
                        icon: const Icon(Icons.arrow_back_rounded, size: 18),
                        label: const Text(
                          'Back to approvals',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                      )
                    else
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: ModernAdminPalette.indigo,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 15,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () => _setHistoryMode(true),
                        icon: const Icon(Icons.history_rounded, size: 19),
                        label: const Text(
                          'History',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),

          // Main Elevated Approvals Card
          Container(
            decoration: BoxDecoration(
              color: ModernAdminPalette.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: ModernAdminPalette.border),
              boxShadow: ModernAdminPalette.cardShadow,
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Queue & Search Toolbar
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 15,
                  ),
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 10,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        showingHistory
                            ? 'Reviewed work orders'
                            : 'Submitted work orders',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: ModernAdminPalette.ink,
                        ),
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 320),
                            child: TextField(
                              controller: _searchController,
                              onChanged: (_) => setState(() {}),
                              onSubmitted: (_) => _applySearch(),
                              style: const TextStyle(
                                fontSize: 13.5,
                                color: ModernAdminPalette.ink,
                              ),
                              decoration: InputDecoration(
                                hintText: 'Search employee name or ID...',
                                hintStyle: const TextStyle(
                                  fontSize: 13.5,
                                  color: ModernAdminPalette.inkFaint,
                                ),
                                prefixIcon: const Icon(
                                  Icons.search_rounded,
                                  size: 19,
                                  color: ModernAdminPalette.inkMuted,
                                ),
                                suffixIcon: _searchController.text.isNotEmpty
                                    ? IconButton(
                                        tooltip: 'Clear search',
                                        onPressed: _clearSearch,
                                        icon: const Icon(
                                          Icons.close_rounded,
                                          size: 17,
                                          color: ModernAdminPalette.inkMuted,
                                        ),
                                      )
                                    : null,
                                filled: true,
                                fillColor: ModernAdminPalette.canvas,
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 11,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(11),
                                  borderSide: const BorderSide(
                                    color: ModernAdminPalette.border,
                                  ),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(11),
                                  borderSide: const BorderSide(
                                    color: ModernAdminPalette.border,
                                  ),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(11),
                                  borderSide: const BorderSide(
                                    color: ModernAdminPalette.indigo,
                                    width: 1.5,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          FilledButton.tonalIcon(
                            style: FilledButton.styleFrom(
                              backgroundColor: ModernAdminPalette.indigoSoft,
                              foregroundColor: ModernAdminPalette.indigoDark,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 15,
                                vertical: 12,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(11),
                              ),
                            ),
                            onPressed: _applySearch,
                            icon: const Icon(Icons.search_rounded, size: 17),
                            label: const Text(
                              'Search',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: ModernAdminPalette.border),
                AdminLoad(listing, (rows) {
                  final visibleRows = rows.take(25).toList();
                  final hasNext = rows.length > 25;
                  final searching = _appliedSearch.isNotEmpty;

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (visibleRows.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 24,
                            vertical: 52,
                          ),
                          child: Center(
                            child: Column(
                              children: [
                                Container(
                                  width: 56,
                                  height: 56,
                                  decoration: BoxDecoration(
                                    color: searching || showingHistory
                                        ? ModernAdminPalette.subtle
                                        : ModernAdminPalette.emeraldSoft,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: searching || showingHistory
                                          ? ModernAdminPalette.border
                                          : ModernAdminPalette.emeraldBorder,
                                    ),
                                  ),
                                  child: Icon(
                                    searching
                                        ? Icons.search_off_rounded
                                        : (showingHistory
                                              ? Icons.history_toggle_off_rounded
                                              : Icons.task_alt_rounded),
                                    size: 28,
                                    color: searching || showingHistory
                                        ? ModernAdminPalette.inkFaint
                                        : ModernAdminPalette.emerald,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  searching
                                      ? 'No matching work orders'
                                      : (showingHistory
                                            ? 'No reviewed tasks yet'
                                            : 'No tasks are awaiting approval'),
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: ModernAdminPalette.ink,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  searching
                                      ? 'No records matched employee "$_appliedSearch".'
                                      : (showingHistory
                                            ? 'Approved and returned work orders will appear here after review.'
                                            : 'Submitted work orders from campus staff will appear here for review.'),
                                  style: const TextStyle(
                                    fontSize: 13,
                                    color: ModernAdminPalette.inkMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      else
                        _buildQueueTable(visibleRows),

                  if (page > 0 || hasNext) ...[
                    const Divider(height: 1, color: ModernAdminPalette.border),
                    Container(
                      color: ModernAdminPalette.canvas,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 12,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: ModernAdminPalette.surface,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: ModernAdminPalette.border,
                              ),
                            ),
                            child: Text(
                              'Page ${page + 1}',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: ModernAdminPalette.inkSecondary,
                              ),
                            ),
                          ),
                          Row(
                            children: [
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor:
                                      ModernAdminPalette.inkSecondary,
                                  side: const BorderSide(
                                    color: ModernAdminPalette.border,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 10,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(9),
                                  ),
                                ),
                                onPressed: page > 0
                                    ? () {
                                        page -= 1;
                                        reload();
                                      }
                                    : null,
                                icon: const Icon(
                                  Icons.chevron_left_rounded,
                                  size: 18,
                                ),
                                label: const Text(
                                  'Previous',
                                  style: TextStyle(fontWeight: FontWeight.w600),
                                ),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor:
                                      ModernAdminPalette.inkSecondary,
                                  side: const BorderSide(
                                    color: ModernAdminPalette.border,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 10,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(9),
                                  ),
                                ),
                                onPressed: hasNext
                                    ? () {
                                        page += 1;
                                        reload();
                                      }
                                    : null,
                                icon: const Icon(
                                  Icons.chevron_right_rounded,
                                  size: 18,
                                ),
                                label: const Text(
                                  'Next',
                                  style: TextStyle(fontWeight: FontWeight.w600),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              );
            }, retry: reload),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ApprovalHeader extends StatelessWidget {
  const _ApprovalHeader(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.7,
      color: ModernAdminPalette.inkMuted,
    ),
  );
}

class _ApproveWorkDialog extends StatefulWidget {
  const _ApproveWorkDialog({
    required this.title,
    required this.worker,
    required this.location,
    required this.onConfirm,
  });

  final String title;
  final String worker;
  final String location;
  final Future<void> Function() onConfirm;

  @override
  State<_ApproveWorkDialog> createState() => _ApproveWorkDialogState();
}

class _ApproveWorkDialogState extends State<_ApproveWorkDialog> {
  bool _busy = false;
  String? _error;

  Future<void> _confirm() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onConfirm();
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = adminError(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: ModernAdminPalette.surface,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 460),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.emeraldSoft,
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(color: ModernAdminPalette.emeraldBorder),
                  ),
                  child: const Icon(
                    Icons.check_circle_outline_rounded,
                    color: ModernAdminPalette.emeraldDark,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 14),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Approve completion?',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                          color: ModernAdminPalette.ink,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Confirm this work order meets quality standards',
                        style: TextStyle(
                          fontSize: 13,
                          color: ModernAdminPalette.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: ModernAdminPalette.subtle,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: ModernAdminPalette.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.title,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: ModernAdminPalette.ink,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${widget.worker} · ${widget.location}',
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: ModernAdminPalette.inkMuted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Mark ${widget.title} as completed? This closes the submission and updates the worker’s completion record.',
              style: const TextStyle(
                fontSize: 13.5,
                color: ModernAdminPalette.inkSecondary,
                height: 1.45,
              ),
            ),
            if (_error case final msg?) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: ModernAdminPalette.roseSoft,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: ModernAdminPalette.roseBorder),
                ),
                child: Text(
                  msg,
                  style: const TextStyle(
                    fontSize: 13,
                    color: ModernAdminPalette.roseDark,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 22),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: ModernAdminPalette.inkMuted,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 13,
                    ),
                  ),
                  onPressed: _busy ? null : () => Navigator.pop(context, false),
                  child: const Text(
                    'Cancel',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: ModernAdminPalette.emerald,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 14,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                  ),
                  onPressed: _busy ? null : _confirm,
                  icon: _busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.check_rounded, size: 18),
                  label: Text(
                    _busy ? 'Approving…' : 'Approve completion',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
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

class _ReturnForChangesDialog extends StatefulWidget {
  const _ReturnForChangesDialog({
    required this.title,
    required this.worker,
    required this.location,
    required this.onConfirm,
  });

  final String title;
  final String worker;
  final String location;
  final Future<void> Function(String feedback) onConfirm;

  @override
  State<_ReturnForChangesDialog> createState() =>
      _ReturnForChangesDialogState();
}

class _ReturnForChangesDialogState extends State<_ReturnForChangesDialog> {
  final _formKey = GlobalKey<FormState>();
  final _feedbackController = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _feedbackController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onConfirm(_feedbackController.text.trim());
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = adminError(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: ModernAdminPalette.surface,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: ModernAdminPalette.amberSoft,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: ModernAdminPalette.amberBorder),
                    ),
                    child: const Icon(
                      Icons.undo_rounded,
                      color: ModernAdminPalette.amberDark,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 14),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Return for changes',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                            color: ModernAdminPalette.ink,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Send rework instructions back to the assigned worker',
                          style: TextStyle(
                            fontSize: 13,
                            color: ModernAdminPalette.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: ModernAdminPalette.subtle,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: ModernAdminPalette.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.title,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: ModernAdminPalette.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${widget.worker} · ${widget.location}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: ModernAdminPalette.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _feedbackController,
                enabled: !_busy,
                minLines: 3,
                maxLines: 5,
                decoration: InputDecoration(
                  labelText: 'Feedback',
                  hintText: 'Explain what needs to be re-checked or re-photographed…',
                  labelStyle: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: ModernAdminPalette.inkMuted,
                  ),
                  hintStyle: const TextStyle(
                    fontSize: 13.5,
                    color: ModernAdminPalette.inkFaint,
                  ),
                  filled: true,
                  fillColor: ModernAdminPalette.subtle,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(
                      color: ModernAdminPalette.border,
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(
                      color: ModernAdminPalette.border,
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(
                      color: ModernAdminPalette.indigo,
                      width: 1.5,
                    ),
                  ),
                ),
                validator: (value) => (value ?? '').trim().isEmpty
                    ? 'Please enter feedback for the worker.'
                    : null,
              ),
              if (_error case final msg?) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.roseSoft,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: ModernAdminPalette.roseBorder),
                  ),
                  child: Text(
                    msg,
                    style: const TextStyle(
                      fontSize: 13,
                      color: ModernAdminPalette.roseDark,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 22),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: ModernAdminPalette.inkMuted,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 13,
                      ),
                    ),
                    onPressed: _busy
                        ? null
                        : () => Navigator.pop(context, false),
                    child: const Text(
                      'Cancel',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: ModernAdminPalette.amber,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 14,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                    onPressed: _busy ? null : _submit,
                    icon: _busy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.undo_rounded, size: 18),
                    label: Text(
                      _busy ? 'Returning…' : 'Return for changes',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _AttitudePenaltyDialog extends StatefulWidget {
  const _AttitudePenaltyDialog({
    required this.title,
    required this.worker,
    required this.onConfirm,
  });

  final String title;
  final String worker;
  final Future<void> Function(String reason) onConfirm;

  @override
  State<_AttitudePenaltyDialog> createState() => _AttitudePenaltyDialogState();
}

class _AttitudePenaltyDialogState extends State<_AttitudePenaltyDialog> {
  final _formKey = GlobalKey<FormState>();
  final _reasonController = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onConfirm(_reasonController.text.trim());
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = adminError(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: ModernAdminPalette.surface,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: ModernAdminPalette.roseSoft,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: ModernAdminPalette.roseBorder),
                    ),
                    child: const Icon(
                      Icons.gavel_rounded,
                      color: ModernAdminPalette.rose,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 14),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Record attitude penalty',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                            color: ModernAdminPalette.ink,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Deduct 2 marks from the worker’s performance this month',
                          style: TextStyle(
                            fontSize: 13,
                            color: ModernAdminPalette.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: ModernAdminPalette.roseSoft,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: ModernAdminPalette.roseBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.worker,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: ModernAdminPalette.roseDark,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Submission · ${widget.title} (-2 marks)',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: ModernAdminPalette.roseDark,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _reasonController,
                enabled: !_busy,
                minLines: 3,
                maxLines: 5,
                decoration: InputDecoration(
                  labelText: 'Reason',
                  hintText: 'State the reason for recording this attitude penalty…',
                  labelStyle: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: ModernAdminPalette.inkMuted,
                  ),
                  hintStyle: const TextStyle(
                    fontSize: 13.5,
                    color: ModernAdminPalette.inkFaint,
                  ),
                  filled: true,
                  fillColor: ModernAdminPalette.subtle,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(
                      color: ModernAdminPalette.border,
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(
                      color: ModernAdminPalette.border,
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(
                      color: ModernAdminPalette.indigo,
                      width: 1.5,
                    ),
                  ),
                ),
                validator: (value) => (value ?? '').trim().isEmpty
                    ? 'Reason is required.'
                    : null,
              ),
              if (_error case final msg?) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.roseSoft,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: ModernAdminPalette.roseBorder),
                  ),
                  child: Text(
                    msg,
                    style: const TextStyle(
                      fontSize: 13,
                      color: ModernAdminPalette.roseDark,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 22),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: ModernAdminPalette.inkMuted,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 13,
                      ),
                    ),
                    onPressed: _busy
                        ? null
                        : () => Navigator.pop(context, false),
                    child: const Text(
                      'Cancel',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: ModernAdminPalette.rose,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 14,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                    onPressed: _busy ? null : _submit,
                    icon: _busy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.gavel_rounded, size: 18),
                    label: Text(
                      _busy ? 'Recording…' : 'Deduct 2 marks',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
