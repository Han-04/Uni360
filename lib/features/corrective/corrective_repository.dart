import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

typedef CorrectiveRow = Map<String, dynamic>;

const correctiveCategories = [
  'Plumbing',
  'Electrical',
  'Air conditioning',
  'Lift',
  'Furniture',
  'Building',
  'Pest control',
  'Cleaning',
  'Security',
  'Grounds',
  'Other',
];
const correctiveUrgencies = ['Low', 'Medium', 'High', 'Critical'];
bool correctiveHighPriority(String value) =>
    value == 'High' || value == 'Critical';
bool correctiveIsVideo(String path) =>
    path.endsWith('.mp4') || path.endsWith('.mov');
bool correctiveIsVoice(String path) =>
    path.endsWith('.m4a') || path.endsWith('.webm');

String? reportingQrFacility(String code) {
  final uri = Uri.tryParse(code.trim());
  final id = switch (uri) {
    Uri(scheme: 'uni360-report', :final path) => path,
    Uri(scheme: 'https', :final path, :final queryParameters)
        when path.endsWith('/uni360-reporting') =>
      queryParameters['reportFacility'],
    _ => null,
  };
  return id != null &&
          RegExp(
            r'^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$',
            caseSensitive: false,
          ).hasMatch(id)
      ? id
      : null;
}

String? correctivePhotoAssessment(CorrectiveRow? triage) {
  final observation = triage?['observation'] as String?;
  if (observation != null && observation.trim().isNotEmpty) return observation;
  return switch (triage?['vision_status']) {
    'normal' || 'device_normal' => 'No obvious visible fault in the photo.',
    'unavailable' || 'not_configured' || 'device_unavailable' =>
      'Photo analysis was unavailable. Uni360 used the written description.',
    'unclear' ||
    'device_unclear' => 'The photo was inconclusive. Staff can review it.',
    _ => null,
  };
}

const correctiveStatuses = {
  'reported': 'Awaiting review',
  'needs_info': 'More information needed',
  'inspection': 'Inspection requested',
  'approved': 'Approved for assignment',
  'merged': 'Linked to an existing case',
  'assigned': 'Assigned',
  'acknowledged': 'Acknowledged',
  'checked_in': 'Checked in',
  'in_progress': 'In progress',
  'submitted': 'Evidence submitted',
  'rework': 'Rework required',
  'rejected': 'Rejected',
  'resolved': 'Resolved',
  'escalated': 'Escalated',
  'external': 'External assistance',
  'dismissed': 'Dismissed',
};

const closedCorrectiveStatuses = {
  'resolved',
  'rejected',
  'dismissed',
  'merged',
};

List<CorrectiveRow> correctiveRows(Object? data) =>
    (data as List? ?? const []).cast<CorrectiveRow>();

class CorrectiveIncident {
  CorrectiveIncident(this.data);
  final CorrectiveRow data;

