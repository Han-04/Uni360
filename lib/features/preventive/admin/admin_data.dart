import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kDebugMode, kIsWeb;
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/utils/formatters.dart';
import '../../corrective/corrective_repository.dart';

typedef AdminRow = Map<String, dynamic>;
typedef FacilityPage = ({
  List<AdminRow> trail,
  List<AdminRow> rows,
  bool hasNext,
});
typedef ScheduleLocationPage = ({
  List<AdminRow> rows,
  List<String> buildings,
  int total,
});
typedef PickerLocationPage = ({
  List<AdminRow> rows,
  List<String> buildings,
  List<String> categories,
  int total,
});

typedef AdminOverviewDay = ({DateTime day, int scheduled, int completed});

class AdminOverviewSnapshot {
  AdminOverviewSnapshot.fromRow(AdminRow row)
    : today = DateTime.parse(row['today'] as String),
      counts = (row['counts'] as Map).cast<String, int>(),
      taskQueue = adminRows(row['task_queue']),
      leave = row['leave'] as AdminRow?;

  final DateTime today;
  final Map<String, int> counts;
  final List<AdminRow> taskQueue;
  final AdminRow? leave;
}

class AdminOverviewTrend {
  AdminOverviewTrend.fromRow(AdminRow row)
    : buildings = {
        for (final building in adminRows(row['buildings']))
          building['id'] as String: building['name'] as String,
      },
      taskTypes = (row['task_types'] as List? ?? const []).cast<String>(),
      days = [
        for (final day in adminRows(row['days']))
          (
            day: DateTime.parse(day['day'] as String),
            scheduled: day['scheduled'] as int,
            completed: day['completed'] as int,
          ),
      ];

  final Map<String, String> buildings;
  final List<String> taskTypes;
  final List<AdminOverviewDay> days;
}

List<AdminRow> adminRows(Object? value) =>
    (value as List? ?? const []).cast<AdminRow>();

const taskFields =
    'id,title,category,instructions,required_job_role,checklist,is_active,duration_minutes,'
    'cleaning_space_types,cleaning_certification,cleaning_equipment,schedule_frequency,patrol_checkpoints';
const orderFields =
    'id,title,worker_id,scheduled_for,due_at,status,preventive_work_order_target(facility_path)';
const _workerDirectoryPageSize = 25;

String adminError(Object error) => switch (error) {
  PostgrestException(:final code, :final message)
      when ['23514', '23503', '23505', '42501', '22023'].contains(code) =>
    message,
  PostgrestException(:final code) when code?.startsWith('PGRST20') == true =>
    'This page needs the current Uni360 database migrations.',
  FormatException(:final message) => message,
  _ => 'Uni360 could not complete the request. Please try again.',
};

class AdminData {
  const AdminData(this.client);

  final SupabaseClient client;
  CorrectiveRepository get facilityQrRepository => CorrectiveRepository(client);

  SupabaseQueryBuilder table(String name) =>
      client.schema('maintenance_api').from(name);

  Future<List<AdminRow>> plannedWorkerAvailability(
    String workerId,
    DateTime firstDate,
    DateTime endDate,
  ) async => adminRows(
    await client.rpc(
      'admin_planned_worker_availability',
      params: {
        'target_worker': workerId,
        'first_date': isoDate(firstDate),
        'end_date': isoDate(endDate),
      },
    ),
  );

  Future<AdminRow> workerAttendance(String workerId, DateTime date) =>
      client.rpc<AdminRow>(
        'admin_worker_attendance',
        params: {'target_worker': workerId, 'attendance_date': isoDate(date)},
      );

  Future<AdminRow> workerMonthlyPerformance(String workerId, DateTime month) =>
      client.rpc<AdminRow>(
        'admin_worker_monthly_performance',
        params: {'target_worker': workerId, 'month_start': isoDate(month)},
      );

  Future<void> penalizeWorkSubmission(String id, String reason) =>
      client.rpc<void>(
        'admin_penalize_work_submission',
        params: {'target_order': id, 'reason': reason},
      );

  Future<void> updateWorkerAttendance(
    String workerId,
    DateTime date, {
    required String clockIn,
    required String? clockOut,
    required AdminRow original,
  }) async {
    await client.rpc<void>(
      'admin_update_worker_attendance',
      params: {
        'target_worker': workerId,
        'attendance_date': isoDate(date),
        'new_clock_in': clockIn,
        'new_clock_out': clockOut,
        'expected_clock_in': original['clock_in'],
        'expected_clock_out': original['clock_out'],
      },
    );
  }

  Future<AdminOverviewSnapshot> overview() async =>
      AdminOverviewSnapshot.fromRow(
        await client.rpc<AdminRow>('admin_preventive_overview'),
      );

