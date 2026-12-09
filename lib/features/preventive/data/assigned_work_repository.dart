import 'dart:math';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/utils/photo_upload.dart';
import 'campus_position.dart';
import 'patrol_route.dart';

typedef AssignedWorkLoader = Future<List<AssignedWork>> Function(
  String workerId,
  DateTime? date,
);

typedef PatrolRosterLoader = Future<List<PatrolRosterDay>> Function();
typedef PatrolRosterDay = ({
  DateTime date,
  DateTime? starts,
  DateTime? ends,
  DateTime? breakStarts,
  String status,
});

DateTime malaysiaTime(DateTime time) =>
    time.toUtc().add(const Duration(hours: 8));

DateTime malaysiaToday() {
  final now = malaysiaTime(DateTime.now());
  return DateTime(now.year, now.month, now.day);
}

bool isEvidenceVideo(String path) => path.endsWith('.mp4');

typedef AssignedWorkEvidence = ({String path, int? checklistIndex});
typedef FacilityCheck = ({
  String path,
  int position,
  int? sequence,
  DateTime? scannedAt,
});

List<FacilityCheck> facilityChecksFromRows(List<dynamic> rows) => [
  for (final row in rows)
    (
      path: row['facility_path'] as String,
      position: row['checkpoint_position'] as int,
      sequence: row['sequence'] as int?,
      scannedAt: DateTime.tryParse(row['scanned_at']?.toString() ?? ''),
    ),
];

class AssignedWork {
  const AssignedWork({
    required this.id,
    required this.title,
    required this.instructions,
    required this.starts,
    required this.ends,
    required this.locations,
    required this.checklist,
    this.status = AssignedWorkStatus.assigned,
    this.checkedItems = const {},
    this.evidence = const [],
    this.notes = '',
    this.feedback = '',
    this.startedAt,
    this.submittedAt,
    this.requiresPatrolRoute = false,
  });

  final String id, title, instructions;
  final DateTime starts, ends;
  final List<String> locations, checklist;
  final AssignedWorkStatus status;
  final Set<int> checkedItems;
  final List<AssignedWorkEvidence> evidence;
  final String notes, feedback;
  final DateTime? startedAt;
  final DateTime? submittedAt;
  final bool requiresPatrolRoute;

  AssignedWorkStatus get displayStatus {
    final day = DateTime(starts.year, starts.month, starts.day);
    return (status == AssignedWorkStatus.assigned ||
                status == AssignedWorkStatus.inProgress) &&
            day.isBefore(malaysiaToday())
        ? AssignedWorkStatus.overdue
        : status;
  }

  bool get hasCameraEvidence =>
      evidence.any((item) => item.path.split('/').last.startsWith('camera-'));

  bool hasEvidenceFor(int index) =>
      evidence.any((item) => item.checklistIndex == index);

  bool isChecklistItemComplete(int index) =>
      checkedItems.contains(index) &&
      (status != AssignedWorkStatus.inProgress || hasEvidenceFor(index));
}

enum AssignedWorkStatus {
  assigned('assigned', 'Assigned'),
  inProgress('in_progress', 'In progress'),
  overdue('overdue', 'Overdue'),
  submitted('submitted', 'Awaiting approval'),
  completed('completed', 'Completed');

  const AssignedWorkStatus(this.value, this.label);
  final String value, label;
}

abstract interface class AssignedWorkActions {
  Future<AssignedWork> loadOrder(String workerId, String orderId);
  Future<List<FacilityCheck>> facilityChecks(String orderId);
  Future<List<FacilityCheck>> scanFacility(
    String orderId,
    String code,
    CampusPosition position,
  );
  Future<void> start(String orderId, CampusPosition position);
  Future<void> checkItem(String orderId, int index, bool checked);
  Future<void> attachPhoto(
    String workerId,
    String orderId,
    Uint8List bytes, {
    required int? checklistIndex,
    String? replacesPath,
  });
  Future<void> removeEvidence(String workerId, String orderId, String path);
  Future<void> attachVideo(
    String workerId,
    String orderId,
    Uint8List bytes, {
    required int? checklistIndex,
    String? replacesPath,
  });
  Future<void> submit(String orderId, String notes, CampusPosition position);
  Future<String> evidenceUrl(String path);
}

abstract interface class WorkOrderPatrolMapAccess {
  Future<bool> hasCampusPatrolMap(String orderId);
}