  String get id => data['id'] as String;
  String get reference => 'CM-${data['reference'].toString().padLeft(4, '0')}';
  String get title => data['title'] as String;
  String get facility => data['facility_name'] as String;
  String get facilityId => data['facility_id'] as String;
  String get location => data['location_detail'] as String;
  String get category => data['category'] as String;
  String get urgency => data['urgency'] as String;
  String get status => data['status'] as String;
  String get reporterStatus => status == 'merged'
      ? data['linked_status'] as String? ?? 'reported'
      : status;
  bool get reporterClosed =>
      withdrawn || closedCorrectiveStatuses.contains(reporterStatus);
  String get reporterStatusLabel => status == 'merged' && !withdrawn
      ? correctiveStatuses[reporterStatus] ?? reporterStatus
      : statusLabel;
  String? get repeatOf => data['repeat_of'] as String?;
  List<CorrectiveRow> get revisions => correctiveRows(data['report_revisions']);
  bool get withdrawn => data['withdrawn_at'] != null;
  String get statusLabel => withdrawn
      ? 'Withdrawn'
      : status == 'escalated' && workerId != null
      ? 'Escalation review'
      : correctiveStatuses[status] ?? status;
  bool get archived => data['archived_at'] != null;
  bool get closed => withdrawn || closedCorrectiveStatuses.contains(status);
  bool canEditReport(String? actorId) =>
      actorId != null &&
      actorId == reporterId &&
      !withdrawn &&
      const {'reported', 'needs_info'}.contains(status) &&
      data['approved_at'] == null;
  String get reporter => data['reporter_name'] as String;
  String? get reporterId => data['reporter_id'] as String?;
  bool get fakeReport => data['fake_report_at'] != null;
  bool get verifiedPriority => data['approved_at'] != null;
  int get reportAmount => data['report_amount'] as int? ?? 1;
  String? get worker => data['worker_name'] as String?;
  String? get workerId => data['worker_id'] as String?;
  List<String> get helperIds =>
      (data['helper_ids'] as List? ?? const []).cast<String>();
  List<String> get helperNames =>
      (data['helper_names'] as List? ?? const []).cast<String>();
  String? get assistanceRequestedAt =>
      data['assistance_requested_at'] as String?;
  bool get needsWorkerReview =>
      !archived && !withdrawn && workerId != null &&
      (status == 'escalated' || assistanceRequestedAt != null);
  List<String> get assistanceVoices =>
      (data['assistance_voices'] as List? ?? const []).cast<String>();
  List<String> get escalationVoices =>
      (data['escalation_voices'] as List? ?? const []).cast<String>();
  List<String> get resumeVoices =>
      (data['resume_voices'] as List? ?? const []).cast<String>();
  String? get assistanceDeclineReason =>
      data['assistance_decline_reason'] as String?;
  String? get resumeInstructions => data['resume_instructions'] as String?;
  String? get reportPhoto => data['report_photo'] as String?;
  String? get voicePath => data['voice_path'] as String?;
  List<String> get reportAttachments => {
    ...?(data['report_attachments'] as List?)?.cast<String>(),
    ?reportPhoto,
  }.toList();
  List<String> get priorReportPhotos =>
      (data['prior_report_photos'] as List? ?? const []).cast<String>();
  CorrectiveRow? get triage => data['triage'] as CorrectiveRow?;
  bool get isDemo => triage?['demo_seed'] != null || title.startsWith('[Demo]');
  String? get photoAssessment => correctivePhotoAssessment(triage);
  String? get photoCategory => triage?['photo_category'] as String?;
  String? get photoPriority => triage?['photo_priority'] as String?;
  String get description => data['description'] as String;
  DateTime get created => DateTime.parse(data['created_at'] as String);
  DateTime? get due => DateTime.tryParse('${data['due_at']}');
  DateTime? get target => DateTime.tryParse('${data['target_at']}');
  bool get overdue =>
      !closed && !archived && (target?.isBefore(DateTime.now()) ?? false);
  DateTime? get resolved => DateTime.tryParse('${data['resolved_at']}');
  int get attempt => data['attempt'] as int;
  List<String> get checklist => (data['checklist'] as List).cast<String>();
}

class CorrectiveDetail {
  const CorrectiveDetail(this.incident, this.events, this.visits, this.photos);
  final CorrectiveIncident incident;
  final List<CorrectiveRow> events, visits, photos;

  CorrectiveRow? get visit {
    for (final row in visits) {
      if (row['attempt'] == incident.attempt) return row;
    }
    return null;
  }
}

String correctiveStatusExplanation(CorrectiveIncident incident) {
  if (incident.withdrawn) return 'The reporter withdrew this report.';
  return switch (incident.reporterStatus) {
    'reported' => 'Campus operations will review the report.',
    'needs_info' =>
      'Campus operations asked the reporter for more information.',
    'inspection' => 'An inspection was requested before the next decision.',
    'approved' => 'The report is approved and waiting for a worker.',
    'assigned' || 'acknowledged' => 'A worker has been assigned to the repair.',
    'checked_in' || 'in_progress' => 'The worker is handling the repair.',
    'submitted' => 'The worker submitted evidence for final review.',
    'rework' => 'Campus operations asked the worker to do more work.',
    'resolved' => 'Campus operations verified the completed repair.',
    'escalated' || 'external' => 'Campus operations is arranging further help.',
    'rejected' || 'dismissed' => 'Campus operations closed the case.',
    _ => 'Current status: ${incident.reporterStatusLabel}.',
  };
}

class CorrectiveRepository {
  CorrectiveRepository(this.client, {this._actorId});
  final SupabaseClient client;
  final String? _actorId;
  String? get actorId => _actorId ?? client.auth.currentUser?.id;
  static const _bucket = 'corrective-evidence';
  static const _uuid = Uuid();
  SupabaseQuerySchema get _maintenance => client.schema('maintenance_api');

  String newId() => _uuid.v4();

  Future<CorrectiveRow> catalog() async =>
      await client.rpc('corrective_catalog') as CorrectiveRow;

  Future<String?> helpIntent(String question, List<String> topics) async {
    final response = await client.functions
        .invoke(
          'corrective-assistant',
          body: {'question': question, 'topics': topics},
        )
        .timeout(const Duration(seconds: 15));
    final data = response.data;
    final intent = data is Map ? data['intent'] : null;
    return intent is String && topics.contains(intent) ? intent : null;
  }