  Future<AdminOverviewTrend> overviewTrend({
    String? buildingId,
    String? taskType,
  }) async => AdminOverviewTrend.fromRow(
    await client.rpc<AdminRow>(
      'admin_preventive_overview_trend',
      params: {'target_building': buildingId, 'task_type': taskType},
    ),
  );

  Future<String> nextWorkerEmployeeId() =>
      _nextEmployeeId(prefix: 'EMP', minDigits: 4, role: 'worker');

  /// Next administrator employee ID following the `AD-001` sequence.
  Future<String> nextAdministratorEmployeeId() =>
      _nextEmployeeId(prefix: 'AD', minDigits: 3, role: 'administrator');

  /// Sets the job role, fixed shift, and repeating workdays on a freshly created worker's profile.
  Future<void> setWorkerProfileScheduleByEmployeeId({
    required String employeeId,
    required String jobRole,
    required String fixedShift,
    required int fixedWorkdays,
  }) async {
    final result = await client.rpc<AdminRow>(
      'list_managed_accounts',
      params: {
        'search_text': employeeId,
        'page_number': 0,
        'active_filter': null,
        'role_filter': 'worker',
      },
    );
    final match = adminRows(result['rows']).where(
      (row) =>
          (row['employee_id'] ?? '').toString().toUpperCase() ==
          employeeId.toUpperCase(),
    );
    if (match.isEmpty) {
      throw const FormatException(
        'Worker created, but the job role and shift could not be saved. Set them in Workforce Management.',
      );
    }
    await table('worker_profile')
        .update({
          'job_role': jobRole,
          'fixed_shift': fixedShift,
          'fixed_workdays': fixedWorkdays,
        })
        .eq('worker_id', match.first['user_id'] as String);
  }

  /// Lists all manageable job roles along with the number of workers currently using each role.
  Future<List<({String name, int workerCount})>> listWorkerJobRoles() async {
    final rows = adminRows(await client.rpc<dynamic>('list_worker_job_roles'));
    return [
      for (final row in rows)
        (
          name: (row['name'] ?? '').toString().trim(),
          workerCount: (row['worker_count'] as num?)?.toInt() ?? 0,
        ),
    ];
  }

  Future<String> addWorkerJobRole(String name) async {
    final result = await client.rpc<dynamic>(
      'add_worker_job_role',
      params: {'role_name': name.trim()},
    );
    return result.toString();
  }

  Future<void> deleteWorkerJobRole(String name) async {
    await client.rpc<void>(
      'delete_worker_job_role',
      params: {'role_name': name.trim()},
    );
  }

  Future<String> _nextEmployeeId({
    required String prefix,
    required int minDigits,
    required String role,
  }) async {
    final pattern = RegExp('^$prefix-(\\d+)\$', caseSensitive: false);
    var maxNumber = 0;
    var minWidth = minDigits;
    const batchSize = 5;

    for (var startPage = 0; startPage < 200; startPage += batchSize) {
      final results = await Future.wait([
        for (var offset = 0; offset < batchSize; offset++)
          client.rpc<AdminRow>(
            'list_managed_accounts',
            params: {
              'search_text': '$prefix-',
              'page_number': startPage + offset,
              'active_filter': null,
              'role_filter': role,
            },
          ),
      ]);
      var reachedEnd = false;
      for (final pageResult in results) {
        for (final row in adminRows(pageResult['rows'])) {
          final raw = (row['employee_id'] ?? '').toString().trim();
          final match = pattern.firstMatch(raw);
          if (match == null) continue;
          final digits = match.group(1)!;
          final number = int.tryParse(digits);
          if (number != null && number > maxNumber) {
            maxNumber = number;
            if (digits.length > minWidth) minWidth = digits.length;
          }
        }
        if (pageResult['hasNext'] != true) {
          reachedEnd = true;
          break;
        }
      }
      if (reachedEnd) break;
    }

    final next = (maxNumber + 1).toString().padLeft(minWidth, '0');
    return '$prefix-$next';
  }

