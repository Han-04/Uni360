import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/assigned_work_repository.dart' show isEvidenceVideo;
import '../data/campus_position.dart';
import '../data/patrol_route.dart';
import '../presentation/widgets/campus_map.dart';
import '../presentation/widgets/work_evidence_video.dart';
import 'admin_data.dart';
import 'admin_patrol_map.dart';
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
  String? selected;
  late var listing = load();
  Future<(AdminRow, List<_Evidence>, PatrolRoute?)>? submission;
  Future<List<AdminRow>>? locations;
  Future<List<AdminRow>>? qrChecks;
  Map<String, AdminRow> workers = {};
  final penalized = <String>{};

  Future<List<AdminRow>> load() async {
    final rows = await data.withCatalogWorkOrders(
      (query) async => query
          .eq('status', 'submitted')
          .order('submitted_at', ascending: true)
          .order('id')
          .range(page * 25, (page + 1) * 25),
      fields: '$orderFields,submitted_at',
    );
    if (rows.isNotEmpty && workers.isEmpty) {
      workers = await data.workerDirectory();
    }
    return rows;
  }

  void reload() {
    final next = load();
    setState(() {
      listing = next;
    });
  }

  Future<(AdminRow, List<_Evidence>, PatrolRoute?)> loadSubmission(
    String id,
  ) async {
    final row = await data.withCatalogWorkOrders(
      (query) async =>
          query.eq('id', id).eq('status', 'submitted').maybeSingle(),
      fields:
          '$orderFields,submitted_at,instructions,checklist,checked_items,worker_notes,location_verified_at,requires_patrol_route,preventive_work_evidence(path,checklist_item_index)',
    );
    if (row == null) {
      throw const FormatException('This task is no longer awaiting review.');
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
    final route = row['requires_patrol_route'] == true
        ? await PatrolRouteRepository(data.client)
              .load(id, row['worker_id'] as String)
        : null;
    return (row, evidence, route);
  }

  void open(String id) => setState(() {
    selected = id;
    submission = loadSubmission(id);
    locations = null;
    qrChecks = null;
  });
  void close() => setState(() {
    selected = null;
    listing = load();
  });

  Future<void> penalize(AdminRow row) async {
    final id = row['id'] as String;
    final saved = await adminForm(
      context,
      'Record attitude penalty',
      {},
      (values, _) => [
        const Text('Deduct 2 marks from the worker’s performance this month.'),
        const SizedBox(height: 12),
        adminText(values, 'reason', 'Reason', required: true, lines: 3),
      ],
      (values) => data.penalizeWorkSubmission(
        id,
        optionalField(values, 'reason') ?? '',
      ),
      action: 'Deduct 2 marks',
      dialogTheme: adminCatalogDialogTheme(context),
      useCommandButton: true,
    );
    if (!saved || !mounted) return;
    setState(() => penalized.add(id));
    adminMessage(context, 'Attitude penalty recorded.');
  }

  Future<void> review(AdminRow row, bool approve) async {
    final action = approve ? 'Approve completion' : 'Return for changes';
    final saved = await adminForm(
      context,
      action,
      {},
      (values, _) => approve
          ? [Text('Mark ${row['title']} as completed?')]
          : [
              adminText(
                values,
                'feedback',
                'Feedback',
                required: true,
                lines: 3,
              ),
            ],
      (values) async {
        await data.client.rpc(
          'review_work_submission',
          params: {
            'target_order': row['id'],
            'approve': approve,
            'feedback': optionalField(values, 'feedback'),
          },
        );
      },
      action: action,
    );
    if (saved && mounted) {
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

  Widget photo(String url, int index) => SizedBox(
    width: 220,
    height: 150,
    child: OutlinedButton(
      onPressed: () => adminDetails(context, 'Evidence photo ${index + 1}', [
        InteractiveViewer(
          child: Image.network(
            url,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => const Text(
              'Could not load this photo. Reopen the submission to retry.',
            ),
          ),
        ),
      ]),
      child: Image.network(
        url,
        fit: BoxFit.contain,
        semanticLabel: 'Evidence photo ${index + 1}',
        errorBuilder: (_, _, _) => const Text('Could not load photo'),
      ),
    ),
  );

  Widget video(String url, int index) => SizedBox(
    width: 220,
    height: 150,
    child: OutlinedButton.icon(
      onPressed: () => adminDetails(context, 'Evidence video ${index + 1}', [
        SizedBox(height: 340, child: WorkEvidenceVideo(url: url)),
      ]),
      icon: const Icon(Icons.play_circle_outline),
      label: Text('Video ${index + 1}'),
    ),
  );

  Widget locationChecks(String id) => AdminSectionCard(
    'Location checks',
    subtitle: 'GPS readings verified on campus · Malaysia time',
    child: AdminLoad(
      locations ??= data.workOrderLocations(id),
      (rows) => AdminTable(
        ['Action', 'Verified', 'GPS accuracy', 'Actions'],
        [for (final row in rows) locationRow(row)],
        empty: 'No GPS readings were saved for this work order.',
        framed: false,
      ),
      retry: () => setState(() => locations = data.workOrderLocations(id)),
    ),
  );

  Widget qrScanReview(String id) => AdminSectionCard(
    'Facility QR checks',
    subtitle: 'Server timestamps · Malaysia time',
    child: AdminLoad(
      qrChecks ??= data.workOrderQrChecks(id),
      (rows) => AdminTable(
        ['Scan order', 'Facility', 'Verified at'],
        [
          for (final row in rows)
            [
              adminCell(row['sequence']),
              adminCell(row['facility_path']),
              if (row['scanned_at'] case final String stamp)
                adminCell(
                  malaysiaDateTime(stamp)
                      .toIso8601String()
                      .substring(0, 19)
                      .replaceFirst('T', ' '),
                )
              else
                const Text('Awaiting scan'),
            ],
        ],
        empty: 'No facility checkpoints are available for this work order.',
        framed: false,
      ),
      retry: () => setState(() => qrChecks = data.workOrderQrChecks(id)),
    ),
  );

  List<Widget> locationRow(AdminRow row) {
    final label = row['event'] == 'start'
        ? 'Task started'
        : 'Submitted for approval';
    final position = CampusPosition(
      (row['latitude'] as num).toDouble(),
      (row['longitude'] as num).toDouble(),
      (row['accuracy'] as num).toDouble(),
      DateTime.parse(row['fix_at'] as String),
    );
    final accuracy = '±${position.accuracy.toStringAsFixed(1)} m';
    return [
      Text(label),
      Text(malaysiaStamp(row['verified_at'])),
      Text(accuracy),
      AdminCommandButton(
        label: 'View map',
        icon: Icons.location_on_outlined,
        onPressed: () => adminDetails(context, label, [
          CampusMap(
            label: 'TAR UMT campus boundary and recorded worker location',
            aspectRatio: 1.55,
            position: position,
            showVerificationBoundary: true,
            dark: Theme.of(context).brightness == Brightness.dark,
          ),
          const SizedBox(height: 12),
          Text(
            '${position.latitude.toStringAsFixed(5)}, '
            '${position.longitude.toStringAsFixed(5)} · $accuracy',
          ),
          TextButton(
            onPressed: () =>
                launchUrl(Uri.https('www.openstreetmap.org', '/copyright')),
            child: const Text('© OpenStreetMap contributors'),
          ),
        ], catalogStyle: true),
      ),
    ];
  }

  Widget detail(AdminRow row, List<_Evidence> evidence, PatrolRoute? route) {
    final checklist = (row['checklist'] as List).cast<String>();
    final checked = (row['checked_items'] as List).cast<int>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AdminHeading(
          row['title'] as String,
          subtitle:
              '${workerLabel(workers[row['worker_id']])} · ${orderLocation(row)}',
          actions: [
            AdminCommandButton(
              label: penalized.contains(row['id'])
                  ? 'Penalty recorded'
                  : 'Record penalty',
              icon: Icons.remove_circle_outline,
              onPressed: penalized.contains(row['id'])
                  ? null
                  : () => penalize(row),
            ),
            OutlinedButton(
              onPressed: () => review(row, false),
              child: const Text('Return for changes'),
            ),
            FilledButton(
              onPressed:
                  evidence.isNotEmpty &&
                      evidence.every((item) => item.url != null)
                  ? () => review(row, true)
                  : null,
              child: const Text('Approve completion'),
            ),
          ],
        ),
        Text('Submitted ${malaysiaStamp(row['submitted_at'])} · Malaysia time'),
        if (row['location_verified_at'] case final String verified)
          Text('Campus location verified ${malaysiaStamp(verified)}'),
        const SizedBox(height: 20),
        locationChecks(row['id'] as String),
        const SizedBox(height: 20),
        qrScanReview(row['id'] as String),
        if (row['requires_patrol_route'] == true) ...[
          const SizedBox(height: 20),
          if (route != null)
            AdminPatrolMap(route: route)
          else
            const Text('No GPS route is available for this patrol.'),
        ],
        const SizedBox(height: 18),
        Text(row['instructions'] as String),
        const SizedBox(height: 18),
        Text('Checklist', style: Theme.of(context).textTheme.titleLarge),
        if (checklist.isEmpty) const Text('This task has no checklist.'),
        for (final (index, item) in checklist.indexed)
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            leading: Icon(
              checked.contains(index)
                  ? Icons.check_circle_outline
                  : Icons.circle_outlined,
            ),
            title: Text(item),
          ),
        if ((row['worker_notes'] as String).isNotEmpty) ...[
          Text('Worker notes', style: Theme.of(context).textTheme.titleLarge),
          Text(row['worker_notes'] as String),
        ],
        const SizedBox(height: 18),
        Text('Evidence', style: Theme.of(context).textTheme.titleLarge),
        if (evidence.isEmpty) const Text('No evidence is available.'),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final (index, item) in evidence.indexed)
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (item.checklistIndex case final checklistIndex?
                      when checklistIndex >= 0 &&
                          checklistIndex < checklist.length)
                    SizedBox(
                      width: 180,
                      child: Text(
                        checklist[checklistIndex],
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                    ),
                  if (item.url case final url?)
                    if (isEvidenceVideo(item.path))
                      video(url, index)
                    else
                      photo(url, index)
                  else
                    const Text(
                      'Could not open an attachment. Reopen this submission to retry.',
                    ),
                ],
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (selected case final id?) ...[
        adminBackAction('Task approvals', close),
        AdminLoad(
          submission!,
          (result) => detail(result.$1, result.$2, result.$3),
          retry: () => open(id),
        ),
      ] else ...[
        AdminHeading(
          'Task approvals',
          subtitle: 'Review the checklist and evidence for submitted work.',
          actions: [AdminCommandButton(label: 'Refresh', onPressed: reload)],
        ),
        AdminLoad(
          listing,
          (rows) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AdminTable(
                [
                  'Task',
                  'Worker',
                  'Location',
                  'Scheduled',
                  'Submitted',
                  'Actions',
                ],
                [
                  for (final row in rows.take(25))
                    [
                      adminCell(row['title']),
                      adminCell(workerLabel(workers[row['worker_id']])),
                      adminCell(orderLocation(row)),
                      adminCell(malaysiaStamp(row['scheduled_for'])),
                      adminCell(malaysiaStamp(row['submitted_at'])),
                      AdminCommandButton(
                        label: 'Review',
                        icon: Icons.fact_check_outlined,
                        onPressed: () => open(row['id'] as String),
                      ),
                    ],
                ],
                empty: 'No tasks are awaiting approval.',
                emptyIllustration: adminEmptyTasksAsset,
                darkHeading: true,
              ),
              AdminPager(
                page: page,
                next: rows.length > 25,
                change: (number) {
                  page = number;
                  reload();
                },
              ),
            ],
          ),
          retry: reload,
        ),
      ],
    ],
  );
}