  Future<List<CorrectiveRow>> categories() =>
      _maintenance.from('corrective_category').select().order('name');

  Future<void> saveCategory(
    String name,
    CorrectiveRow values, {
    required bool creating,
  }) async {
    final table = _maintenance.from('corrective_category');
    if (creating) {
      await table.insert({'name': name, ...values});
    } else {
      await table.update(values).eq('name', name);
    }
  }

  Future<String> lookupFacility(String qr) async =>
      await client.rpc('corrective_lookup_qr', params: {'code': qr}) as String;

  Future<CorrectiveRow?> reportingLocation(String facilityId) =>
      client.rpc<CorrectiveRow?>(
        'corrective_reporting_qr_location',
        params: {'facility': facilityId},
      );

  Future<void> reporterAction(
    String id,
    String command,
    CorrectiveRow payload,
  ) async {
    await client.rpc(
      'corrective_reporter',
      params: {'target': id, 'command': command, 'payload': payload},
    );
  }

  Future<List<CorrectiveRow>> notifications() => _maintenance
      .from('corrective_notification')
      .select()
      .order('id', ascending: false)
      .limit(100);

  Future<int> unreadNotifications() async => await _maintenance
      .from('corrective_notification')
      .count(CountOption.exact)
      .isFilter('read_at', null);

  Future<int> pendingWorkerReviews() => client
      .from('corrective_incident')
      .count(CountOption.exact)
      .isFilter('archived_at', null)
      .isFilter('withdrawn_at', null)
      .isFilter('triage->>demo_seed', null)
      .not('title', 'like', '[Demo]%')
      .not('worker_id', 'is', null)
      .or('status.eq.escalated,assistance_requested_at.not.is.null');

  Future<void> markRead(int id) async {
    final readAt = await client.rpc<String?>(
      'mark_corrective_notification_read',
      params: {'notification_id': id},
    );
    if (readAt == null) {
      throw const FormatException('This notification is no longer available.');
    }
  }

  Future<List<CorrectiveIncident>> list(
    String actor, {
    bool admin = false,
  }) async {
    final reports = <CorrectiveRow>[];
    if (!admin) await client.rpc<void>('corrective_claim_guest_reports');
    int? before;
    const pageSize = 500;
    while (true) {
      var query = client.from('corrective_incident').select();
      if (!admin) {
        query = query.or(
          'reporter_id.eq.$actor,worker_id.eq.$actor,helper_ids.cs.{$actor}',
        );
      }
      if (before != null) query = query.lt('reference', before);
      final page = await query
          .order('reference', ascending: false)
          .limit(pageSize);
      reports.addAll(page);
      if (page.length < pageSize) break;
      before = page.last['reference'] as int;
    }
    reports.sort(
      (a, b) =>
          (b['updated_at'] as String).compareTo(a['updated_at'] as String),
    );
    final incidents = reports
        .map(CorrectiveIncident.new)
        .where((incident) => !incident.isDemo)
        .toList();
    if (!admin) return incidents;
    final linkedReports = <String, List<CorrectiveIncident>>{};
    for (final report in incidents) {
      if (report.data['merged_into'] case final String primary
          when !report.withdrawn) {
        (linkedReports[primary] ??= []).add(report);
      }
    }
    return incidents
        .map(
          (incident) => CorrectiveIncident({
            ...incident.data,
            'report_amount': 1 + (linkedReports[incident.id]?.length ?? 0),
            'linked_search': [
              for (final linked
                  in linkedReports[incident.id] ?? <CorrectiveIncident>[])
                '${linked.reference} ${linked.title} ${linked.reporter}',
            ].join(' '),
          }),
        )
        .toList();
  }