  Future<AdminRow> accounts(String action, AdminRow values) async {
    if ((action == 'activate' || action == 'deactivate') &&
        values['targetRole'] != 'reporter') {
      await client.rpc<void>(
        'set_managed_account_active',
        params: {
          'target_user': values['id'],
          'target_role': values['targetRole'],
          'next_active': action == 'activate',
        },
      );
      return {'ok': true};
    }
    if (action == 'list' && values['targetRole'] != 'reporter') {
      final result = await client.rpc<AdminRow>(
        'list_managed_accounts',
        params: {
          'search_text': values['search'],
          'page_number': values['page'],
          'active_filter': switch (values['status']) {
            'active' => true,
            'inactive' => false,
            _ => null,
          },
          if (values['targetRole'] case final String targetRole)
            'role_filter': targetRole,
        },
      );
      return {
        ...result,
        'rows': await withWorkerPhotoUrls(adminRows(result['rows'])),
      };
    }
    try {
      final payload = {'action': action, ...values};
      final avatar = payload.remove('avatar') as Uint8List?;
      final response = await client.functions.invoke(
        'manage-accounts',
        body: avatar == null
            ? payload
            : payload.map((key, value) => MapEntry(key, value.toString())),
        files: avatar == null
            ? null
            : [MultipartFile.fromBytes('avatar', avatar, filename: 'avatar')],
      );
      return response.data as AdminRow;
    } on FunctionException catch (error) {
      final details = error.details;
      if (details is Map && details['error'] is String) {
        throw FormatException(details['error'] as String);
      }
      rethrow;
    }
  }

  Future<List<AdminRow>> all(
    PostgrestFilterBuilder<PostgrestList> query,
    String order,
    String id,
  ) async {
    const size = 500;
    final rows = <AdminRow>[];
    for (var index = 0; ; index += size) {
      final batch = await query
          .order(order, ascending: true)
          .order(id, ascending: true)
          .range(index, index + size - 1);
      rows.addAll(batch);
      if (batch.length < size) return rows;
    }
  }

  Future<void> write(
    PostgrestFilterBuilder<dynamic> query, [
    String id = 'id',
  ]) async {
    if (await query.select(id).maybeSingle() == null) {
      throw const FormatException(
        'This record has changed or is unavailable. Refresh and try again.',
      );
    }
  }

  Future<FacilityPage> facilityPage(
    List<String> trail,
    String search,
    int page,
  ) async {
    final parentId = trail.lastOrNull;
    final term = search.trim();
    final safePage = page < 0 ? 0 : page;
    final start = safePage * 10;

    var query = table('preventive_facility')
        .select('id,name,parent_id,facility_type,metadata,is_active')
        .eq('is_active', true);
    if (parentId == null) {
      query = query.isFilter('parent_id', null);
    } else {
      query = query.eq('parent_id', parentId);
    }
    if (term.isNotEmpty) {
      query = query.ilike('name', '%$term%');
    }

    final (trailRows, rawRows) = await (
      trail.isEmpty
          ? Future.value(const <dynamic>[])
          : table('preventive_facility')
                .select('id,name,parent_id,facility_type,metadata,is_active')
                .inFilter('id', trail),
      query
          .not('metadata', 'cs', '{"arena_replaced":true}')
          .not('metadata', 'cs', '{"catalog_removed":true}')
          .order('name', ascending: true)
          .order('id', ascending: true)
          .range(start, start + 10),
    ).wait;

    final resolvedTrail = [
      for (final row in adminRows(trailRows))
        {...row, 'effective_active': row['is_active'] == true},
    ];
    final parentEffective = resolvedTrail.every(
      (node) => node['is_active'] == true,
    );
    final candidates = [
      for (final row in adminRows(rawRows))
        if (term.isEmpty || parentEffective)
          {
            ...row,
            'effective_active': row['is_active'] == true && parentEffective,
          },
    ];
    return (
      trail: resolvedTrail,
      rows: candidates.take(10).toList(),
      hasNext: candidates.length > 10,
    );
  }

  Future<({List<AdminRow> rows, Map<dynamic, AdminRow> byId, bool hasNext})>
  deactivatedFacilities(String search, int page) async {
    final term = search.trim();
    final safePage = page < 0 ? 0 : page;
    final start = safePage * 10;

    var query = table('preventive_facility')
        .select('id,name,parent_id,facility_type,metadata,is_active')
        .eq('is_active', false)
        .not('metadata', 'cs', '{"arena_replaced":true}')
        .not('metadata', 'cs', '{"catalog_removed":true}');
    if (term.isNotEmpty) {
      query = query.ilike('name', '%$term%');
    }

    final (rawRows, allNodes) = await (
      query
          .order('name', ascending: true)
          .order('id', ascending: true)
          .range(start, start + 10),
      table('preventive_facility').select('id,name,parent_id,is_active'),
    ).wait;

    final byId = <dynamic, AdminRow>{
      for (final node in adminRows(allNodes)) node['id']: node,
    };
    final candidates = [
      for (final row in adminRows(rawRows)) {...row, 'effective_active': false},
    ];
    return (
      rows: candidates.take(10).toList(),
      byId: byId,
      hasNext: candidates.length > 10,
    );
  }