class AssignedWorkRepository
    implements AssignedWorkActions, WorkOrderPatrolMapAccess {
  const AssignedWorkRepository(this._client);
  final SupabaseClient _client;

  Future<List<PatrolRosterDay>> loadPatrolRoster() async {
    final week = await _client.rpc<Map<String, dynamic>?>(
      'my_fixed_patrol_week',
    );
    return [
      for (final row in (week?['days'] as List? ?? const []))
        (
          date: DateTime.parse(row['date'] as String),
          starts: DateTime.tryParse(row['starts']?.toString() ?? ''),
          ends: DateTime.tryParse(row['ends']?.toString() ?? ''),
          breakStarts: DateTime.tryParse(row['break_starts']?.toString() ?? ''),
          status: row['status'] as String,
        ),
    ];
  }

  PatrolRouteRepository get patrolRoutes => PatrolRouteRepository(_client);
  static const _fields = '''
    id,title,instructions,checklist,scheduled_for,due_at,status,checked_items,worker_notes,review_note,started_at,submitted_at,requires_patrol_route,
    preventive_work_order_target(facility_path),preventive_work_evidence(path,checklist_item_index)
  ''';
  static const maxEvidenceBytes = 10485760;
  static const _bucket = 'preventive-work-evidence';

  void _requireWorker(String workerId) {
    if (_client.auth.currentUser?.id != workerId) {
      throw StateError('Sign in to view assigned work.');
    }
  }

  PostgrestFilterBuilder<PostgrestList> _orders(String workerId) => _client
      .schema('maintenance_api')
      .from('preventive_work_order')
      .select(_fields)
      .eq('worker_id', workerId)
      .isFilter('cancelled_at', null);

  Future<List<AssignedWork>> load(String workerId, DateTime? date) async {
    _requireWorker(workerId);
    final start = date == null
        ? null
        : DateTime.utc(
            date.year,
            date.month,
            date.day,
          ).subtract(const Duration(hours: 8));
    final result = <AssignedWork>[];
    const pageSize = 250;
    for (var offset = 0; ; offset += pageSize) {
      var query = _orders(workerId);
      if (start != null) {
        query = query
            .gte('scheduled_for', start.toIso8601String())
            .lt(
              'scheduled_for',
              start.add(const Duration(days: 1)).toIso8601String(),
            );
      }
      final rows = await query
          .order('scheduled_for', ascending: true)
          .order('id', ascending: true)
          .range(offset, offset + pageSize - 1);
      _requireWorker(workerId);
      result.addAll(rows.map(_parse));
      if (rows.length < pageSize) return result;
    }
  }

  @override
  Future<AssignedWork> loadOrder(String workerId, String orderId) async {
    _requireWorker(workerId);
    final row = await _orders(workerId).eq('id', orderId).single();
    _requireWorker(workerId);
    return _parse(row);
  }

  AssignedWork _parse(Map<String, dynamic> row) {
    final locations =
        (row['preventive_work_order_target'] as List)
            .map((target) => target['facility_path'] as String)
            .toList()
          ..sort();
    return AssignedWork(
      id: row['id'] as String,
      title: row['title'] as String,
      instructions: row['instructions'] as String,
      starts: malaysiaTime(DateTime.parse(row['scheduled_for'] as String)),
      ends: malaysiaTime(DateTime.parse(row['due_at'] as String)),
      locations: locations,
      checklist: (row['checklist'] as List).cast<String>(),
      status: AssignedWorkStatus.values.firstWhere(
        (status) => status.value == row['status'],
      ),
      checkedItems: (row['checked_items'] as List).cast<int>().toSet(),
      evidence: (row['preventive_work_evidence'] as List)
          .map(
            (item) => (
              path: item['path'] as String,
              checklistIndex: item['checklist_item_index'] as int?,
            ),
          )
          .toList(),
      notes: row['worker_notes'] as String,
      feedback: row['review_note'] as String,
      requiresPatrolRoute: row['requires_patrol_route'] == true,
      startedAt: row['started_at'] == null
          ? null
          : DateTime.parse(row['started_at'] as String),
      submittedAt: row['submitted_at'] == null
          ? null
          : DateTime.parse(row['submitted_at'] as String),
    );
  }

  Future<void> _action(
    String orderId,
    String action, [
    Map<String, dynamic> fields = const {},
  ]) async {
    final status = await _client.rpc<String>(
      'worker_work_order_action',
      params: {'target_order': orderId, 'action': action, ...fields},
    );
    if (status != AssignedWorkStatus.inProgress.value) {
      throw StateError('The work order changed. Refresh it and try again.');
    }
  }

  @override
  Future<List<FacilityCheck>> facilityChecks(String orderId) async =>
      facilityChecksFromRows(
        await _client.rpc<List<dynamic>>(
          'work_order_qr_checks',
          params: {'target_order': orderId},
        ),
      );

  @override
  Future<bool> hasCampusPatrolMap(String orderId) => _client.rpc<bool>(
    'work_order_has_campus_patrol_map',
    params: {'target_order': orderId},
  );

  @override
  Future<List<FacilityCheck>> scanFacility(
    String orderId,
    String code,
    CampusPosition position,
  ) async => facilityChecksFromRows(
    await _client.rpc<List<dynamic>>(
      'scan_work_order_qr',
      params: {
        'target_order': orderId,
        'scanned_code': code,
        'gps_fix': position.toParams(),
      },
    ),
  );

  @override
  Future<void> start(String orderId, CampusPosition position) =>
      _campusAction(orderId, 'start', position);

  @override
  Future<void> checkItem(String orderId, int index, bool checked) =>
      _action(orderId, 'check', {'item_index': index, 'item_checked': checked});

  @override
  Future<void> submit(String orderId, String notes, CampusPosition position) =>
      _campusAction(orderId, 'submit', position, notes: notes);

  Future<void> _campusAction(
    String orderId,
    String action,
    CampusPosition position, {
    String? notes,
  }) async {
    final status = await _client.rpc<String>(
      'preventive_campus_action',
      params: {
        'target_order': orderId,
        'action': action,
        ...position.toParams(),
        'notes': notes,
      },
    );
    final expected = action == 'submit'
        ? AssignedWorkStatus.submitted
        : AssignedWorkStatus.inProgress;
    if (status != expected.value) {
      throw StateError('The work order changed. Refresh and try again.');
    }
  }

  @override
  Future<String> evidenceUrl(String path) =>
      _client.storage.from(_bucket).createSignedUrl(path, 300);

  @override
  Future<void> attachPhoto(
    String workerId,
    String orderId,
    Uint8List bytes, {
    required int? checklistIndex,
    String? replacesPath,
  }) => _attachEvidence(
    workerId,
    orderId,
    bytes,
    video: false,
    checklistIndex: checklistIndex,
    replacesPath: replacesPath,
  );

  @override
  Future<void> removeEvidence(
    String workerId,
    String orderId,
    String path,
  ) async {
    _requireWorker(workerId);
    await _action(orderId, 'remove_evidence', {'evidence_path': path});
    await _discardDetachedFile(workerId, path);
  }

  Future<void> _discardDetachedFile(String workerId, String path) async {
    if (_client.auth.currentUser?.id != workerId) return;
    try {
      await _client.storage.from(_bucket).remove([path]);
    } on Exception {
      // Storage protects files that are still attached to a work order.
    }
  }

  @override
  Future<void> attachVideo(
    String workerId,
    String orderId,
    Uint8List bytes, {
    required int? checklistIndex,
    String? replacesPath,
  }) => _attachEvidence(
    workerId,
    orderId,
    bytes,
    video: true,
    checklistIndex: checklistIndex,
    replacesPath: replacesPath,
  );

  Future<void> _attachEvidence(
    String workerId,
    String orderId,
    Uint8List bytes, {
    required bool video,
    required int? checklistIndex,
    required String? replacesPath,
  }) async {
    _requireWorker(workerId);
    if (bytes.isEmpty || bytes.length > maxEvidenceBytes) {
      throw FormatException(
        video ? 'Record a video up to 10 MB.' : 'Take a photo up to 10 MB.',
      );
    }
    final (extension, mime) = video
        ? _videoUploadType(bytes)
        : photoUploadType(bytes);
    final random = Random.secure();
    final key = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final path = '$workerId/$orderId/camera-$key.$extension';
    final storage = _client.storage.from(_bucket);
    await storage.uploadBinary(
      path,
      bytes,
      fileOptions: FileOptions(contentType: mime, cacheControl: '0'),
    );
    try {
      _requireWorker(workerId);
      await _action(
        orderId,
        replacesPath == null ? 'attach' : 'replace_evidence',
        {
          'evidence_path': path,
          'item_index': checklistIndex,
          // The replacement action uses this input for the previous file path.
          'notes': ?replacesPath,
        },
      );
    } catch (_) {
      await _discardDetachedFile(workerId, path);
      rethrow;
    }
    if (replacesPath != null) {
      await _discardDetachedFile(workerId, replacesPath);
    }
  }
}

(String, String) _videoUploadType(Uint8List bytes) {
  if (bytes.length < 16 || String.fromCharCodes(bytes, 4, 8) != 'ftyp') {
    throw const FormatException('Could not read this clip. Record it again.');
  }
  return ('mp4', 'video/mp4');
}