  RealtimeChannel watch(
    String listener,
    void Function() onChange, {
    String? incidentId,
  }) {
    final channel = client
        .channel('corrective-$listener-${newId()}')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'corrective_incident',
          filter: incidentId == null
              ? null
              : PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'id',
                  value: incidentId,
                ),
          callback: (_) => onChange(),
        );
    final recipientId = _actorId ?? client.auth.currentUser?.id;
    if (incidentId == null && recipientId != null) {
      channel.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'uni360_data',
        table: 'maintenance_activity',
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'recipient_id',
          value: recipientId,
        ),
        callback: (_) => onChange(),
      );
    }
    return channel.subscribe();
  }

  Future<void> unwatch(RealtimeChannel channel) async {
    await client.removeChannel(channel);
  }

  Future<CorrectiveDetail> detail(String id) async {
    final results = await Future.wait([
      client.from('corrective_incident').select().eq('id', id).single(),
      _maintenance
          .from('corrective_event')
          .select()
          .eq('incident_id', id)
          .order('id', ascending: false),
      _maintenance
          .from('corrective_visit')
          .select()
          .eq('incident_id', id)
          .order('attempt', ascending: false),
      _maintenance
          .from('corrective_photo')
          .select()
          .eq('incident_id', id)
          .order('captured_at'),
      _maintenance.from('corrective_position').select().eq('incident_id', id),
    ]);
    final positions = {
      for (final position in correctiveRows(results[4]))
        position['attempt']: position,
    };
    return CorrectiveDetail(
      CorrectiveIncident(results[0] as CorrectiveRow),
      correctiveRows(results[1]),
      [
        for (final visit in correctiveRows(results[2]))
          {...visit, ...?positions[visit['attempt']]},
      ],
      correctiveRows(results[3]),
    );
  }

  Future<CorrectiveRow> adminOptions(String id) async {
    final options = await client.rpc<CorrectiveRow>(
      'corrective_admin_options',
      params: {'target': id},
    );
    final linked = await client
        .from('corrective_incident')
        .count(CountOption.exact)
        .eq('merged_into', id)
        .isFilter('withdrawn_at', null);
    return {...options, 'linked_count': linked};
  }

  Future<void> mergeComparison(String original, String incoming, String note) =>
      client.rpc<void>(
        'corrective_merge_comparison',
        params: {'primary_id': original, 'incoming_id': incoming, 'note': note},
      );

  Future<void> separateComparison(
    String original,
    String incoming,
    String note,
  ) => client.rpc<void>(
    'corrective_separate_comparison',
    params: {'primary_id': original, 'incoming_id': incoming, 'note': note},
  );

  Future<void> action(
    String id,
    String command, {
    bool admin = false,
    CorrectiveRow payload = const {},
  }) async {
    await client.rpc(
      admin ? 'corrective_admin' : 'corrective_worker',
      params: {'target': id, 'command': command, 'payload': payload},
    );
  }

  Future<void> dispatchVoiceAction(
    String id,
    String command,
    Iterable<Uint8List> recordings, {
    bool admin = false,
    String? note,
  }) async {
    final paths = <String>[];
    try {
      for (final bytes in recordings) {
        paths.add(await uploadVoice(id, bytes, dispatch: true));
      }
    } on Exception {
      await Future.wait(paths.map(discardDraft));
      rethrow;
    }
    try {
      await action(
        id,
        command,
        admin: admin,
        payload: {'voice_paths': paths, 'note': ?note},
      );
    } on PostgrestException {
      await Future.wait(paths.map(discardDraft));
      rethrow;
    }
  }

  Future<CorrectiveRow> verifyLocation(
    String id,
    CorrectiveRow position,
  ) async => await client.rpc(
    'corrective_location',
    params: {'target': id, 'payload': position},
  ) as CorrectiveRow;

  Future<CorrectiveRow?> site(String id) => _maintenance
      .from('corrective_site')
      .select()
      .eq('facility_id', id)
      .maybeSingle();

  Future<List<CorrectiveRow>> sites() async =>
      correctiveRows(await client.rpc('corrective_list_sites'));

  Future<void> deleteSite(String id) async {
    await client.rpc('corrective_delete_site', params: {'target': id});
  }

  Future<CorrectiveRow> saveSite(String id, CorrectiveRow payload) async =>
      await client.rpc(
        'corrective_configure_site',
        params: {'target': id, 'payload': payload},
      ) as CorrectiveRow;

  Future<String> photoUrl(String path) =>
      client.storage.from(_bucket).createSignedUrl(path, 90);

  Future<String?> repeatCandidate(CorrectiveRow report) => client.rpc<String?>(
    'corrective_repeat_candidate',
    params: {'payload': report},
  );

  Future<String> report(CorrectiveRow report, {String? photo}) =>
      client.rpc<String>(
        'corrective_report',
        params: {
          'payload': {...report, 'photo': photo},
        },
      );

  Future<CorrectiveRow> inspectReportEvidence(String path) async {
    try {
      final response = await client.functions.invoke(
        'corrective-intake',
        body: {'path': path, 'photo_analysis_provider': 'openrouter'},
      );
      final result = response.data as CorrectiveRow;
      if (result['error'] case final String message) {
        throw CorrectiveException(message);
      }
      return result;
    } on FunctionException catch (error) {
      final details = error.details;
      throw CorrectiveException(
        details is Map && details['error'] is String
            ? details['error'] as String
            : 'Could not check this attachment. Try again.',
      );
    }
  }

  Future<String> reportReceipt(String id) async {
    final row = await client
        .from('corrective_incident')
        .select(
          'reference,category,urgency,status,linked_status,worker_name,triage',
        )
        .eq('id', id)
        .single();
    final reference = 'CM-${row['reference'].toString().padLeft(4, '0')}';
    final status =
        correctiveStatuses[row['status'] == 'merged'
            ? row['linked_status']
            : row['status']] ??
        'Report saved';
    final worker = row['worker_name'] as String?;
    final triage = row['triage'] as CorrectiveRow?;
    final photoCheck = correctivePhotoAssessment(triage);
    return [
      '$reference · ${row['category']} · AI-estimated priority: ${row['urgency']}',
      worker == null ? status : 'Assigned to $worker',
      ?photoCheck,
    ].join('\n');
  }

  Future<String> upload(
    String id,
    Uint8List bytes, {
    required bool report,
    bool video = false,
    bool voice = false,
  }) async {
    final actor = actorId;
    if (actor == null) throw const CorrectiveException('Sign in to continue.');
    if (bytes.length > 10485760) {
      throw const CorrectiveException(
        'Choose an attachment of 10 MB or smaller.',
      );
    }
    final (extension, mimeType) = switch (bytes) {
      [0x1a, 0x45, 0xdf, 0xa3, ...] when voice => ('webm', 'audio/webm'),
      [_, _, _, _, 0x66, 0x74, 0x79, 0x70, 0x71, 0x74, 0x20, 0x20, ...]
          when video =>
        ('mov', 'video/quicktime'),
      [_, _, _, _, 0x66, 0x74, 0x79, 0x70, ...] when voice => (
        'm4a',
        'audio/mp4',
      ),
      [_, _, _, _, 0x66, 0x74, 0x79, 0x70, ...] when video => (
        'mp4',
        'video/mp4',
      ),
      _ when voice => throw const CorrectiveException(
        'Record your voice again.',
      ),
      _ when video => throw const CorrectiveException(
        'Choose an MP4 or MOV video.',
      ),
      [0xff, 0xd8, 0xff, ...] => ('jpg', 'image/jpeg'),
      [0x89, 0x50, 0x4e, 0x47, ...] => ('png', 'image/png'),
      [0x52, 0x49, 0x46, 0x46, _, _, _, _, 0x57, 0x45, 0x42, 0x50, ...] => (
        'webp',
        'image/webp',
      ),
      _ => throw const CorrectiveException(
        'Use a JPEG, PNG or WebP photograph.',
      ),
    };
    final path =
        '$actor/$id/${report ? 'report' : 'work'}/${newId()}.$extension';
    await client.storage
        .from(_bucket)
        .uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(contentType: mimeType),
        );
    return path;
  }

  Future<void> discardDraft(String path) async {
    try {
      await client.storage.from(_bucket).remove([path]);
    } on Exception {
      // The evidence may already have been committed or the device is offline.
    }
  }

  Future<String> uploadVoice(
    String id,
    Uint8List bytes, {
    bool dispatch = false,
  }) async {
    final actor = actorId;
    if (actor == null) throw const CorrectiveException('Sign in to continue.');
    if (bytes.isEmpty || bytes.length > 10485760) {
      throw const CorrectiveException('Record a voice message up to 10 MB.');
    }
    final extension = kIsWeb ? 'webm' : 'm4a';
    final folder = dispatch ? 'dispatch_voice' : 'report';
    final path = '$actor/$id/$folder/${newId()}.$extension';
    await client.storage
        .from(_bucket)
        .uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(
            contentType: kIsWeb ? 'audio/webm' : 'audio/mp4',
          ),
        );
    return path;
  }
}

class CorrectiveException implements Exception {
  const CorrectiveException(this.message);
  final String message;
}

String correctiveError(Object error) => switch (error) {
  CorrectiveException(:final message) => message,
  PostgrestException(code: 'PGRST202' || 'PGRST205' || '42P01') => 'Corrective Maintenance is unavailable. Ask your administrator to apply its Supabase migration.',
  PostgrestException(code: '42501') =>
    'Your account cannot access this record or action.',
  PostgrestException(code: 'P0001', :final message) => message,
  PostgrestException(code: '23514' || '22P02' || '23502') =>
    'Check the required values and try again.',
  StorageException(:final message) =>
    'Could not save or open evidence. $message',
  _ => 'Could not connect to Uni360. Check your connection and try again.',
};