  Future<Set<String>> facilityBranch(String id) async {
    final rows = await client.rpc<List<dynamic>>(
      'preventive_facility_branch_ids',
      params: {'target_facility': id},
    );
    if (rows.isEmpty) {
      throw const FormatException('This location is no longer available.');
    }
    return rows.cast<String>().toSet();
  }

  Future<ScheduleLocationPage> scheduleLocations({
    required String search,
    required String building,
    required bool toiletsOnly,
    required int page,
    required bool topLevelOnly,
  }) async {
    final result = await client.rpc<AdminRow>(
      'preventive_schedule_locations',
      params: {
        'search_text': search,
        'building_name': building,
        'toilets_only': toiletsOnly,
        'page_number': page,
        'top_level_only': topLevelOnly,
      },
    );
    return (
      rows: adminRows(result['rows']),
      buildings: (result['buildings'] as List).cast<String>(),
      total: result['total'] as int,
    );
  }

  Future<ScheduleLocationPage> cleaningScheduleLocations({
    required List<String> spaceTypes,
    required String search,
    required String building,
    required int? page,
  }) async {
    final result = await client.rpc<AdminRow>(
      'cleaning_schedule_locations',
      params: {
        'space_types': spaceTypes,
        'search_text': search,
        'building_name': building,
        'page_number': page,
      },
    );
    return (
      rows: adminRows(result['rows']),
      buildings: (result['buildings'] as List).cast<String>(),
      total: result['total'] as int,
    );
  }

  Future<PickerLocationPage> preventivePickerLocations({
    required String search,
    required String building,
    required List<String> spaceCategories,
    List<String> allowedSpaceTypes = const [],
    List<String> allowedCategories = const [],
    required int? page,
  }) async {
    final result = await client.rpc<AdminRow>(
      'preventive_picker_locations',
      params: {
        'search_text': search,
        'building_name': building,
        'space_categories': spaceCategories,
        'allowed_space_types': allowedSpaceTypes,
        'allowed_categories': allowedCategories,
        'page_number': page,
      },
    );
    return (
      rows: adminRows(result['rows']),
      buildings: (result['buildings'] as List).cast<String>(),
      categories: (result['categories'] as List).cast<String>(),
      total: result['total'] as int,
    );
  }

  Future<List<AdminRow>> templatesByFrequency(String frequency) async =>
      adminRows(
        await client.rpc(
          'templates_by_frequency',
          params: {'target_frequency': frequency},
        ),
      );

  Future<List<AdminRow>> cleaningTemplates() => all(
    table('preventive_task_definition')
        .select(taskFields)
        .eq('is_active', true)
        .not('cleaning_space_types', 'eq', '{}'),
    'title',
    'id',
  );

  Future<int> saveDailyCleaningSchedules(AdminRow request) =>
      client.rpc<int>('save_daily_cleaning_schedules', params: request);

  Future<AdminRow> createSavedCleaningSchedule(AdminRow request) =>
      client.rpc<AdminRow>('create_saved_cleaning_schedule', params: request);

  Future<AdminRow> fixedCampusCleaningSchedule() =>
      client.rpc<AdminRow>('fixed_campus_cleaning_schedule');

  Future<List<AdminRow>> monthlyMaintenanceRoutines() async =>
      adminRows(await client.rpc('monthly_maintenance_routines'));

  Future<List<AdminRow>> scheduleTemplateOptions(
    String kind, {
    String? scheduleId,
  }) async => adminRows(
    await client.rpc(
      'schedule_template_options',
      params: {'schedule_kind': kind, 'target_schedule': ?scheduleId},
    ),
  );

  Future<List<AdminRow>> monthlyMaintenanceRules(
    String templateId,
    int page,
  ) async => adminRows(
    await client.rpc(
      'monthly_maintenance_rules',
      params: {'target_template': templateId, 'page_number': page},
    ),
  );

  Future<int> fixedPatrolGapCount() =>
      client.rpc<int>('fixed_patrol_gap_count');

  Future<AdminRow> fixedPatrolSummary(String? week) => client.rpc<AdminRow>(
    'fixed_patrol_admin_summary',
    params: {'target_week': week},
  );

  Future<AdminRow> fixedCleaningPublishedWeek() =>
      client.rpc<AdminRow>('fixed_cleaning_published_week');

  Future<List<AdminRow>> fixedCleaningTemplates(String search) async =>
      adminRows(
        await client.rpc(
          'fixed_cleaning_templates',
          params: {'search_query': search},
        ),
      );

  Future<List<AdminRow>> fixedCleaningTemplateRules(
    String templateId,
    String search,
    int page,
  ) async => adminRows(
    await client.rpc(
      'fixed_cleaning_template_rules',
      params: {
        'target_template': templateId,
        'search_query': search,
        'page_number': page,
      },
    ),
  );

  Future<AdminRow> createEventCleaningSchedule(AdminRow request) =>
      client.rpc<AdminRow>('create_event_cleaning_schedule', params: request);

  Future<List<AdminRow>> savedCleaningSchedules(int page) async => adminRows(
    await client.rpc('saved_cleaning_schedules', params: {'page_number': page}),
  );

  Future<List<AdminRow>> savedCleaningRules(
    String scheduleId,
    int page,
  ) async => adminRows(
    await client.rpc(
      'saved_cleaning_schedule_rules',
      params: {'target_schedule': scheduleId, 'page_number': page},
    ),
  );

  Future<AdminRow?> savedCleaningDraft(String scheduleId, DateTime date) =>
      client.rpc<AdminRow?>(
        'saved_cleaning_draft',
        params: {'target_schedule': scheduleId, 'work_date': isoDate(date)},
      );

  Future<List<AdminRow>> savedCleaningDraftRows(
    String draftId,
    String? workerId,
    int page,
  ) async => adminRows(
    await client.rpc(
      'saved_cleaning_draft_rows',
      params: {
        'target_draft': draftId,
        'target_worker': workerId,
        'page_number': page,
      },
    ),
  );

  Future<int> publishSavedCleaningDraft(String draftId) => client.rpc<int>(
    'publish_saved_cleaning_draft',
    params: {'target_draft': draftId},
  );

  Future<List<AdminRow>> cleaningBuildings() => all(
    table('preventive_facility')
        .select('id,name')
        .isFilter('parent_id', null)
        .eq('is_active', true)
        .eq('facility_type', 'building'),
    'name',
    'id',
  );

  Future<AdminRow> generateCleaningDraft(AdminRow scope) =>
      _optimizerRequest(scope);

  Future<AdminRow> generateRoutineDraft(AdminRow scope) =>
      _optimizerRequest(scope, path: 'routine-draft');

  Future<List<AdminRow>> checkRoutineScheduleDuplicates({
    required String scheduleKind,
    required List<String> templateIds,
    required DateTime firstDate,
    required DateTime lastDate,
  }) async => adminRows(
    await client.rpc(
      'check_routine_schedule_duplicates',
      params: {
        'schedule_kind': scheduleKind,
        'template_ids': templateIds,
        'first_date': isoDate(firstDate),
        'last_date': isoDate(lastDate),
      },
    ),
  );

  Future<AdminRow> generateEventDraft(AdminRow scope) =>
      _optimizerRequest(scope, path: 'event-draft');

  Future<AdminRow> publishAdhocRoutineSchedule({
    required String scheduleKind,
    required DateTime firstDate,
    required DateTime lastDate,
    required List<String> templateIds,
    required AdminRow draft,
  }) => client.rpc<AdminRow>(
    'publish_adhoc_routine_schedule',
    params: {
      'schedule_kind': scheduleKind,
      'first_date': isoDate(firstDate),
      'last_date': isoDate(lastDate),
      'template_ids': templateIds,
      'draft': draft,
    },
  );

  Future<AdminRow> publishEventScheduleDraft({
    required String eventName,
    required List<DateTime> eventDates,
    required List<String> templateIds,
    required bool allowOverlap,
    required AdminRow draft,
  }) => client.rpc<AdminRow>(
    'publish_event_schedule_draft',
    params: {
      'event_name': eventName,
      'event_dates': [for (final d in eventDates) isoDate(d)],
      'template_ids': templateIds,
      'allow_overlap': allowOverlap,
      'draft': draft,
    },
  );

  Future<List<AdminRow>> publishedEventSchedules(int page) async => adminRows(
    await client.rpc(
      'list_published_event_schedules',
      params: {'page_number': page},
    ),
  );

  Future<AdminRow?> publishedEventSchedule(String id) => client.rpc<AdminRow?>(
    'get_published_event_schedule',
    params: {'target_event': id},
  );

  Future<List<AdminRow>> routineDrafts(int page) async => adminRows(
    await client.rpc('list_routine_drafts', params: {'page_number': page}),
  );

  Future<AdminRow?> routineDraft(String id) =>
      client.rpc<AdminRow?>('get_routine_draft', params: {'target_draft': id});

  Future<String> saveRoutineDraft(AdminRow scope, AdminRow draft) =>
      client.rpc<String>(
        'save_routine_draft',
        params: {
          'start_date': scope['first_date'],
          'end_date': scope['last_date'],
          'selected_templates': scope['template_ids'],
          'draft': draft,
        },
      );

  Future<int> publishSavedRoutineDraft(String id) => client.rpc<int>(
    'publish_saved_routine_draft',
    params: {'target_draft': id},
  );

  Future<AdminRow> _optimizerRequest(
    AdminRow scope, {
    String path = 'draft',
  }) async {
    const endpoint = String.fromEnvironment('UNI360_CLEANING_OPTIMIZER_URL');
    const localHosts = ['localhost', '127.0.0.1'];
    final localWeb =
        kIsWeb &&
        (Uri.base.scheme == 'http' || Uri.base.scheme == 'https') &&
        localHosts.contains(Uri.base.host);
    final localDesktop =
        !kIsWeb &&
        kDebugMode &&
        const [
          TargetPlatform.windows,
          TargetPlatform.linux,
          TargetPlatform.macOS,
        ].contains(defaultTargetPlatform);
    final url = endpoint.isNotEmpty
        ? Uri.tryParse(endpoint)
        : localWeb || localDesktop
        ? Uri(
            scheme: 'http',
            host: localWeb ? Uri.base.host : '127.0.0.1',
            port: 8765,
            path: '/draft',
          )
        : null;
    if (url == null ||
        !url.hasAuthority ||
        url.userInfo.isNotEmpty ||
        (url.scheme != 'https' &&
            !(url.scheme == 'http' && localHosts.contains(url.host)))) {
      throw const FormatException(
        'Configure the cleaning optimizer service before generating a draft.',
      );
    }
    final token = client.auth.currentSession?.accessToken;
    if (token == null) {
      throw const FormatException(
        'Sign in again to generate the cleaning draft.',
      );
    }
    final http.Response response;
    try {
      response = await http
          .post(
            path == 'draft' ? url : url.resolve(path),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode(scope),
          )
          .timeout(
            path == 'draft'
                ? const Duration(seconds: 45)
                : const Duration(minutes: 5),
          );
    } on http.ClientException {
      throw const FormatException(
        'Could not reach the cleaning optimizer service. Check that it is running and try again.',
      );
    } on TimeoutException {
      throw const FormatException(
        'The cleaning optimizer timed out. Try generating the draft again.',
      );
    }
    final Object? result;
    try {
      result = jsonDecode(response.body);
    } on FormatException {
      throw const FormatException(
        'The cleaning optimizer returned an unexpected response. Check the service URL.',
      );
    }
    if (result is! AdminRow) {
      throw const FormatException(
        'The cleaning optimizer returned an unexpected response.',
      );
    }
    if (response.statusCode != 200) {
      throw FormatException(
        result['message']?.toString() ??
            'Could not generate the cleaning draft.',
      );
    }
    return result;
  }

  Future<int> publishCleaningDraft(AdminRow request) =>
      client.rpc<int>('publish_cleaning_optimizer', params: request);

  Future<List<AdminRow>> allScheduleLocations({
    required String search,
    required String building,
    required bool toiletsOnly,
    required bool topLevelOnly,
  }) => client
      .rpc<List<dynamic>>(
        'preventive_schedule_location_matches',
        params: {
          'search_text': search,
          'building_name': building,
          'toilets_only': toiletsOnly,
          'top_level_only': topLevelOnly,
        },
      )
      .then(adminRows);

  Future<void> saveFacility(AdminRow values, {String? id}) {
    final facilities = table('preventive_facility');
    return write(
      id == null
          ? facilities.insert(values)
          : facilities.update(values).eq('id', id),
    );
  }

  Future<void> deleteFacilityBranch(String id, Set<String> reviewedIds) async {
    await client.rpc<int>(
      'delete_preventive_facility_branch',
      params: {
        'target_facility': id,
        'expected_facilities': reviewedIds.toList(),
      },
    );
  }

  Future<Map<String, List<String>>> taskCategories() async {
    final rows = await all(
      table('preventive_task_category').select('id,name,default_checklist'),
      'name',
      'id',
    );
    return {
      for (final row in rows)
        row['name'] as String: (row['default_checklist'] as List)
            .cast<String>(),
    };
  }

  Future<void> createTaskCategory(String name, List<String> checklist) async {
    try {
      await write(
        table('preventive_task_category')
            .insert({'name': name, 'default_checklist': checklist}),
      );
    } on PostgrestException catch (error) {
      if (error.code == '23505') {
        throw const FormatException(
          'A task category with this name already exists.',
        );
      }
      rethrow;
    }
  }

  Future<void> updateTaskCategory(
    String oldName,
    String newName,
    List<String> checklist,
  ) async {
    await client.rpc<void>(
      'update_preventive_task_category',
      params: {
        'old_name': oldName.trim(),
        'new_name': newName.trim(),
        'checklist': checklist,
      },
    );
  }

  Future<void> deleteTaskCategory(String name) async {
    await client.rpc<void>(
      'delete_preventive_task_category',
      params: {'target_name': name.trim()},
    );
  }

  Future<List<AdminRow>> eligibleWorkersForWorkOrder(String orderId) async =>
      adminRows(
        await client.rpc<dynamic>(
          'admin_eligible_workers_for_work_order',
          params: {'target_order': orderId},
        ),
      );

  Future<void> assignCoverageWorker(String orderId, String workerId) async {
    await client.rpc<void>(
      'admin_assign_coverage_worker',
      params: {'target_order': orderId, 'target_worker': workerId},
    );
  }

  Future<void> saveTaskTemplate(AdminRow values, {String? id}) {
    final templates = table('preventive_task_definition');
    return write(
      id == null
          ? templates.insert(values)
          : templates.update(values).eq('id', id),
    );
  }

  Future<T> withCatalogWorkOrders<T>(
    Future<T> Function(PostgrestFilterBuilder<PostgrestList> query) read, {
    String fields = orderFields,
  }) async {
    final retired = await all(
      table('preventive_facility')
          .select('id')
          .or(
            'metadata->catalog_removed.eq.true,metadata->arena_replaced.eq.true',
          ),
      'id',
      'id',
    );
    final orders = table('preventive_work_order');
    if (retired.isEmpty) {
      return read(orders.select(fields).isFilter('cancelled_at', null));
    }
    final retiredIds = retired.map((row) => row['id'] as String).toList();
    // Keep mixed-location orders at their remaining locations, and preserve
    // orders that originally had no location.
    return read(
      orders
          .select('$fields,has_targets:preventive_work_order_target()')
          .isFilter('cancelled_at', null)
          .not('preventive_work_order_target.facility_id', 'in', retiredIds)
          .or('has_targets.is.null,preventive_work_order_target.not.is.null'),
    );
  }

  PostgrestFilterBuilder<PostgrestList> _overdue(
    PostgrestFilterBuilder<PostgrestList> query,
  ) => query
      .inFilter('status', ['assigned', 'in_progress'])
      .not('worker_id', 'is', null)
      .lt('scheduled_for', midnight(adminToday()));

  Future<void> notifyOverdueWorker(
    String orderId, {
    required String title,
    required String message,
  }) => client.rpc(
    'notify_overdue_worker',
    params: {
      'target_order': orderId,
      'notification_title': title,
      'notification_message': message,
    },
  );

  Future<void> updateWorkOrderStatus(
    String orderId, {
    required String status,
    required String remark,
  }) => client.rpc(
    'admin_update_work_order_status',
    params: {
      'target_order': orderId,
      'next_status': status,
      'status_remark': remark,
    },
  );

  Future<List<AdminRow>> workOrderLocations(String id) async => adminRows(
    await client.rpc(
      'admin_work_order_location_checks',
      params: {'target_order': id},
    ),
  );

  Future<List<AdminRow>> workOrderQrChecks(String id) async => adminRows(
    await client.rpc('work_order_qr_checks', params: {'target_order': id}),
  );

  Future<List<AdminRow>> workOrderPatrolCheckpoints(String id) async =>
      adminRows(
        await client.rpc(
          'work_order_patrol_checkpoints',
          params: {'target_order': id},
        ),
      );

  Future<int> overdueCount() => withCatalogWorkOrders(
    (query) async => (await _overdue(query).limit(1).count()).count,
    fields: 'id,preventive_work_order_target()',
  );

  Future<List<AdminRow>> overdueOrders(
    int page, {
    List<String>? workerIds,
    bool notifiedOnly = false,
  }) async {
    return adminRows(
      await client.rpc<dynamic>(
        'admin_overdue_work_orders',
        params: {
          'page_number': page,
          'notified_only': notifiedOnly,
          'target_workers': workerIds,
        },
      ),
    );
  }

  List<String> matchingWorkerIds(Map<String, AdminRow> workers, String search) {
    final term = search.trim().toLowerCase();
    if (term.isEmpty) return workers.keys.toList();
    return [
      for (final entry in workers.entries)
        if ('${entry.value['full_name'] ?? ''} ${entry.value['employee_id'] ?? ''}'
            .toLowerCase()
            .contains(term))
          entry.key,
    ];
  }

  Future<List<String>> scheduledTaskNames() async =>
      (await client.rpc<List<dynamic>>('admin_scheduled_task_names'))
          .cast<String>();

  Future<List<AdminRow>> overviewScheduledTasksPage(
    DateTime date,
    String search,
    int page,
  ) async => adminRows(
    await client.rpc(
      'admin_overview_scheduled_tasks_page',
      params: {
        'work_date': isoDate(date),
        'search_text': search,
        'page_number': page,
      },
    ),
  );

  Future<List<AdminRow>> scheduledTasksOn(String title, DateTime date) =>
      withCatalogWorkOrders(
        (query) => all(
          query
              .eq('title', title)
              .gte('scheduled_for', midnight(date))
              .lt(
                'scheduled_for',
                midnight(DateTime.utc(date.year, date.month, date.day + 1)),
              ),
          'scheduled_for',
          'id',
        ),
      );

  Future<List<AdminRow>> workers({
    String search = '',
    int page = 0,
    String? jobRole,
    int pageSize = _workerDirectoryPageSize,
  }) async {
    assert(pageSize > 0 && pageSize <= _workerDirectoryPageSize);
    final rows = await client
        .rpc(
          'workforce_directory',
          params: {
            'search_text': search,
            'start_at': page * pageSize,
            'job_role_filter': jobRole,
          },
        )
        .limit(pageSize + 1);
    return adminRows(rows);
  }

  Future<List<String>> workerJobRoles() async =>
      (await client.rpc<List<dynamic>>('workforce_job_roles')).cast<String>();

  Future<List<AdminRow>> workforceSkills() => all(
    client.rpc<PostgrestList>('assigned_workforce_skills'),
    'skill_name',
    'skill_id',
  );

  Future<List<AdminRow>> withWorkerPhotoUrls(List<AdminRow> rows) async {
    final paths = {
      for (final row in rows)
        if (row['profile_photo_path'] case final String path) path,
    };
    if (paths.isEmpty) return rows;

    try {
      final signed = await client.storage
          .from('account-photos')
          .createSignedUrlsResult(paths.toList(), 300);
      final urls = {
        for (final url in signed.whereType<SignedUrlSuccess>())
          url.path: url.signedUrl,
      };
      return [
        for (final row in rows)
          if (urls[row['profile_photo_path']] case final url?)
            {...row, 'profile_photo_url': url}
          else
            row,
      ];
    } on StorageException {
      return rows;
    }
  }

  Future<String?> workerPhotoUrl(String? path) async {
    if (path == null) return null;
    try {
      return await client.storage
          .from('account-photos')
          .createSignedUrl(path, 300);
    } on StorageException {
      return null;
    }
  }

  Future<Map<String, AdminRow>> workerDirectory() async {
    final result = <String, AdminRow>{};
    for (var page = 0; ; page++) {
      final batch = await workers(page: page);
      for (final worker in batch.take(_workerDirectoryPageSize)) {
        result[worker['worker_id'] as String] = worker;
      }
      if (batch.length <= _workerDirectoryPageSize) return result;
    }
  }
}

String workerLabel(AdminRow? row) => row == null
    ? 'Assigned worker'
    : '${row['full_name']} · ${row['employee_id']}';

String orderLocation(AdminRow row) =>
    (adminRows(row['preventive_work_order_target'])
            .map((target) => target['facility_path'] as String)
            .toList()
          ..sort())
        .join(', ');

String orderStatus(AdminRow row) => switch (row['status']) {
  'assigned' || 'in_progress'
      when row['worker_id'] != null &&
          adminDay(row['scheduled_for']).isBefore(adminToday()) =>
    'Overdue',
  'in_progress' => 'In progress',
  'submitted' => 'Awaiting approval',
  'completed' => 'Completed',
  _ => 'Assigned',
};

DateTime malaysiaDateTime(Object value) =>
    DateTime.parse('$value').toUtc().add(const Duration(hours: 8));

DateTime adminToday() {
  final now = DateTime.now().toUtc().add(const Duration(hours: 8));
  return DateTime.utc(now.year, now.month, now.day);
}

DateTime adminDay(Object value) {
  final date = malaysiaDateTime(value);
  return DateTime.utc(date.year, date.month, date.day);
}

String isoDate(DateTime date) => date.toIso8601String().substring(0, 10);
String midnight(DateTime date) => '${isoDate(date)}T00:00:00+08:00';
String malaysiaClock(Object value, {bool includeSeconds = false}) =>
    timeLabel(malaysiaDateTime(value), includeSeconds: includeSeconds);
String malaysiaStamp(Object value, {bool includeSeconds = false}) =>
    '${isoDate(adminDay(value))} · ${malaysiaClock(value, includeSeconds: includeSeconds)}';
String scheduleTime(
  AdminRow row, {
  String start = 'scheduled_for',
  String end = 'due_at',
}) {
  final first = row[start] as String;
  final last = row[end] as String;
  final until = adminDay(first) == adminDay(last)
      ? malaysiaClock(last)
      : malaysiaStamp(last);
  return '${malaysiaClock(first)}–$until';
}
