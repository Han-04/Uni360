import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uni360/app/uni360_app.dart';
import 'package:uni360/core/widgets/worker_calendar_dialog.dart';
import 'package:uni360/features/corrective/corrective_repository.dart';
import 'package:uni360/features/preventive/admin/admin_approvals.dart';
import 'package:uni360/features/preventive/admin/admin_availability.dart';
import 'package:uni360/features/preventive/admin/admin_catalog.dart';
import 'package:uni360/features/preventive/admin/admin_cleaning_optimizer.dart';
import 'package:uni360/features/preventive/admin/admin_daily_cleaning_schedule.dart';
import 'package:uni360/features/preventive/admin/admin_data.dart';
import 'package:uni360/features/preventive/admin/admin_day_timetable.dart';
import 'package:uni360/features/preventive/admin/admin_location_picker.dart'
    show ModernAdminPalette;
import 'package:uni360/features/preventive/admin/admin_overview_chart.dart';
import 'package:uni360/features/preventive/admin/admin_schedule_review.dart';
import 'package:uni360/features/preventive/admin/admin_scheduling.dart';
import 'package:uni360/features/preventive/admin/admin_widgets.dart';
import 'package:uni360/features/preventive/admin/pointer_hover_fill.dart';
import 'package:uni360/features/preventive/presentation/widgets/assigned_work_status_badge.dart';
import 'package:uni360/features/preventive/presentation/widgets/campus_map.dart';
import 'package:uni360/shared/account/account.dart';
import 'package:uni360/shared/account/presentation/profile_avatar.dart';

import 'support/test_accounts.dart';

class _TestSupabaseClient extends Fake implements SupabaseClient {
  @override
  SupabaseQuerySchema schema(String schema) => _LeaveQuerySchema();
}

class _FacilityScheduleClient extends _TestSupabaseClient {
  final requests = <AdminRow>[];

  @override
  PostgrestFilterBuilder<T> rpc<T>(
    String fn, {
    Map<String, dynamic>? params,
    get = false,
  }) {
    expect(fn, 'review_preventive_range_with_checklist');
    requests.add(params!);
    if (params.containsKey('reviewed')) return _FixtureResponse(1 as T);
    final date = params['first_date'];
    return _FixtureResponse(
      {
        'rows': [
          <String, dynamic>{
            'facility_id': 'building',
            'title': 'Air-conditioner Maintenance',
            'worker_id': 'technician',
            'worker_name': 'Test Technician',
            'employee_id': 'EMP-0046',
            'occurrence': '${date}T08:00:00+08:00',
            'starts': '${date}T08:00:00+08:00',
            'ends': '${date}T08:45:00+08:00',
            'duration_minutes': 45,
            'worked_minutes': 0,
            'booked_before': 0,
            'work_limit': 480,
          },
        ],
        'warnings': [],
      } as T,
    );
  }
}

class _GroupedPatrolClient extends _TestSupabaseClient {
  final requests = <AdminRow>[];

  @override
  PostgrestFilterBuilder<T> rpc<T>(
    String fn, {
    Map<String, dynamic>? params,
    get = false,
  }) {
    expect(fn, 'review_security_patrol_route');
    requests.add(params!);
    if (params.containsKey('reviewed')) {
      return _FixtureResponse({'approved': 1, 'plan_id': 'grouped-plan'} as T);
    }
    final date = params['first_date'];
    return _FixtureResponse(
      {
        'rows': [
          {
            'title': 'Security Patrol',
            'facility': 'Patrol route (2 facilities)',
            'worker_id': 'guard',
            'worker_name': 'Test Guard',
            'employee_id': 'EMP-0031',
            'occurrence': '${date}T08:00:00+08:00',
            'starts': '${date}T08:00:00+08:00',
            'ends': '${date}T09:00:00+08:00',
            'duration_minutes': 60,
            'worked_minutes': 0,
            'booked_before': 0,
            'work_limit': 480,
          },
        ],
        'warnings': [],
      } as T,
    );
  }
}

class _LeaveQuerySchema extends Fake implements SupabaseQuerySchema {
  @override
  SupabaseQueryBuilder from(String table) => switch (table) {
    'worker_leave_request' => _FixtureQuery([]),
    _ => throw ArgumentError.value(table),
  };
}

class _TestFacilityQr extends CorrectiveRepository {
  _TestFacilityQr(super.client);

  @override
  Future<CorrectiveRow?> site(String id) async {
    expect(id, 'new-2');
    return null;
  }
}

class _TestAdministration extends AdminData {
  _TestAdministration({this.emptyLists = false, SupabaseClient? client})
    : super(client ?? _TestSupabaseClient());

  final bool emptyLists;
  final saved = <AdminRow>[];
  final workerPhotos = <String, String>{};
  final createdFacilities = <AdminRow>[];
  Set<String>? deletedFacilities;
  final categories = <String, List<String>>{
    'Toilet Cleaning': ['Clean fixtures'],
  };
  final taskTemplates = <AdminRow>[];
  final trendRequests = <(String?, String?)>[];

  @override
  Future<AdminOverviewSnapshot> overview() async {
    final today = DateTime.utc(2026, 12, 3);
    return AdminOverviewSnapshot.fromRow({
      'today': isoDate(today),
      'counts': {
        'scheduled_today': 6,
        'overdue': 1,
        'awaiting_approval': 2,
        'needs_coverage': 3,
      },
      'task_queue': [
        {
          'kind': 'overdue',
          'title': 'Washroom inspection',
          'location': 'Block D',
          'event_at': '2026-12-02T10:00:00Z',
        },
      ],
    });
  }

  @override
  Future<AdminOverviewTrend> overviewTrend({
    String? buildingId,
    String? taskType,
  }) async {
    trendRequests.add((buildingId, taskType));
    final today = DateTime.utc(2026, 12, 3);
    return AdminOverviewTrend.fromRow({
      'buildings': [
        {'id': 'block-d', 'name': 'Block D'},
      ],
      'task_types': ['Toilet Cleaning'],
      'days': [
        for (var day = 30; day > 0; day--)
          {
            'day': isoDate(today.subtract(Duration(days: day))),
            'scheduled': buildingId != null && taskType != null
                ? 1
                : buildingId != null || taskType != null
                ? 2
                : 3,
            'completed': buildingId == null ? 2 : 1,
          },
      ],
    });
  }

  @override
  SupabaseQueryBuilder table(String name) => _FixtureQuery(switch (name) {
    'preventive_task_plan' => [],
    'preventive_task_definition' when emptyLists => taskTemplates,
    'preventive_task_definition' => [
      {
        'id': 'toilet-cleaning',
        'title': 'Toilet Cleaning',
        'category': 'Cleaning',
        'instructions': 'Clean the fixtures.',
        'checklist': ['Clean fixtures'],
        'duration_minutes': 30,
        'is_active': true,
      },
      {
        'id': 'archived-task',
        'title': 'Archived task',
        'category': 'Inspection',
        'instructions': 'Inspect the facilities.',
        'checklist': ['Check the facilities'],
        'duration_minutes': 30,
        'is_active': false,
      },
    ],
    _ => throw ArgumentError.value(name),
  });

  @override
  Future<Map<String, List<String>>> taskCategories() async => categories;

  @override
  Future<void> createTaskCategory(String name, List<String> checklist) async {
    categories[name] = List.of(checklist);
  }

  @override
  Future<void> saveTaskTemplate(AdminRow values, {String? id}) async {
    if (id == null) {
      taskTemplates.add({...values, 'id': 'new-task', 'is_active': true});
    } else {
      final index = taskTemplates.indexWhere((row) => row['id'] == id);
      taskTemplates[index] = {...taskTemplates[index], ...values};
    }
  }

  @override
  Future<void> saveFacility(AdminRow values, {String? id}) async {
    if (id != null) {
      final index = createdFacilities.indexWhere((row) => row['id'] == id);
      createdFacilities[index] = {...createdFacilities[index], ...values};
      return;
    }
    createdFacilities.add({
      ...values,
      'id': 'new-${createdFacilities.length}',
      'is_active': true,
      'effective_active': true,
    });
  }

  @override
  Future<void> deleteFacilityBranch(String id, Set<String> reviewedIds) async {
    expect(reviewedIds, contains(id));
    deletedFacilities = reviewedIds;
    createdFacilities.removeWhere((row) => reviewedIds.contains(row['id']));
  }

  @override
  Future<AdminRow> accounts(String action, AdminRow values) async {
    if (action == 'create') {
      saved.add({
        'full_name': values['name'],
        'employee_id': values['employeeId'],
        'is_active': true,
        if (values['guardRoster'] != null) 'guardRoster': values['guardRoster'],
      });
      return {};
    }
    if (action == 'edit') {
      final row = saved.singleWhere((row) => row['user_id'] == values['id']);
      row['full_name'] = values['name'];
      if (values['removeAvatar'] == true) row.remove('profile_photo_path');
      return {};
    }
    expect(action, 'list');
    final status = values['status'];
    final search = (values['search'] as String).toLowerCase();
    final page = values['page'] as int;
    final rows = [
      for (final row in saved)
        if ((status == 'all' ||
                (row['is_active'] == true) == (status == 'active')) &&
            _workerMatches(row, search))
          row,
    ];
    return {
      'rows': rows.skip(page * 15).take(15).toList(),
      'hasNext': rows.length > (page + 1) * 15,
    };
  }

  bool _workerMatches(AdminRow row, String term) =>
      (row['full_name'] as String).toLowerCase().contains(term) ||
      (row['employee_id'] as String? ?? '').toLowerCase().contains(term);

  Future<List<AdminRow>> facilities() async => [
    {
      'id': 'building',
      'name': 'Block D',
      'facility_type': 'building',
      'is_active': true,
      'effective_active': true,
    },
    {
      'id': 'floor',
      'parent_id': 'building',
      'name': 'Level 1',
      'facility_type': 'floor',
      'is_active': true,
      'effective_active': true,
    },
    {
      'id': 'toilet',
      'parent_id': 'floor',
      'name': 'Female Toilet',
      'facility_type': 'room',
      'metadata': {'room_type': 'toilet'},
      'is_active': true,
      'effective_active': true,
    },
    ...createdFacilities,
  ];

  @override
  Future<FacilityPage> facilityPage(
    List<String> trail,
    String search,
    int page,
  ) async {
    final all = await facilities();
    final matches = [
      for (final row in all)
        if (row['parent_id'] == trail.lastOrNull &&
            (row['name'] as String).toLowerCase().contains(
              search.toLowerCase(),
            ))
          row,
    ]..sort((a, b) => (a['name'] as String).compareTo(b['name'] as String));
    return (
      trail: all.where((row) => trail.contains(row['id'])).toList(),
      rows: matches.skip(page * 10).take(10).toList(),
      hasNext: matches.length > (page + 1) * 10,
    );
  }

  @override
  Future<Set<String>> facilityBranch(String id) async {
    final all = await facilities();
    final reviewed = <String>{};
    final pending = [id];
    while (pending.isNotEmpty) {
      final parent = pending.removeLast();
      if (reviewed.add(parent)) {
        pending.addAll([
          for (final row in all)
            if (row['parent_id'] == parent) row['id'] as String,
        ]);
      }
    }
    return reviewed;
  }

  Future<List<AdminRow>> _locationChoices(
    bool toiletsOnly,
    bool topLevelOnly,
  ) async {
    final all = await facilities();
    final byId = {for (final row in all) row['id']: row};
    return [
      for (final row in all)
        if (row['effective_active'] == true &&
            (!toiletsOnly || isToilet(row)) &&
            (!topLevelOnly || row['parent_id'] == null))
          {
            'id': row['id'],
            'path': pathFor(row, byId),
            'is_top_level': row['parent_id'] == null,
          },
    ]..sort((a, b) => (a['path'] as String).compareTo(b['path'] as String));
  }

  List<AdminRow> _locationMatches(
    List<AdminRow> all,
    String search,
    String building,
  ) => [
    for (final row in all)
      if ((row['path'] as String).toLowerCase().contains(
            search.toLowerCase(),
          ) &&
          (building.isEmpty ||
              (row['path'] as String).split(' / ').first == building))
        row,
  ];

  @override
  Future<ScheduleLocationPage> scheduleLocations({
    required String search,
    required String building,
    required bool toiletsOnly,
    required int page,
    required bool topLevelOnly,
  }) async {
    final all = await _locationChoices(toiletsOnly, topLevelOnly);
    final matches = _locationMatches(all, search, building);
    return (
      rows: matches.skip(page * 50).take(50).toList(),
      total: matches.length,
      buildings: {
        for (final row in all) (row['path'] as String).split(' / ').first,
      }.toList(),
    );
  }

  @override
  Future<List<AdminRow>> allScheduleLocations({
    required String search,
    required String building,
    required bool toiletsOnly,
    required bool topLevelOnly,
  }) async => _locationMatches(
    await _locationChoices(toiletsOnly, topLevelOnly),
    search,
    building,
  );

  DateTime? reviewDay;

  @override
  Future<List<String>> scheduledTaskNames() async => ['Toilet Cleaning'];

  @override
  Future<int> overdueCount() async => emptyLists ? 0 : 1;

  @override
  Future<int> fixedPatrolGapCount() async => 0;

  @override
  Future<List<AdminRow>> overdueOrders(
    int page, {
    List<String>? workerIds,
    bool notifiedOnly = false,
  }) async => [
    if (!emptyLists)
      for (final row in await scheduledTasksOn(
        'Toilet Cleaning',
        adminToday().subtract(const Duration(days: 1)),
      ))
        {...row, 'title': 'Toilet Cleaning'},
  ];

  @override
  Future<T> withCatalogWorkOrders<T>(
    Future<T> Function(PostgrestFilterBuilder<PostgrestList> query) read, {
    String fields = orderFields,
  }) => read(
    _FixtureResponse([
      if (!emptyLists)
        {
          'id': 'submitted-cleaning',
          'title': 'Toilet Cleaning',
          'worker_id': 'worker',
          'status': 'submitted',
          'scheduled_for': '2026-11-17T11:00:00+08:00',
          'due_at': '2026-11-17T12:00:00+08:00',
          'submitted_at': '2026-11-17T11:45:00+08:00',
          'instructions': 'Clean the fixtures.',
          'checklist': ['Clean fixtures'],
          'checked_items': [0],
          'worker_notes': '',
        },
    ]),
  );

  @override
  Future<AdminRow> workerMonthlyPerformance(
    String workerId,
    DateTime month,
  ) async => {
    'score': 91,
    'late': 1,
    'absences': 0,
    'late_clock_ins': 1,
    'attitude_penalties': 1,
    'penalties': [],
  };

  @override
  Future<void> penalizeWorkSubmission(String id, String reason) async {
    expect(id, 'submitted-cleaning');
    expect(reason, 'Evidence shows a different room.');
  }

  @override
  CorrectiveRepository get facilityQrRepository => _TestFacilityQr(client);

  @override
  Future<List<AdminRow>> workOrderQrChecks(String id) async => [
    {
      'position': 1,
      'sequence': 1,
      'facility_path': 'TARUMT Arena / Ground Floor / T001 - Toilet',
      'scanned_at': '2026-11-17T11:42:16+08:00',
    },
  ];

  @override
  Future<List<AdminRow>> workOrderLocations(String id) async {
    expect(id, 'submitted-cleaning');
    return [
      for (final (event, latitude, time) in [
        ('start', 3.2162, '11:00'),
        ('submit', 3.2163, '11:45'),
      ])
        {
          'event': event,
          'latitude': latitude,
          'longitude': 101.7298,
          'accuracy': 12,
          'fix_at': '2026-11-17T$time:00+08:00',
          'verified_at': '2026-11-17T$time:00+08:00',
        },
    ];
  }

  @override
  Future<List<AdminRow>> scheduledTasksOn(String title, DateTime date) async {
    expect(title, 'Toilet Cleaning');
    reviewDay = date;
    return [
      {
        'worker_id': 'worker',
        'status': 'in_progress',
        'scheduled_for': '${isoDate(date)}T11:00:00+08:00',
        'due_at': '${isoDate(date)}T12:30:00+08:00',
        'preventive_work_order_target': [
          {'facility_path': 'Block D / Level 1 / Female Toilet'},
        ],
      },
    ];
  }

  @override
  Future<Map<String, AdminRow>> workerDirectory() async => {
    'worker': {'full_name': 'Nur Hidayah', 'employee_id': 'EMP-CLEAN-11'},
  };

  @override
  Future<List<String>> workerJobRoles() async => ['Cleaner', 'Gardener'];

  @override
  Future<List<AdminRow>> workers({
    String search = '',
    int page = 0,
    String? jobRole,
    int pageSize = 25,
  }) async {
    final directory = [
      for (final (name, employee, role) in [
        ('Nur Hidayah', 'EMP-CLEAN-11', 'Cleaner'),
        ('Arvind Kumar', 'EMP-GARDEN-01', 'Gardener'),
      ])
        {
          'worker_id': employee,
          'full_name': name,
          'employee_id': employee,
          'job_role': role,
          'profile_photo_url': workerPhotos[employee],
        },
      for (final row in saved)
        if (row.containsKey('job_role')) row,
    ];
    return directory
        .where(
          (row) =>
              (jobRole == null || jobRole == row['job_role']) &&
              _workerMatches(row, search.toLowerCase()),
        )
        .skip(page * pageSize)
        .take(pageSize + 1)
        .toList();
  }
}

class _WorkforceProfileFixture extends _TestAdministration {
  _WorkforceProfileFixture({
    this.availability = const [],
    this.plannedAvailability = const [],
    this.orders = const [],
    this.certifications = const [],
    this.attendance = const {},
  });

  final List<AdminRow> availability;
  final List<AdminRow> plannedAvailability;
  final plannedMonths = <DateTime>[];
  final List<AdminRow> orders;
  final List<AdminRow> certifications;
  AdminRow attendance;
  String? editedWorker;

  @override
  Future<List<AdminRow>> plannedWorkerAvailability(
    String workerId,
    DateTime firstDate,
    DateTime endDate,
  ) async {
    plannedMonths.add(firstDate);
    return plannedAvailability.where((row) {
      final date = adminDay(row['shift_start']!);
      return !date.isBefore(firstDate) && date.isBefore(endDate);
    }).toList();
  }

  @override
  Future<AdminRow> workerAttendance(String workerId, DateTime date) async =>
      attendance;

  @override
  Future<void> updateWorkerAttendance(
    String workerId,
    DateTime date, {
    required String clockIn,
    required String? clockOut,
    required AdminRow original,
  }) async {
    expect(original, attendance);
    editedWorker = workerId;
    attendance = {'clock_in': clockIn, 'clock_out': clockOut};
  }

  @override
  SupabaseQueryBuilder table(String name) => _FixtureQuery(switch (name) {
    'worker_profile' => [
      {
        'job_role': 'Cleaner',
        'employment_status': 'active',
        'current_workload': 0,
        'daily_work_limit_minutes': 480,
      },
    ],
    'worker_availability' => availability,
    'preventive_work_order' => orders,
    'worker_certification' => certifications,
    'worker_skill' || 'preventive_work_completion' => [],
    _ => throw ArgumentError.value(name),
  });
}

class _FixtureQuery extends Fake implements SupabaseQueryBuilder {
  _FixtureQuery(this.rows);

  final PostgrestList rows;

  @override
  PostgrestFilterBuilder<PostgrestList> select([String columns = '*']) =>
      _FixtureResponse(rows);
}

class _FixtureResponse<T> extends Fake implements PostgrestFilterBuilder<T> {
  _FixtureResponse(this.result);

  final T result;

  @override
  PostgrestTransformBuilder<PostgrestMap> single() =>
      _FixtureResponse((result as PostgrestList).single);

  @override
  PostgrestTransformBuilder<PostgrestMap?> maybeSingle() =>
      _FixtureResponse((result as PostgrestList).singleOrNull);

  @override
  Future<U> then<U>(FutureOr<U> Function(T) onValue, {Function? onError}) =>
      Future.value(result).then(onValue, onError: onError);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      switch (invocation.memberName) {
        #eq ||
        #gte ||
        #gt ||
        #lt ||
        #inFilter ||
        #isFilter ||
        #order ||
        #range => this,
        _ => super.noSuchMethod(invocation),
      };
}

Future<void> _enterAdmin(
  WidgetTester tester,
  AccountRole role, {
  AdminData? data,
}) async {
  tester.view.physicalSize = const Size(1440, 960);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    Uni360App(
      accounts: TestAccounts(role: role),
      administration: data ?? _TestAdministration(),
      loadAssignedWork: (_, _) async => [],
    ),
  );
  await tester.pumpAndSettle();
  final button = find.text('Admin login');
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
  expect(find.text('Administrator sign-in'), findsOneWidget);
  await tester.enterText(find.byType(TextFormField).at(0), TestAccounts.email);
  await tester.enterText(
    find.byType(TextFormField).at(1),
    TestAccounts.password,
  );
  await tester.tap(find.text('Sign in'));
  await tester.pumpAndSettle();
}

class _BatchCleaningAdmin extends _TestAdministration {
  AdminRow? routineDraftRequest;
  AdminRow? publishedRoutine;
  final savedRoutines = <String, AdminRow>{};

  @override
  Future<List<AdminRow>> scheduleTemplateOptions(
    String kind, {
    String? scheduleId,
  }) async => switch (kind) {
    'monthly' => [
      {'id': 'ac', 'title': 'Air-conditioner Service'},
      {'id': 'lift', 'title': 'Lift Service'},
    ],
    'event' || 'campus_cleaning' => [
      for (final (id, title, _, _) in defaults) {'id': id, 'title': title},
    ],
    'patrol' => [
      {'id': 'patrol', 'title': 'Security Patrol'},
    ],
    _ => [],
  };

  @override
  Future<AdminRow> generateRoutineDraft(AdminRow scope) async {
    routineDraftRequest = scope;
    return {
      'schedule_kind': scope['schedule_kind'],
      'days': [
        {
          'date': scope['first_date'],
          'revision': 'test-revision',
          'assignments': [
            {
              'title': 'Air-conditioner Service',
              'path': 'TARUMT Arena',
              'worker_name': 'Test Technician',
              'starts': 480,
              'ends': 540,
            },
          ],
          'unassigned': [],
        },
      ],
    };
  }

  @override
  Future<List<AdminRow>> routineDrafts(int page) async =>
      savedRoutines.values.toList();

  @override
  Future<AdminRow?> routineDraft(String id) async => savedRoutines[id];

  @override
  Future<String> saveRoutineDraft(AdminRow scope, AdminRow draft) async {
    const id = 'routine-draft';
    savedRoutines[id] = {
      'id': id,
      ...scope,
      'template_titles': ['Air-conditioner Service', 'Lift Service'],
      'generated_at': '2026-12-07T08:00:00Z',
      'payload': draft,
    };
    return id;
  }

  @override
  Future<int> publishSavedRoutineDraft(String id) async {
    final row = savedRoutines[id]!;
    publishedRoutine = row['payload'] as AdminRow;
    row['published_at'] = '2026-12-07T08:30:00Z';
    return 1;
  }

  bool loseDraftResponse = false;
  static const defaults = [
    ('mop', 'Mop floor', 'stairs', 'Block D / Level 1 / Stairs 1'),
    ('sweep', 'Sweep floor', 'corridor', 'Block D / Level 1 / Corridor 1'),
    ('toilet', 'Toilet Cleaning', 'toilet', 'Block D / Level 1 / Toilet 1'),
  ];

  AdminRow? savedSchedule;
  AdminRow? publishedDraft;
  final drafts = <String, AdminRow>{};
  final draftTasks = <String, List<AdminRow>>{};
  final taskRequests = <(String, String?, int)>[];
  final fixedRuleRequests = <(String, String, int)>[];
  final draftLookups = <(String, String)>[];
  AdminRow publishedWeek = {
    'week_start': '2026-12-07',
    'published_dates': <String>[],
  };

  @override
  Future<AdminRow> fixedCleaningPublishedWeek() async => publishedWeek;

  @override
  Future<List<AdminRow>> fixedCleaningTemplates(String search) async => [
    for (final (id, title, _, path) in defaults)
      if (title.toLowerCase().contains(search.toLowerCase()) ||
          path.toLowerCase().contains(search.toLowerCase()))
        {'template_id': id, 'title': title, 'rule_count': 1},
  ];

  @override
  Future<List<AdminRow>> fixedCleaningTemplateRules(
    String templateId,
    String search,
    int page,
  ) async {
    fixedRuleRequests.add((templateId, search, page));
    return [
      for (final (id, _, _, path) in defaults)
        if (id == templateId) {'facility_path': path, 'is_active': true},
    ];
  }

  @override
  Future<List<AdminRow>> cleaningTemplates() async => [
    for (final (id, title, type, _) in defaults)
      {
        'id': id,
        'title': title,
        'cleaning_space_types': [type],
      },
  ];

  @override
  Future<List<AdminRow>> cleaningBuildings() async => [
    {'id': 'block-d', 'name': 'Block D'},
  ];

  @override
  Future<ScheduleLocationPage> cleaningScheduleLocations({
    required List<String> spaceTypes,
    required String search,
    required String building,
    required int? page,
  }) async => (
    rows: [
      for (final (id, _, type, path) in defaults)
        if (spaceTypes.contains(type))
          {'id': 'space-$id', 'path': path, 'building': 'Block D'},
    ],
    buildings: ['Block D'],
    total: 1,
  );

  @override
  Future<int> saveDailyCleaningSchedules(AdminRow request) async {
    savedSchedule = request;
    return adminRows(request['schedule_templates']).fold<int>(
      0,
      (count, row) =>
          count +
          (row['facility_ids'] as List).length *
              (row['start_times'] as List).length,
    );
  }

  @override
  Future<AdminRow> createSavedCleaningSchedule(AdminRow request) async => {
    'id': 'saved',
    'name': 'Cleaning schedule',
    'count': await saveDailyCleaningSchedules(request),
    'starts_on': request['starts_on'],
  };

  @override
  Future<AdminRow> createEventCleaningSchedule(AdminRow request) async => {
    if (request['event_name'] == 'Campus event' &&
        request['allow_overlap'] != true)
      'conflicts': [
        {
          'event_task': 'Toilet Cleaning',
          'event_start': '14:00:00',
          'event_end': '14:45:00',
          'fixed_task': 'Toilet Cleaning',
          'fixed_start': '14:00:00',
          'fixed_end': '14:45:00',
          'location_count': 1,
        },
      ]
    else ...{
      'id': 'saved',
      'name': request['event_name'],
      'count': await saveDailyCleaningSchedules(request),
      'starts_on': request['event_date'],
    },
  };

  @override
  Future<AdminRow> fixedCampusCleaningSchedule() async => {
    'id': 'fixed',
    'is_fixed': true,
    'name': 'Daily Campus Cleaning Task',
  };

  @override
  Future<List<AdminRow>> monthlyMaintenanceRoutines() async => [
    {
      'id': 'lift-service',
      'name': 'Lift and Escalator Service',
      'asset_count': 5,
      'duration_minutes': 240,
      'required_job_role': 'Facilities Maintenance Technician',
    },
  ];

  @override
  Future<List<AdminRow>> monthlyMaintenanceRules(
    String templateId,
    int page,
  ) async {
    expect((templateId, page), ('lift-service', 0));
    return [
      {
        'path': 'TARUMT Arena / Ground Floor / TAL005 - Lift',
        'starts_on': '2026-12-08',
        'local_time': '08:00:00',
        'duration_minutes': 240,
      },
    ];
  }

  @override
  Future<List<AdminRow>> savedCleaningSchedules(int page) async => [
    {'id': 'legacy', 'name': 'Existing cleaning schedules'},
    {
      'id': 'saved',
      'name': 'Cleaning schedule',
      if (drafts.isNotEmpty) 'work_date': drafts.keys.last,
      if (drafts.isNotEmpty) 'generated_at': drafts.values.last['generated_at'],
    },
  ];

  @override
  Future<List<AdminRow>> savedCleaningRules(
    String scheduleId,
    int page,
  ) async => [];

  @override
  Future<AdminRow?> savedCleaningDraft(String scheduleId, DateTime date) async {
    draftLookups.add((scheduleId, isoDate(date)));
    return drafts[isoDate(date)];
  }

  @override
  Future<List<AdminRow>> savedCleaningDraftRows(
    String draftId,
    String? workerId,
    int page,
  ) async {
    taskRequests.add((draftId, workerId, page));
    return draftTasks[draftId]!
        .where((row) => row['worker_id'] == workerId)
        .skip(page * 25)
        .take(26)
        .toList();
  }

  @override
  Future<AdminRow> generateCleaningDraft(AdminRow scope) async {
    expect(scope['saved_schedule_id'], 'saved');
    expect(scope['template_ids'], unorderedEquals(['mop', 'sweep', 'toilet']));
    final date = scope['work_date'] as String;
    final id = 'draft-$date';
    draftTasks[id] = [
      for (final (index, (id, title, _, path)) in defaults.indexed)
        {
          'task_id': id,
          'worker_id': 'cleaner',
          'worker_name': 'Test Cleaner',
          'title': title,
          'path': path,
          'starts': id == 'toilet' ? 540 : 480 + index * 15,
          'ends': id == 'toilet' ? 585 : 490 + index * 15,
          'travel': index == 0 ? 0 : 5,
        },
      {
        'task_id': 'toilet-afternoon',
        'worker_id': 'cleaner',
        'worker_name': 'Test Cleaner',
        'title': 'Toilet Cleaning',
        'path': 'Block D / Level 1 / Toilet 1',
        'starts': 840,
        'ends': 885,
        'travel': 0,
      },
    ];
    final savedDraft = drafts[date] = {
      'id': id,
      'work_date': date,
      'generated_at': '2026-12-06T06:00:00Z',
      'assignments': 4,
      'unassigned': 0,
      'travel': 10,
      'workers': [
        {
          'worker_id': 'cleaner',
          'worker_name': 'Test Cleaner',
          'tasks': 4,
          'travel': 10,
        },
      ],
    };
    if (loseDraftResponse) {
      throw const FormatException('Could not receive the draft response.');
    }
    return savedDraft;
  }

  @override
  Future<int> publishSavedCleaningDraft(String draftId) async {
    final draft = drafts.values.singleWhere((row) => row['id'] == draftId);
    draft['published_at'] = '2026-12-06T06:30:00Z';
    publishedDraft = {'id': draftId, 'assignments': draftTasks[draftId]};
    return draftTasks[draftId]!.length;
  }
}

class _PagedDailyLocationsAdmin extends _BatchCleaningAdmin {
  final requests = <(String, int?)>[];

  @override
  Future<ScheduleLocationPage> cleaningScheduleLocations({
    required List<String> spaceTypes,
    required String search,
    required String building,
    required int? page,
  }) async {
    requests.add((building, page));
    final results = [
      if (building != 'Block D')
        {'id': 'k', 'path': 'Block K / Corridor 1', 'building': 'Block K'},
      if (building != 'Block K')
        for (var index = 1; index <= 51; index++)
          {
            'id': 'd-$index',
            'path': 'Block D / Corridor $index',
            'building': 'Block D',
          },
    ];
    return (
      rows: page == null ? results : results.skip(page * 50).take(50).toList(),
      buildings: ['Block D', 'Block K'],
      total: results.length,
    );
  }
}

class _PatrolCoverageAdmin extends _TestAdministration {
  @override
  Future<int> fixedPatrolGapCount() async => 1;

  @override
  Future<AdminRow> fixedPatrolSummary(String? week) async => {
    'enabled': true,
    'week': '2026-12-07',
    'rounds': [
      {
        'starts': '2026-12-06T16:00:00Z',
        'reason': 'No eligible guard available',
      },
    ],
  };
}

class _RetryScheduleReviewAdmin extends _TestAdministration {
  int requests = 0;

  @override
  Future<List<String>> scheduledTaskNames() async {
    if (++requests == 1) throw StateError('Temporary request failure');
    return super.scheduledTaskNames();
  }
}

class _OverviewScheduledSearchAdmin extends _TestAdministration {
  final requests = <(DateTime, String, int)>[];

  @override
  Future<List<AdminRow>> overviewScheduledTasksPage(
    DateTime date,
    String search,
    int page,
  ) async {
    requests.add((date, search, page));
    final matches = search == 'K204';
    final row = <String, dynamic>{
      'title': matches ? 'Sweep floor' : 'Toilet Cleaning',
      'scheduled_for': midnight(date),
      'due_at': midnight(date.add(const Duration(days: 1))),
      'status': 'assigned',
      'worker_id': 'test-worker',
      'full_name': 'Test Worker',
      'employee_id': 'EMP-1000',
      'preventive_work_order_target': [
        {'facility_path': matches ? 'Block K / Level 2 / K204' : 'Block D'},
      ],
    };
    return List.filled(search.isEmpty && page == 0 ? 21 : 1, row);
  }
}

void main() {
  testWidgets('Overview scheduled tasks search resets the page', (
    tester,
  ) async {
    final data = _OverviewScheduledSearchAdmin();
    await _enterAdmin(tester, AccountRole.administrator, data: data);
    await tester.tap(find.text('Scheduled today'));
    await tester.pumpAndSettle();
    expect(data.requests.last, (adminToday(), '', 0));
    final next = find.text('Next');
    await tester.ensureVisible(next);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(data.requests.last, (adminToday(), '', 1));

    final field = find.widgetWithText(
      TextField,
      'Search by location, worker, or task',
    );
    await tester.ensureVisible(field);
    await tester.enterText(field, 'K204');
    await tester.tap(find.widgetWithText(AdminCommandButton, 'Search'));
    await tester.pumpAndSettle();
    expect(data.requests.last, (adminToday(), 'K204', 0));
    expect(find.text('Block K / Level 2 / K204'), findsOneWidget);
    expect(find.text('Test Worker · EMP-1000'), findsOneWidget);
    expect(find.text('Toilet Cleaning'), findsNothing);
  });
  testWidgets('Schedule review retry loads names after a failed request', (
    tester,
  ) async {
    final data = _RetryScheduleReviewAdmin();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AdminScheduleReview(data: data, back: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(data.requests, 2);
    expect(find.text('Toilet Cleaning'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
  });
  testWidgets('Admin coverage alert opens the uncovered patrol round', (
    tester,
  ) async {
    await _enterAdmin(
      tester,
      AccountRole.administrator,
      data: _PatrolCoverageAdmin(),
    );
    final alert = find.byTooltip('Security patrol rounds needing coverage');
    expect(alert, findsOneWidget);
    await tester.tap(alert);
    await tester.pumpAndSettle();
    expect(find.text('Fixed Security Patrol'), findsOneWidget);
    expect(find.text('No eligible guard available'), findsOneWidget);
  });
  testWidgets(
    'Daily location select all covers every matching page and keeps selections in other buildings',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final data = _PagedDailyLocationsAdmin();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AdminDailyCleaningSchedule(
                data: data,
                templates: const [
                  {
                    'id': 'sweep',
                    'title': 'Sweep floor',
                    'cleaning_space_types': ['corridor'],
                  },
                ],
                initialDate: adminToday(),
                back: () {},
                onSaved: (_, _) {},
              ),
            ),
          ),
        ),
      );

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.widgetWithText(FilterChip, 'Sweep floor'));
      await tap(find.widgetWithText(CheckboxListTile, 'Block K / Corridor 1'));
      await tap(find.byType(DropdownButton<String>));
      await tap(find.text('Block D').last);
      final all = find.widgetWithText(
        CheckboxListTile,
        'Select all matching locations',
      );
      expect(tester.widget<CheckboxListTile>(all).value, isFalse);
      await tap(all);
      expect(data.requests.last, ('Block D', null));
      expect(find.text('52 fixed locations selected'), findsOneWidget);
      expect(tester.widget<CheckboxListTile>(all).value, isTrue);
      await tap(find.widgetWithText(TextButton, 'Next'));
      final last = find.widgetWithText(
        CheckboxListTile,
        'Block D / Corridor 51',
      );
      expect(tester.widget<CheckboxListTile>(last).value, isTrue);
      await tap(all);
      expect(find.text('1 fixed locations selected'), findsOneWidget);
      expect(tester.widget<CheckboxListTile>(all).value, isFalse);
      expect(tester.widget<CheckboxListTile>(last).value, isFalse);
      await tap(find.widgetWithText(AdminCommandButton, 'Save daily schedule'));
      expect(data.savedSchedule?['schedule_templates'], [
        {
          'template_id': 'sweep',
          'facility_ids': ['k'],
          'start_times': ['08:00'],
        },
      ]);
    },
  );

  testWidgets(
    'Admin can view the fixed schedule and publish an event separately',
    (tester) async {
      final data = _BatchCleaningAdmin();
      await _enterAdmin(tester, AccountRole.administrator, data: data);
      final templatesTab = find.text('Task Template');
      final scheduleTab = find.text('Auto Schedule Task');
      expect(
        tester.getTopLeft(scheduleTab).dy,
        greaterThan(tester.getTopLeft(templatesTab).dy),
      );
      await tester.tap(scheduleTab);
      await tester.pumpAndSettle();

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      expect(find.text('Routine Task'), findsOneWidget);
      expect(find.text('Saved Event Schedule'), findsOneWidget);
      expect(find.text('Shared equipment'), findsNothing);
      final fixedActions = find.widgetWithText(AdminCommandButton, 'View');
      expect(fixedActions, findsNothing);
      await tap(find.widgetWithText(AdminCommandButton, 'Routine settings'));
      expect(fixedActions, findsNWidgets(3));
      await tap(fixedActions.last);
      expect(find.text('Lift and Escalator Service'), findsOneWidget);
      expect(
        find.text('TARUMT Arena / Ground Floor / TAL005 - Lift'),
        findsOneWidget,
      );
      await tap(find.widgetWithText(TextButton, 'Routine settings'));
      await tap(fixedActions.first);
      expect(find.text('Daily Campus Cleaning Task'), findsOneWidget);
      final fixedTable = find.ancestor(
        of: find.widgetWithText(TextButton, 'Mop floor'),
        matching: find.byType(DataTable),
      );
      expect(tester.widget<DataTable>(fixedTable).rows, hasLength(3));
      expect(data.fixedRuleRequests, isEmpty);
      await tap(find.text('Mop floor'));
      expect(data.fixedRuleRequests, [('mop', '', 0)]);
      expect(tester.widget<DataTable>(fixedTable).rows, hasLength(4));
      expect(
        find.descendant(
          of: fixedTable,
          matching: find.text('Block D / Level 1 / Stairs 1'),
        ),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextField), 'Corridor');
      await tap(find.widgetWithText(AdminCommandButton, 'Search'));
      expect(find.text('Mop floor'), findsNothing);
      expect(find.text('Sweep floor'), findsOneWidget);
      expect(data.fixedRuleRequests, hasLength(1));
      await tap(find.text('Sweep floor'));
      expect(data.fixedRuleRequests.last, ('sweep', 'Corridor', 0));
      expect(find.text('Block D / Level 1 / Corridor 1'), findsOneWidget);
      expect(find.text('Generate draft'), findsNothing);
      expect(find.text('Publish assignments'), findsNothing);
      await tap(find.widgetWithText(TextButton, 'Routine settings'));
      await tap(find.widgetWithText(TextButton, 'Auto Schedule Task'));

      final create = find.widgetWithText(
        AdminCommandButton,
        'Add event schedule',
      );
      await tap(create);
      expect(find.text('Add event cleaning schedule'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Event name'),
        'Campus event',
      );
      await tester.pumpAndSettle();
      final save = find.widgetWithText(
        AdminCommandButton,
        'Save event schedule',
      );
      for (final (_, title, _, path) in _BatchCleaningAdmin.defaults) {
        await tap(find.widgetWithText(FilterChip, title));
        expect(tester.widget<AdminCommandButton>(save).onPressed, isNull);
        await tap(find.widgetWithText(CheckboxListTile, path));
      }
      expect(
        find.text('Exact start times for Toilet Cleaning'),
        findsOneWidget,
      );
      await tap(find.widgetWithText(OutlinedButton, '8:00 AM'));
      final picker = find.byType(TimePickerDialog);
      final timeFields = find.descendant(
        of: picker,
        matching: find.byType(TextField),
      );
      await tester.enterText(timeFields.first, '9');
      await tap(find.descendant(of: picker, matching: find.text('OK')));
      await tap(find.widgetWithText(AdminCommandButton, 'Add time'));
      await tester.enterText(timeFields.first, '2');
      await tap(find.descendant(of: picker, matching: find.text('PM')));
      await tap(find.descendant(of: picker, matching: find.text('OK')));
      expect(find.widgetWithText(OutlinedButton, '9:00 AM'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, '2:00 PM'), findsOneWidget);
      await tap(save);
      expect(find.text('Cleaning time conflict'), findsOneWidget);
      expect(find.textContaining('2:00 PM–2:45 PM'), findsOneWidget);
      await tap(find.text('Edit times'));
      expect(data.savedSchedule, isNull);
      await tap(save);
      await tap(find.text('Schedule Anyway'));
      expect(data.savedSchedule?['allow_overlap'], isTrue);
      expect(data.savedSchedule?['schedule_templates'], [
        for (final (id, _, _, _) in _BatchCleaningAdmin.defaults)
          {
            'template_id': id,
            'facility_ids': ['space-$id'],
            'start_times': id == 'toilet' ? ['09:00', '14:00'] : ['08:00'],
          },
      ]);
      expect(data.publishedDraft, isNull);
      for (final (_, title, _, _) in _BatchCleaningAdmin.defaults) {
        await tap(find.widgetWithText(FilterChip, title));
      }
      data.loseDraftResponse = true;
      await tap(find.widgetWithText(AdminCommandButton, 'Generate draft'));
      expect(find.textContaining('4 assignments · 1 worker'), findsOneWidget);
      expect(find.text('Could not receive the draft response.'), findsNothing);
      expect(data.publishedDraft, isNull);
      final lookupsAfterRecovery = data.draftLookups.length;
      data.loseDraftResponse = false;
      await tap(find.widgetWithText(AdminCommandButton, 'Generate draft'));
      expect(find.textContaining('4 assignments · 1 worker'), findsOneWidget);
      expect(data.draftLookups, hasLength(lookupsAfterRecovery));
      await tap(find.widgetWithText(AdminCommandButton, 'Publish assignments'));
      await tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(FilledButton, 'Publish assignments'),
        ),
      );
      expect(data.publishedDraft?['id'], 'draft-${isoDate(adminToday())}');
      expect(adminRows(data.publishedDraft?['assignments']), hasLength(4));
    },
  );

  testWidgets(
    'Fixed weekly calendar enables published dates and rolls to the next week',
    (tester) async {
      final data = _BatchCleaningAdmin();
      await _enterAdmin(tester, AccountRole.administrator, data: data);
      await tester.tap(find.text('Auto Schedule Task'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(AdminCommandButton, 'Routine settings'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(AdminCommandButton, 'View').first);
      await tester.pumpAndSettle();

      final calendar = find.byType(CalendarDatePicker);
      CalendarDatePicker picker() =>
          tester.widget<CalendarDatePicker>(calendar);
      expect(data.draftLookups, isEmpty);
      expect(picker().selectableDayPredicate!(DateTime(2026, 12, 7)), isFalse);

      Future<void> refresh() async {
        final button = find.text('Refresh week');
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
      }

      data.publishedWeek = {
        'week_start': '2026-12-07',
        'published_dates': ['2026-12-07', '2026-12-08'],
      };
      await refresh();
      final selectable = picker().selectableDayPredicate!;
      expect(selectable(DateTime(2026, 12, 7)), isTrue);
      expect(selectable(DateTime(2026, 12, 8)), isTrue);
      expect(selectable(DateTime(2026, 12, 9)), isFalse);
      expect(selectable(DateTime(2026, 12, 13)), isFalse);
      expect(selectable(DateTime(2026, 12, 14)), isFalse);
      picker().onDateChanged(DateTime(2026, 12, 8));
      await tester.pumpAndSettle();
      expect(data.draftLookups.last, ('fixed', '2026-12-08'));

      data.publishedWeek = {
        'week_start': '2026-12-14',
        'published_dates': ['2026-12-14'],
      };
      await refresh();
      expect(picker().selectableDayPredicate!(DateTime(2026, 12, 7)), isFalse);
      expect(picker().selectableDayPredicate!(DateTime(2026, 12, 14)), isTrue);
      expect(data.draftLookups.last, ('fixed', '2026-12-14'));
    },
  );

  testWidgets('Admin reviews a routine draft before publishing it', (
    tester,
  ) async {
    final data = _BatchCleaningAdmin();
    await _enterAdmin(tester, AccountRole.administrator, data: data);
    await tester.tap(find.text('Auto Schedule Task'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AdminCommandButton, 'View'), findsNothing);
    await tester.tap(
      find.widgetWithText(AdminCommandButton, 'Generate routine schedule'),
    );
    await tester.pumpAndSettle();
    final generate = find.widgetWithText(AdminCommandButton, 'Generate draft');
    expect(tester.widget<AdminCommandButton>(generate).onPressed, isNull);
    await tester.tap(
      find.widgetWithText(FilterChip, 'Air-conditioner Service'),
    );
    await tester.tap(find.widgetWithText(FilterChip, 'Lift Service'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(AdminCommandButton, 'Generate draft'));
    await tester.pumpAndSettle();
    expect(data.routineDraftRequest?['schedule_kind'], 'monthly');
    expect(data.routineDraftRequest?['template_ids'], ['ac', 'lift']);
    expect(find.text('1 assignments · 0 unassigned'), findsOneWidget);
    expect(data.publishedRoutine, isNull);
    expect(find.text('Draft saved under Routine Task.'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, 'Auto Schedule Task'));
    await tester.pumpAndSettle();
    expect(find.text('Draft'), findsOneWidget);
    await tester.tap(find.text('Overview').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Auto Schedule Task').first);
    await tester.pumpAndSettle();
    final viewDraft = find.widgetWithText(AdminCommandButton, 'View');
    await tester.ensureVisible(viewDraft);
    await tester.tap(viewDraft);
    await tester.pumpAndSettle();
    expect(find.text('1 assignments · 0 unassigned'), findsOneWidget);

    await tester.tap(
      find.widgetWithText(AdminCommandButton, 'Publish assignments'),
    );
    await tester.pumpAndSettle();
    expect(data.publishedRoutine, isNull);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Publish assignments'),
      ),
    );
    await tester.pumpAndSettle();
    expect(data.publishedRoutine?['schedule_kind'], 'monthly');
    expect(find.text('Published'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Auto Schedule Task'));
    await tester.pumpAndSettle();
    expect(find.text('Published'), findsOneWidget);
  });

  testWidgets(
    'Reopening after refresh restores the draft and fetches only the expanded worker',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final data = _BatchCleaningAdmin();

      Future<void> openSchedule() async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: AdminCleaningOptimizer(data: data),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(AdminCommandButton, 'Open schedule').last,
        );
        await tester.pumpAndSettle();
      }

      await openSchedule();
      for (final (_, title, _, _) in _BatchCleaningAdmin.defaults) {
        await tester.tap(find.widgetWithText(FilterChip, title));
        await tester.pumpAndSettle();
      }
      await tester.tap(
        find.widgetWithText(AdminCommandButton, 'Generate draft'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Test Cleaner'), findsOneWidget);
      expect(find.text('Block D / Level 1 / Corridor 1'), findsNothing);
      expect(data.taskRequests, isEmpty);

      // Remount the screen to discard all of its local state.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await openSchedule();
      expect(find.text('Test Cleaner'), findsOneWidget);
      expect(data.taskRequests, isEmpty);

      await tester.tap(find.widgetWithText(ListTile, 'Test Cleaner'));
      await tester.pumpAndSettle();
      expect(data.taskRequests, [
        ('draft-${isoDate(adminToday())}', 'cleaner', 0),
      ]);
      expect(find.text('Block D / Level 1 / Corridor 1'), findsOneWidget);
      await tester.tap(find.widgetWithText(ListTile, 'Test Cleaner'));
      await tester.pumpAndSettle();
      expect(find.text('Block D / Level 1 / Corridor 1'), findsNothing);
      expect(data.taskRequests, hasLength(1));
    },
  );

  testWidgets(
    'Daily setup alternates the paired floor templates and keeps both toilet times daily',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final data = _BatchCleaningAdmin();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AdminDailyCleaningSchedule(
                data: data,
                templates: const [
                  {
                    'id': 'sweep',
                    'title': 'Sweep floor',
                    'cleaning_space_types': ['corridor'],
                  },
                  {
                    'id': 'mop',
                    'title': 'Mop floor',
                    'cleaning_space_types': ['corridor'],
                  },
                  {
                    'id': 'toilet',
                    'title': 'Toilet Cleaning',
                    'cleaning_space_types': ['toilet'],
                  },
                ],
                initialDate: adminToday(),
                back: () {},
                onSaved: (_, _) {},
              ),
            ),
          ),
        ),
      );

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      final toggle = find.widgetWithText(
        CheckboxListTile,
        'Alternate sweep and mop every two days',
      );
      await tap(find.widgetWithText(FilterChip, 'Sweep floor'));
      expect(toggle, findsNothing);
      await tap(find.widgetWithText(FilterChip, 'Mop floor'));
      await tap(toggle);
      expect(find.text('Locations for Sweep and mop'), findsOneWidget);
      expect(find.widgetWithText(AdminCommandButton, 'Add time'), findsNothing);
      await tap(
        find.widgetWithText(CheckboxListTile, 'Block D / Level 1 / Corridor 1'),
      );

      await tap(find.widgetWithText(FilterChip, 'Toilet Cleaning'));
      await tap(
        find.widgetWithText(CheckboxListTile, 'Block D / Level 1 / Toilet 1'),
      );
      await tap(find.widgetWithText(AdminCommandButton, 'Add time'));
      final picker = find.byType(TimePickerDialog);
      await tester.enterText(
        find.descendant(of: picker, matching: find.byType(TextField)).first,
        '2',
      );
      await tap(find.descendant(of: picker, matching: find.text('PM')));
      await tap(find.descendant(of: picker, matching: find.text('OK')));
      await tap(find.widgetWithText(AdminCommandButton, 'Save schedule'));

      expect(data.savedSchedule?['alternating_floor_schedule'], {
        'facility_ids': ['space-sweep'],
        'sweep_template': 'sweep',
        'mop_template': 'mop',
        'earliest_start': '08:00',
      });
      expect(data.savedSchedule?['schedule_templates'], [
        {
          'template_id': 'toilet',
          'facility_ids': ['space-toilet'],
          'start_times': ['08:00', '14:00'],
        },
      ]);
    },
  );

  testWidgets(
    'Overview opens first and updates the interactive work order trend',
    (tester) async {
      final data = _TestAdministration();
      await _enterAdmin(tester, AccountRole.administrator, data: data);
      final sidebar = find.byType(ListTile);
      expect(
        (tester.widget<ListTile>(sidebar.first).title as Text).data,
        'Overview',
      );
      expect(tester.widget<ListTile>(sidebar.first).selected, isTrue);
      expect(find.text('Campus operations'), findsOneWidget);
      expect(find.byIcon(Icons.running_with_errors_outlined), findsOneWidget);
      for (final title in ['Needs attention', 'Task completion']) {
        expect(
          tester.widget<Text>(find.text(title)).style?.fontWeight,
          FontWeight.w700,
        );
      }
      expect(find.text('Item'), findsOneWidget);
      expect(find.text('Status'), findsOneWidget);
      expect(find.text('Washroom inspection'), findsOneWidget);
      expect(find.text('Overdue'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Overdue')).dx,
        greaterThan(tester.getTopLeft(find.text('Washroom inspection')).dx),
      );
      expect(find.text('14 of 21 completed'), findsOneWidget);

      expect(
        find.widgetWithText(AdminCommandButton, 'Refresh overview'),
        findsOneWidget,
      );
      final range = find.widgetWithText(AdminFilterMenu, 'Date range');
      await tester.tap(range);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(MenuItemButton, 'Last 30 days'));
      await tester.pumpAndSettle();
      expect(find.text('60 of 90 completed'), findsOneWidget);
      final chart = find.descendant(
        of: find.byType(AdminOverviewChart),
        matching: find.byType(CustomPaint),
      );
      final firstPoint = tester.getTopLeft(chart) + const Offset(56, 55);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: firstPoint - const Offset(0, 80));
      await mouse.moveTo(firstPoint);
      await tester.pumpAndSettle();
      final tooltip = find.descendant(
        of: find.descendant(
          of: find.byType(AdminOverviewChart),
          matching: find.byType(CustomSingleChildLayout),
        ),
        matching: find.byType(Text),
      );
      List<String?> tooltipText() =>
          tester.widgetList<Text>(tooltip).map((text) => text.data).toList();
      expect(tooltipText(), ['3 Nov 2026', 'Scheduled', '3', 'Completed', '2']);
      await mouse.moveTo(firstPoint - const Offset(0, 80));
      await mouse.removePointer();
      await tester.pumpAndSettle();
      expect(find.text('3 Nov 2026'), findsNothing);

      await tester.tapAt(firstPoint);
      await tester.pumpAndSettle();
      expect(find.text('3 Nov 2026'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(find.text('4 Nov 2026'), findsOneWidget);
      await tester.tap(find.widgetWithText(AdminFilterMenu, 'Building'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(MenuItemButton, 'Block D'));
      await tester.pumpAndSettle();
      expect(data.trendRequests.last, ('block-d', null));
      expect(find.text('30 of 60 completed'), findsOneWidget);

      await tester.tap(find.widgetWithText(AdminFilterMenu, 'Task type'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(MenuItemButton, 'Toilet Cleaning'));
      await tester.pumpAndSettle();
      expect(data.trendRequests.last, ('block-d', 'Toilet Cleaning'));
      expect(find.text('30 of 30 completed'), findsOneWidget);
      await tester.tap(range);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(MenuItemButton, 'Last 7 days'));
      await tester.pumpAndSettle();
      expect(find.text('7 of 7 completed'), findsOneWidget);
      expect(data.trendRequests, hasLength(3));

      await tester.tap(find.widgetWithText(AdminFilterMenu, 'Building'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(MenuItemButton, 'All locations'));
      await tester.pumpAndSettle();
      expect(data.trendRequests.last, (null, 'Toilet Cleaning'));
      expect(find.text('14 of 14 completed'), findsOneWidget);
      await tester.tap(find.text('Needs coverage'));
      await tester.pumpAndSettle();
      expect(find.text('Tasks needing coverage'), findsOneWidget);
      expect(
        tester
            .widget<AdminScheduledTasks>(find.byType(AdminScheduledTasks))
            .coverageOnly,
        isTrue,
      );
    },
  );

  testWidgets('Workforce profile styles columns and illustrates an empty day', (
    tester,
  ) async {
    await _enterAdmin(
      tester,
      AccountRole.administrator,
      data: _WorkforceProfileFixture(
        certifications: const [
          {
            'certification_id': 'certificate-1',
            'certification_name': 'Safety training',
            'certification_no': 'SAF-001',
            'expiry_date': '2099-06-30',
          },
        ],
      ),
    );
    await tester.tap(find.text('Workforce management'));
    await tester.pumpAndSettle();
    final openProfile = find.widgetWithText(AdminCommandButton, 'Open profile');
    expect(
      tester.widget<AdminCommandButton>(openProfile.first).icon,
      Icons.account_circle_outlined,
    );
    await tester.ensureVisible(openProfile.first);
    await tester.tap(openProfile.first);
    await tester.pumpAndSettle();

    expect(find.text('Employment'), findsNothing);
    final profileHeading = tester.widget<Text>(find.text('Worker profile'));
    expect(profileHeading.style?.color, isNot(Colors.white));
    final profileTable = tester.widget<DataTable>(
      find.ancestor(
        of: find.text('Job role'),
        matching: find.byType(DataTable),
      ),
    );
    expect(profileTable.headingRowColor?.resolve({}), Colors.black);
    expect(profileTable.headingTextStyle?.color, Colors.white);

    final skills = find.widgetWithText(AdminSectionCard, 'Skills');
    final skillsTable = find.descendant(
      of: skills,
      matching: find.byType(DataTable),
    );
    expect(
      find.descendant(of: skillsTable, matching: find.text('Name')),
      findsOneWidget,
    );
    final skillColumns = tester.widget<DataTable>(skillsTable);
    expect(skillColumns.headingRowColor?.resolve({}), Colors.black);
    expect(skillColumns.headingTextStyle?.color, Colors.white);
    expect(
      find.widgetWithText(AdminIllustratedEmptyState, 'No Skill Added'),
      findsOneWidget,
    );

    for (final label in ['Edit profile', 'Add Skill', 'Add Certifications']) {
      final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, label),
      );
      final style = button.style;
      expect(style?.backgroundColor?.resolve({}), Colors.white);
      expect(style?.foregroundColor?.resolve({}), Colors.black);
    }

    for (final (label, action) in [
      ('Edit profile', 'Save changes'),
      ('Add Skill', 'Add skill'),
      ('Add Certifications', 'Add certification'),
    ]) {
      final open = find.widgetWithText(AdminCommandButton, label);
      await tester.ensureVisible(open);
      await tester.tap(open);
      await tester.pumpAndSettle();
      final dialog = find.byType(AlertDialog);
      expect(
        find.descendant(
          of: dialog,
          matching: find.widgetWithText(AdminCommandButton, action),
        ),
        findsOneWidget,
      );
      if (action == 'Add certification') {
        expect(find.textContaining('Expiry date'), findsNothing);
        final upload = find.byWidgetPredicate(
          (widget) =>
              widget is AdminCommandButton &&
              widget.label == 'Upload certificate',
        );
        final fill = find.descendant(
          of: upload,
          matching: find.byType(PointerHoverFill),
        );
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(
          location: tester.getTopLeft(upload) + const Offset(12, 16),
        );
        await tester.pump(const Duration(milliseconds: 120));
        await tester.pumpAndSettle();
        final highlight = find.descendant(
          of: fill,
          matching: find.byType(ClipPath),
        );
        expect(tester.getRect(highlight), tester.getRect(upload));
        await mouse.removePointer();
      }
      await tester.tap(find.widgetWithText(AdminCommandButton, 'Cancel'));
      await tester.pumpAndSettle();
    }

    final certifications = find.widgetWithText(
      AdminSectionCard,
      'Certifications',
    );
    final certificateTable = find.descendant(
      of: certifications,
      matching: find.byType(DataTable),
    );
    expect(
      tester
          .widget<DataTable>(certificateTable)
          .columns
          .map((column) => (column.label as Text).data),
      ['Name', 'Certificate ID', 'Actions'],
    );
    expect(find.text('2099-06-30'), findsNothing);
    final editCertificate = find.text('Edit certification');
    await tester.ensureVisible(editCertificate);
    await tester.tap(editCertificate);
    await tester.pumpAndSettle();
    final certificateDialog = find.widgetWithText(
      AlertDialog,
      'Edit certification',
    );
    expect(certificateDialog, findsOneWidget);
    expect(find.textContaining('Expiry date'), findsNothing);
    expect(
      find.descendant(
        of: certificateDialog,
        matching: find.byType(TextFormField),
      ),
      findsNWidgets(2),
    );
    await tester.tap(find.widgetWithText(AdminCommandButton, 'Cancel'));
    await tester.pumpAndSettle();

    final previousMonth = find.byTooltip('Previous month');
    await tester.ensureVisible(previousMonth);
    final nextMonth = find.byTooltip('Next month');
    final calendarCenter =
        (tester.getCenter(previousMonth).dx + tester.getCenter(nextMonth).dx) /
        2;
    final availabilityCard = find.widgetWithText(
      AdminSectionCard,
      'Date availability',
    );
    expect(calendarCenter, closeTo(tester.getCenter(availabilityCard).dx, 1));

    final day = find.descendant(of: availabilityCard, matching: find.text('1'));
    await tester.ensureVisible(day);
    await tester.tap(day);
    await tester.pumpAndSettle();
    final taskTable = tester.widget<DataTable>(
      find.ancestor(of: find.text('Task'), matching: find.byType(DataTable)),
    );
    expect(taskTable.headingRowColor?.resolve({}), Colors.black);
    expect(taskTable.headingTextStyle?.color, Colors.white);
    expect(find.text('No assigned task for this date'), findsOneWidget);
    final illustration = tester.widget<Image>(
      find.descendant(
        of: find.widgetWithText(
          AdminIllustratedEmptyState,
          'No assigned task for this date',
        ),
        matching: find.byType(Image),
      ),
    );
    expect(
      (illustration.image as AssetImage).assetName,
      'assets/workforce/no-assigned-task.png',
    );
  });

  testWidgets('Date availability shows planned shifts only going forward', (
    tester,
  ) async {
    final today = adminToday();
    final previousMonth = DateTime.utc(today.year, today.month - 1);
    final pastSaved = previousMonth.add(const Duration(days: 2));
    final pastWithoutSaved = previousMonth.add(const Duration(days: 3));
    final leave = DateTime.utc(today.year, today.month + 1, 2);
    AdminRow shift(DateTime date, {String? id, bool approved = false}) => {
      if (id != null) 'availability_id': id,
      'availability': approved ? 'Approved leave' : 'Planned shift',
      'availability_status': approved ? 'unavailable' : 'available',
      'leave_status': approved ? 'approved' : 'none',
      'shift_start': '${isoDate(date)}T08:00:00+08:00',
      'shift_end': '${isoDate(date)}T12:00:00+08:00',
    };
    final data = _WorkforceProfileFixture(
      availability: [shift(pastSaved, id: 'saved')],
      plannedAvailability: [shift(today), shift(leave, approved: true)],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AdminAvailability(
              data: data,
              workerId: 'worker-1',
              workerName: 'Test Worker',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Finder dateButton(DateTime date, [String suffix = '']) => find.byTooltip(
      '${const DefaultMaterialLocalizations().formatFullDate(date)}$suffix',
    );
    Color? dateColor(Finder button) =>
        (tester
                    .widget<AnimatedContainer>(
                      find.descendant(
                        of: button,
                        matching: find.byType(AnimatedContainer),
                      ),
                    )
                    .decoration!
                as BoxDecoration)
            .color;

    final available = dateButton(today, ' · Available');
    expect(dateColor(available), ModernAdminPalette.emeraldSoft);
    await tester.ensureVisible(available);
    await tester.tap(available);
    await tester.pumpAndSettle();
    expect(find.text('Planned shift'), findsOneWidget);
    expect(find.text('Edit availability'), findsNothing);

    final previous = find.byTooltip('Previous month');
    await tester.ensureVisible(previous);
    await tester.tap(previous);
    await tester.pumpAndSettle();
    expect(data.plannedMonths, isNot(contains(previousMonth)));
    expect(
      dateColor(dateButton(pastSaved, ' · Available')),
      ModernAdminPalette.emeraldSoft,
    );
    expect(dateColor(dateButton(pastWithoutSaved)), Colors.transparent);

    final next = find.byTooltip('Next month');
    await tester.tap(next);
    await tester.pumpAndSettle();
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(
      dateColor(dateButton(leave, ' · Approved leave')),
      ModernAdminPalette.amberSoft,
    );
  });

  testWidgets(
    'Admin can edit a worker’s attendance between availability and performance',
    (tester) async {
      final today = isoDate(adminToday());
      final data = _WorkforceProfileFixture(
        attendance: {
          'clock_in': '${today}T08:00:21+08:00',
          'clock_out': '${today}T17:00:42+08:00',
        },
      );
      await _enterAdmin(tester, AccountRole.administrator, data: data);
      await tester.tap(find.text('Workforce management'));
      await tester.pumpAndSettle();
      final open = find
          .widgetWithText(AdminCommandButton, 'Open profile')
          .first;
      await tester.ensureVisible(open);
      await tester.tap(open);
      await tester.pumpAndSettle();
      final panel = find.widgetWithText(AdminSectionCard, 'Attendance');
      final edit = find.widgetWithText(AdminCommandButton, 'Edit attendance');
      await tester.ensureVisible(edit);
      expect(
        tester.getTopLeft(panel).dy,
        greaterThan(tester.getTopLeft(find.text('Date availability')).dy),
      );
      expect(
        tester.getTopLeft(panel).dy,
        lessThan(tester.getTopLeft(find.text('Worker performance')).dy),
      );
      expect(find.text('91 / 100'), findsOneWidget);
      await tester.tap(edit);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clock out · 5:00 PM'));
      await tester.pumpAndSettle();
      final picker = find.byType(TimePickerDialog);
      final fields = find.descendant(
        of: picker,
        matching: find.byType(TextField),
      );
      await tester.enterText(fields.last, '15');
      await tester.tap(find.descendant(of: picker, matching: find.text('OK')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(AdminCommandButton, 'Save changes'));
      await tester.pumpAndSettle();
      expect(data.editedWorker, 'EMP-CLEAN-11');
      expect(data.attendance['clock_in'], '${today}T08:00:21+08:00');
      expect(malaysiaClock(data.attendance['clock_out']!), '5:15 PM');
      expect(
        find.descendant(of: panel, matching: find.text('5:15 PM')),
        findsOneWidget,
      );
    },
  );

  testWidgets('Worker timetable shows assignments, lunch and approved leave', (
    tester,
  ) async {
    final today = adminToday();
    final workDay = DateTime.utc(today.year, today.month, 1);
    final leaveDay = DateTime.utc(today.year, today.month, 2);
    final data = _WorkforceProfileFixture(
      availability: [
        {
          'availability': 'Approved leave',
          'leave_status': 'approved',
          'availability_status': 'unavailable',
          'shift_start': midnight(leaveDay),
          'shift_end': midnight(leaveDay.add(const Duration(days: 1))),
        },
      ],
      orders: [
        {
          'id': 'cleaning',
          'title': 'Toilet Cleaning',
          'worker_id': 'worker',
          'status': 'assigned',
          'scheduled_for': '${isoDate(workDay)}T09:00:00+08:00',
          'due_at': '${isoDate(workDay)}T10:30:00+08:00',
          'preventive_work_order_target': [
            {'facility_path': 'Block D / Level 3 / D303'},
          ],
        },
      ],
    );
    await _enterAdmin(tester, AccountRole.administrator, data: data);
    await tester.tap(find.text('Workforce management'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(AdminCommandButton, 'Open profile').first,
    );
    await tester.pumpAndSettle();
    final availability = find.widgetWithText(
      AdminSectionCard,
      'Date availability',
    );

    Future<void> selectDay(String day) async {
      final button = find.descendant(
        of: availability,
        matching: find.widgetWithText(TextButton, day),
      );
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    await selectDay('1');
    final timetable = find.byType(AdminDayTimetable);
    final assigned = find.text('Assigned tasks · ${isoDate(workDay)}');
    expect(
      tester.getTopLeft(timetable).dy,
      greaterThan(tester.getBottomLeft(assigned).dy),
    );
    Finder inTimetable(String label) =>
        find.descendant(of: timetable, matching: find.text(label));
    expect(inTimetable('8:00 AM'), findsOneWidget);
    expect(inTimetable('8:00 PM'), findsOneWidget);
    expect(inTimetable('Lunch'), findsOneWidget);
    expect(inTimetable('Toilet Cleaning'), findsOneWidget);
    expect(inTimetable('Nur Hidayah'), findsOneWidget);
    expect(inTimetable('D303'), findsOneWidget);
    expect(inTimetable('9:00 AM – 10:30 AM'), findsOneWidget);

    await selectDay('2');
    expect(inTimetable('On leave'), findsOneWidget);
    expect(inTimetable('Toilet Cleaning'), findsNothing);
    expect(tester.widget<AdminDayTimetable>(timetable).onLeave, isTrue);
  });

  testWidgets('Workforce filters the directory by job role and search', (
    tester,
  ) async {
    const photoUrl = 'https://example.invalid/worker-photo.png';
    final admin = _TestAdministration()
      ..workerPhotos['EMP-GARDEN-01'] = photoUrl;
    await _enterAdmin(tester, AccountRole.administrator, data: admin);
    await tester.tap(find.text('Workforce management'));
    await tester.pumpAndSettle();
    final workforce = tester.widget<DataTable>(find.byType(DataTable));
    expect(workforce.headingRowColor?.resolve({}), Colors.black);
    expect(workforce.headingTextStyle?.color, Colors.white);
    expect(find.widgetWithText(AdminCommandButton, 'Search'), findsOneWidget);
    expect(find.text('Employment'), findsNothing);
    expect(find.text('Nur Hidayah'), findsOneWidget);
    expect(find.text('Arvind Kumar'), findsOneWidget);
    expect(find.byType(ProfileAvatar), findsNWidgets(2));
    expect(
      tester.getCenter(find.text('NH')).dx,
      lessThan(tester.getCenter(find.text('Nur Hidayah')).dx),
    );
    final arvindAvatar = find.byWidgetPredicate(
      (widget) => widget is ProfileAvatar && widget.name == 'Arvind Kumar',
    );
    expect(tester.widget<ProfileAvatar>(arvindAvatar).photoUrl, photoUrl);
    await tester.tap(find.text('All job roles'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, 'Cleaner'));
    await tester.pumpAndSettle();
    expect(find.text('Nur Hidayah'), findsOneWidget);
    expect(find.text('Arvind Kumar'), findsNothing);
    await tester.enterText(find.byType(TextField), 'EMP-GARDEN-01');
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    expect(find.text('No matching workers.'), findsOneWidget);
    await tester.tap(find.byType(AdminFilterMenu));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, 'All job roles'));
    await tester.pumpAndSettle();
    expect(find.text('Arvind Kumar'), findsOneWidget);
    expect(find.text('Nur Hidayah'), findsNothing);
  });

  testWidgets('Administrator can open the overdue alert list', (tester) async {
    await _enterAdmin(tester, AccountRole.administrator);
    expect(find.byType(Badge), findsOneWidget);
    await tester.tap(find.widgetWithText(ListTile, 'Overdue tasks'));
    await tester.pumpAndSettle();
    final overdue = tester.widget<DataTable>(find.byType(DataTable));
    expect(overdue.headingRowColor?.resolve({}), Colors.black);
    expect(overdue.headingTextStyle?.color, Colors.white);
    expect(find.widgetWithText(AdminCommandButton, 'Refresh'), findsOneWidget);
    expect(find.text('Toilet Cleaning'), findsOneWidget);
    expect(find.text('Nur Hidayah · EMP-CLEAN-11'), findsOneWidget);
    final status = find.widgetWithText(AssignedWorkStatusBadge, 'Overdue');
    final pill = tester.widget<DecoratedBox>(
      find.descendant(of: status, matching: find.byType(DecoratedBox)),
    );
    expect((pill.decoration as ShapeDecoration).color, const Color(0xFFFFE4E4));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Account status filters the account list', (tester) async {
    final data = _TestAdministration()
      ..saved.addAll([
        {'full_name': 'Enabled Worker', 'is_active': true},
        {'full_name': 'Disabled Worker', 'is_active': false},
      ]);
    await _enterAdmin(tester, AccountRole.administrator, data: data);
    await tester.tap(find.text('Account management'));
    await tester.pumpAndSettle();
    expect(find.text('Enabled Worker'), findsOneWidget);
    expect(find.text('Disabled Worker'), findsOneWidget);
    final active = find.text('Active');
    expect(tester.widget<Text>(active).style?.color, const Color(0xFF17633B));
    final badge = tester.widget<DecoratedBox>(
      find.ancestor(of: active, matching: find.byType(DecoratedBox)).first,
    );
    expect((badge.decoration as BoxDecoration).color, const Color(0xFFE0F3E8));
    expect(find.byIcon(Icons.edit_outlined), findsNWidgets(2));
    final deactivate = find.widgetWithText(AdminCommandButton, 'Deactivate');
    expect(
      find.descendant(
        of: deactivate,
        matching: find.byIcon(Icons.person_off_outlined),
      ),
      findsOneWidget,
    );
    await tester.tap(deactivate);
    await tester.pumpAndSettle();
    expect(find.text('Deactivate account?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All statuses'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, 'Inactive'));
    await tester.pumpAndSettle();
    expect(find.text('Enabled Worker'), findsNothing);
    expect(find.text('Disabled Worker'), findsOneWidget);
    expect(deactivate, findsNothing);
  });

  testWidgets('Account edit can remove a worker avatar on save', (
    tester,
  ) async {
    final data = _TestAdministration()
      ..saved.add({
        'user_id': 'worker-1',
        'full_name': 'Test Worker',
        'employee_id': 'EMP-0001',
        'is_active': true,
        'profile_photo_path': 'worker-1/old.png',
      });
    await _enterAdmin(tester, AccountRole.administrator, data: data);
    await tester.tap(find.text('Account management'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(AdminCommandButton, 'Edit'));
    await tester.pumpAndSettle();
    expect(find.text('Profile avatar'), findsOneWidget);
    expect(
      find.widgetWithText(AdminCommandButton, 'Change avatar'),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(AdminCommandButton, 'Remove avatar'));
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(AdminCommandButton, 'Choose avatar'),
      findsOneWidget,
    );
    expect(data.saved.single['profile_photo_path'], 'worker-1/old.png');
    await tester.tap(find.widgetWithText(AdminCommandButton, 'Save changes'));
    await tester.pumpAndSettle();
    expect(data.saved.single['profile_photo_path'], isNull);
  });

  testWidgets('Worker lists paginate after applying search and filters', (
    tester,
  ) async {
    final data = _TestAdministration()
      ..saved.addAll([
        for (var index = 1; index <= 36; index++)
          {
            'worker_id': 'worker-$index',
            'full_name': 'Worker ${index.toString().padLeft(2, '0')}',
            'employee_id': 'EMP-${index.toString().padLeft(4, '0')}',
            'is_active': index.isEven,
            'job_role': index.isEven ? 'Cleaner' : 'Gardener',
          },
      ]);
    await _enterAdmin(tester, AccountRole.administrator, data: data);

    await tester.tap(find.text('Account management'));
    await tester.pumpAndSettle();
    int rowCount() =>
        tester.widget<DataTable>(find.byType(DataTable)).rows.length;
    Future<void> next() async {
      final button = find.text('Next');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.text('Page 2'), findsOneWidget);
    }

    Future<void> filter(String option) async {
      final menu = find.byType(AdminFilterMenu);
      await tester.ensureVisible(menu);
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(MenuItemButton, option));
      await tester.pumpAndSettle();
      expect(find.text('Page 1'), findsOneWidget);
      expect(rowCount(), 15);
    }

    Future<void> findWorker36() async {
      final search = find.byType(TextField);
      await tester.ensureVisible(search);
      await tester.enterText(search, 'emp-0036');
      await tester.tap(find.widgetWithText(AdminCommandButton, 'Search'));
      await tester.pumpAndSettle();
      expect(find.text('Page 1'), findsOneWidget);
      expect(rowCount(), 1);
      expect(find.text('Worker 36'), findsOneWidget);
    }

    expect(rowCount(), 15);
    expect(find.text('Worker 16'), findsNothing);
    await next();
    expect(rowCount(), 15);
    expect(find.text('Worker 16'), findsOneWidget);
    await filter('Active');
    expect(find.text('Worker 01'), findsNothing);
    expect(find.text('Worker 30'), findsOneWidget);
    await next();
    expect(rowCount(), 3);
    await findWorker36();
    expect(find.text('Active'), findsWidgets);

    await tester.tap(find.text('Workforce management'));
    await tester.pumpAndSettle();
    expect(rowCount(), 15);
    await next();
    expect(rowCount(), 15);
    await filter('Cleaner');
    expect(find.text('Worker 01'), findsNothing);
    expect(find.text('Worker 28'), findsOneWidget);
    await next();
    expect(rowCount(), 4);
    await findWorker36();
    expect(find.text('Cleaner'), findsWidgets);
  });

  testWidgets('Admin creates a guard with an individual repeating roster', (
    tester,
  ) async {
    final data = _TestAdministration();
    await _enterAdmin(tester, AccountRole.administrator, data: data);
    await tester.tap(find.text('Account management'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create worker'));
    await tester.pumpAndSettle();

    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Sample Guard');
    await tester.enterText(fields.at(1), 'GUARD-TEST');
    await tester.enterText(fields.at(3), 'guard-test@uni360.example');
    await tester.enterText(fields.at(4), 'Example-Admin-Test');
    expect(find.text('Repeating workdays'), findsNothing);
    await tap(find.byKey(const ValueKey('workerType')));
    await tap(find.text('Security Guard').last);
    await tap(find.byKey(const ValueKey('shift')));
    await tap(find.text('Day · 8:00 AM–4:00 PM').last);
    await tap(find.text('Create account'));
    expect(find.text('Choose at least one repeating workday.'), findsOneWidget);
    expect(
      data.saved.any((row) => row['employee_id'] == 'GUARD-TEST'),
      isFalse,
    );

    for (final day in ['Mon', 'Tue', 'Thu', 'Sat', 'Sun']) {
      await tap(find.widgetWithText(FilterChip, day));
    }
    expect(find.text('35 of 35 working hours per week'), findsOneWidget);
    expect(
      tester
          .widget<FilterChip>(find.widgetWithText(FilterChip, 'Wed'))
          .onSelected,
      isNull,
    );
    await tap(find.text('Create account'));
    final guard = data.saved.singleWhere(
      (row) => row['employee_id'] == 'GUARD-TEST',
    );
    expect(guard['guardRoster'], {'startHour': 8, 'workdays': 107});
  });

  testWidgets(
    'Flutter Web keeps admin sign-in, facility hierarchy and sign-out on the admin route',
    (tester) async {
      await _enterAdmin(tester, AccountRole.administrator);
      await tester.tap(find.text('Account management'));
      await tester.pumpAndSettle();
      expect(find.text('Worker accounts'), findsOneWidget);
      expect(
        find.widgetWithText(AdminCommandButton, 'Create worker'),
        findsOneWidget,
      );
      final accountsTable = tester.widget<DataTable>(find.byType(DataTable));
      expect(accountsTable.headingRowColor?.resolve({}), Colors.black);
      expect(accountsTable.headingTextStyle?.color, Colors.white);
      final accountsCard = tester.widget<Card>(
        find.ancestor(of: find.byType(DataTable), matching: find.byType(Card)),
      );
      expect(accountsCard.elevation, greaterThan(1));
      expect(tester.getSize(find.byType(Scaffold)).width, 1440);
      final route = ModalRoute.of(tester.element(find.text('Worker accounts')));
      expect(route?.settings.name, '/admin');
      await tester.tap(find.text('Create worker'));
      await tester.pumpAndSettle();
      final dialogContext = tester.element(find.byType(AlertDialog));
      expect(DialogTheme.of(dialogContext).elevation, 28);
      expect(
        DialogTheme.of(dialogContext).shadowColor,
        const Color(0xA6142234),
      );
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'Sample Worker');
      await tester.enterText(fields.at(1), 'SAMPLE-1');
      await tester.enterText(fields.at(3), 'sample@uni360.example');
      await tester.enterText(fields.at(4), 'Example-Admin-Test');
      await tester.tap(find.text('Create account'));
      await tester.pumpAndSettle();
      expect(find.text('Sample Worker'), findsOneWidget);
      expect(find.text('SW'), findsOneWidget);
      expect(
        tester.getCenter(find.text('SW')).dx,
        lessThan(tester.getCenter(find.text('Sample Worker')).dx),
      );
      await tester.tap(find.text('Facilities').first);
      await tester.pumpAndSettle();
      final facilitiesTable = tester.widget<DataTable>(find.byType(DataTable));
      expect(facilitiesTable.headingRowColor?.resolve({}), Colors.black);
      expect(facilitiesTable.headingTextStyle?.color, Colors.white);
      expect(find.text('Zone'), findsNothing);
      expect(find.text('Other locations'), findsNothing);
      expect(find.text('View'), findsNothing);
      expect(find.text('Block D ›'), findsOneWidget);
      expect(find.text('Female Toilet'), findsNothing);
      expect(find.byType(AdminStatusBadge), findsOneWidget);
      expect(find.byIcon(Icons.edit_outlined), findsOneWidget);
      expect(find.byIcon(Icons.block_outlined), findsOneWidget);
      final schedules = find.widgetWithText(AdminCommandButton, 'Schedules');
      expect(
        tester.widget<AdminCommandButton>(schedules).icon,
        Icons.calendar_month_outlined,
      );
      await tester.ensureVisible(schedules);
      await tester.tap(schedules);
      await tester.pumpAndSettle();
      expect(find.text('Block D schedules'), findsOneWidget);
      await tester.tap(find.text('Facilities').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Block D ›'));
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(AdminCommandButton, 'Schedules for this location'),
        findsOneWidget,
      );
      expect(find.text('Level 1 ›'), findsOneWidget);
      expect(find.text('Female Toilet ›'), findsNothing);
      await tester.tap(find.text('Level 1 ›'));
      await tester.pumpAndSettle();
      expect(find.text('Female Toilet ›'), findsOneWidget);
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
      expect(find.text('Administrator sign-in'), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Admin login'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('Admin creates and opens each level of the facility hierarchy', (
    tester,
  ) async {
    final admin = _TestAdministration();
    await _enterAdmin(tester, AccountRole.superAdministrator, data: admin);
    await tester.tap(find.text('Facilities').first);
    await tester.pumpAndSettle();

    final typeInput = find.byKey(const ValueKey('facility_type_label'));
    for (final (label, name, type, customType, parentId, emptyMessage, icon)
        in [
          (
            'Create facility',
            'Test Arena',
            'building',
            'Sports complex',
            null,
            null,
            null,
          ),
          (
            'Add level',
            'Ground Floor',
            'floor',
            'Concourse',
            'new-0',
            'No levels, rooms or properties added yet.',
            Icons.layers_outlined,
          ),
          (
            'Add Space',
            'T001',
            'room',
            'Lecture room',
            'new-1',
            'No rooms or properties added yet.',
            Icons.meeting_room_outlined,
          ),
          (
            'Add property',
            'Air-conditioner',
            'asset',
            'Split unit',
            'new-2',
            'No properties added yet.',
            Icons.inventory_2_outlined,
          ),
        ]) {
      if (emptyMessage != null) {
        final emptyState = tester.widget<AdminIllustratedEmptyState>(
          find.widgetWithText(AdminIllustratedEmptyState, emptyMessage),
        );
        expect(emptyState.asset, 'assets/facilities/empty-locations.png');
      }
      final addButton = find.widgetWithText(AdminCommandButton, label);
      expect(tester.widget<AdminCommandButton>(addButton).icon, icon);
      await tester.tap(addButton);
      await tester.pumpAndSettle();
      final submit = find.descendant(
        of: find.byType(AlertDialog),
        matching: addButton,
      );
      await tester.enterText(find.byKey(const ValueKey('name')), name);
      await tester.enterText(typeInput, customType);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(admin.createdFacilities.last['facility_type'], type);
      expect(admin.createdFacilities.last['parent_id'], parentId);
      expect(
        admin.createdFacilities.last['metadata']['facility_type_label'],
        customType,
      );
      expect(find.text(customType), findsOneWidget);
      expect(find.text('$name ›'), findsOneWidget);
      expect(find.byType(AdminIllustratedEmptyState), findsNothing);
      if (type == 'room') {
        await tester.tap(
          find.widgetWithText(AdminCommandButton, 'Set up / view QR').last,
        );
        await tester.pumpAndSettle();
        expect(find.text('Facility check-in settings'), findsOneWidget);
        expect(
          find.text('Selected facility: Test Arena / Ground Floor / T001'),
          findsOneWidget,
        );
        expect(find.byType(CampusPinPicker), findsOneWidget);
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(AdminCommandButton, 'Reporting QR').last,
        );
        await tester.pumpAndSettle();
        expect(find.text('Facility reporting QR'), findsOneWidget);
        expect(find.text('Test Arena / Ground Floor / T001'), findsOneWidget);
        final link = tester
            .widget<SelectableText>(find.byType(SelectableText))
            .data!;
        expect(link, 'uni360-report:new-2');
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('$name ›'));
      await tester.pumpAndSettle();
    }
    expect(find.text('Space property'), findsOneWidget);
    expect(find.text('Split unit'), findsOneWidget);
    expect(find.text('Add property'), findsNothing);
    expect(find.text('/ T001'), findsOneWidget);
    expect(find.byType(AdminStatusBadge), findsOneWidget);
    expect(find.byIcon(Icons.edit_outlined), findsOneWidget);
    expect(find.byIcon(Icons.block_outlined), findsOneWidget);
    expect(
      ModalRoute.of(tester.element(find.text('Space property')))?.settings.name,
      'new-3',
    );
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(find.text('Additional facility details'), findsNothing);
    expect(tester.widget<TextFormField>(typeInput).initialValue, 'Split unit');
    await tester.enterText(typeInput, 'Inverter unit');
    await tester.tap(find.widgetWithText(AdminCommandButton, 'Save changes'));
    await tester.pumpAndSettle();
    expect(find.text('Inverter unit'), findsOneWidget);
    await tester.tap(find.text('/ T001'));
    await tester.pumpAndSettle();
    expect(find.text('Air-conditioner ›'), findsOneWidget);
    expect(find.text('Space property'), findsNothing);
    expect(
      ModalRoute.of(tester.element(find.text('Add property')))?.settings.name,
      'new-2',
    );
  });

  testWidgets('Admin can add spaces and properties directly to a building', (
    tester,
  ) async {
    final admin = _TestAdministration()
      ..createdFacilities.add({
        'id': 'lecture-hall',
        'name': 'DK C',
        'facility_type': 'building',
        'metadata': {'facility_type_label': 'Lecture Hall'},
        'is_active': true,
        'effective_active': true,
      });
    await _enterAdmin(tester, AccountRole.administrator, data: admin);
    await tester.tap(find.text('Facilities').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('DK C ›'));
    await tester.pumpAndSettle();

    expect(
      find.widgetWithText(AdminCommandButton, 'Add level'),
      findsOneWidget,
    );
    for (final (label, field, name, type) in const [
      ('Add property', 'Property name', 'Light 1', 'asset'),
      ('Add Space', 'Space name', 'Store room', 'room'),
    ]) {
      await tester.tap(find.widgetWithText(AdminCommandButton, label));
      await tester.pumpAndSettle();
      expect(find.text(field), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('name')), name);
      await tester.tap(find.widgetWithText(FilledButton, label).last);
      await tester.pumpAndSettle();
      expect(admin.createdFacilities.last['facility_type'], type);
      expect(admin.createdFacilities.last['parent_id'], 'lecture-hall');
      expect(find.text('$name ›'), findsOneWidget);
    }

    await tester.tap(find.text('Light 1 ›'));
    await tester.pumpAndSettle();
    expect(find.text('Facility property'), findsOneWidget);
    expect(
      find.widgetWithText(AdminCommandButton, 'Add property'),
      findsNothing,
    );
  });

  testWidgets(
    'Admin edits a toilet and confirms deletion of a facility branch',
    (tester) async {
      final admin = _TestAdministration()
        ..createdFacilities.addAll([
          for (final (id, parent, name, type, metadata) in const [
            (
              'annex-level',
              'building',
              'Annex level',
              'floor',
              <String, dynamic>{},
            ),
            (
              'annex-room',
              'annex-level',
              'Annex Toilet',
              'room',
              {
                'room_type': 'toilet',
                'facility_type_label': 'Toilet',
                'room_code': 'T104',
              },
            ),
            (
              'annex-property',
              'annex-room',
              'Fan',
              'asset',
              <String, dynamic>{},
            ),
          ])
            {
              'id': id,
              'parent_id': parent,
              'name': name,
              'facility_type': type,
              'metadata': metadata,
              'is_active': false,
              'effective_active': false,
            },
        ]);
      await _enterAdmin(tester, AccountRole.administrator, data: admin);
      await tester.tap(find.text('Facilities').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Block D ›'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Annex level ›'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(AdminCommandButton, 'Edit'));
      await tester.pumpAndSettle();
      expect(find.text('Mark as toilet'), findsNothing);
      expect(find.text('Additional facility details'), findsNothing);
      expect(find.text('Change parent'), findsNothing);
      expect(find.text('Parent facility · Annex level'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('name')),
        'Annex Washroom',
      );
      await tester.tap(find.widgetWithText(AdminCommandButton, 'Save changes'));
      await tester.pumpAndSettle();
      final updatedRoom = admin.createdFacilities.singleWhere(
        (row) => row['id'] == 'annex-room',
      );
      expect(updatedRoom['name'], 'Annex Washroom');
      expect(updatedRoom['parent_id'], 'annex-level');
      expect(updatedRoom['metadata'], {
        'room_type': 'toilet',
        'facility_type_label': 'Toilet',
        'room_code': 'T104',
      });

      await tester.tap(find.text('/ Block D'));
      await tester.pumpAndSettle();
      final annex = tester.widget<TextButton>(
        find.widgetWithText(TextButton, 'Annex level ›'),
      );
      final annexRow = tester
          .widget<DataTable>(find.byType(DataTable))
          .rows
          .singleWhere((row) => identical(row.cells.first.child, annex));
      final delete = find.descendant(
        of: find.byWidget(annexRow.cells.last.child),
        matching: find.widgetWithText(AdminCommandButton, 'Delete'),
      );
      await tester.ensureVisible(delete);
      await tester.tap(delete);
      await tester.pumpAndSettle();
      expect(
        find.text('Permanently delete Annex level and its 2 sub-locations?'),
        findsOneWidget,
      );
      expect(admin.deletedFacilities, isNull);
      final confirm = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(AdminCommandButton, 'Delete'),
      );
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(admin.deletedFacilities, {
        'annex-level',
        'annex-room',
        'annex-property',
      });
      expect(find.text('Annex level ›'), findsNothing);
      expect(find.text('Level 1 ›'), findsOneWidget);
    },
  );

  testWidgets('Scheduling and approvals start at the top of the dashboard', (
    tester,
  ) async {
    await _enterAdmin(tester, AccountRole.administrator);
    await tester.tap(find.text('Facilities').first);
    await tester.pumpAndSettle();
    final top = tester.getTopLeft(find.text('Facilities').last).dy;
    await tester.tap(find.text('Task Template').first);
    await tester.pumpAndSettle();
    expect(find.text('Zone'), findsNothing);
    expect(
      tester.getTopLeft(find.byType(AdminTaskTemplates)).dy,
      closeTo(top, 1),
    );
    final statuses = tester.widgetList<AdminStatusBadge>(
      find.byType(AdminStatusBadge),
    );
    expect(statuses.map((badge) => badge.active), [true, false]);
    expect(find.byIcon(Icons.edit_outlined), findsNWidgets(2));
    final view = find.widgetWithText(AdminCommandButton, 'View');
    expect(view, findsNWidgets(2));
    expect(find.byIcon(Icons.visibility_outlined), findsNWidgets(2));
    await tester.ensureVisible(view.first);
    await tester.tap(view.first);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AdminPanel, 'Task details'), findsOneWidget);
    expect(find.widgetWithText(AdminPanel, 'Checklist'), findsOneWidget);
    expect(find.widgetWithText(AdminPanel, 'Note'), findsOneWidget);
    expect(find.text('Clean fixtures'), findsOneWidget);
    expect(find.text('Clean the fixtures.'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    final deactivate = find.widgetWithText(AdminCommandButton, 'Deactivate');
    expect(
      find.descendant(
        of: deactivate,
        matching: find.byIcon(Icons.block_outlined),
      ),
      findsOneWidget,
    );
    await tester.ensureVisible(deactivate);
    await tester.tap(deactivate);
    await tester.pumpAndSettle();
    expect(find.text('Deactivate task template?'), findsOneWidget);
    final confirm = find.byType(AlertDialog);
    final illustration = find.descendant(
      of: confirm,
      matching: find.byType(Image),
    );
    expect(
      (tester.widget<Image>(illustration).image as AssetImage).assetName,
      'assets/tasks/deactivate.png',
    );
    await tester.tap(find.widgetWithText(AdminCommandButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AdminCommandButton, 'Schedule'), findsNothing);
    await tester.tap(find.text('Task approvals'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byType(AdminApprovals)).dy, closeTo(top, 1));
    final review = find.widgetWithText(AdminCommandButton, 'Review');
    expect(
      tester.widget<AdminCommandButton>(review).icon,
      Icons.fact_check_outlined,
    );
    await tester.ensureVisible(review);
    await tester.tap(review);
    await tester.pumpAndSettle();
    expect(find.text('Clean the fixtures.'), findsOneWidget);
    expect(find.text('Location checks'), findsOneWidget);
    expect(find.text('Facility QR checks'), findsOneWidget);
    expect(find.text('2026-11-17 · 11:42:16 AM'), findsOneWidget);
    expect(find.text('Task started'), findsOneWidget);
    expect(find.text('Submitted for approval'), findsOneWidget);
    final viewMap = find.widgetWithText(AdminCommandButton, 'View map').last;
    await tester.ensureVisible(viewMap);
    await tester.tap(viewMap);
    await tester.pumpAndSettle();
    final map = tester.widget<CampusMap>(find.byType(CampusMap));
    expect(map.position?.latitude, 3.2163);
    expect(map.showVerificationBoundary, isTrue);
    await tester.tap(find.widgetWithText(AdminCommandButton, 'Close'));
    await tester.pumpAndSettle();
    final penalty = find.widgetWithText(AdminCommandButton, 'Record penalty');
    await tester.ensureVisible(penalty);
    await tester.tap(penalty);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('reason')),
      'Evidence shows a different room.',
    );
    await tester.tap(find.widgetWithText(AdminCommandButton, 'Deduct 2 marks'));
    await tester.pumpAndSettle();
    expect(find.text('Penalty recorded'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'Task checklist uses saved categories, editable steps and worker roles',
    (tester) async {
      final admin = _TestAdministration(emptyLists: true);
      await _enterAdmin(tester, AccountRole.administrator, data: admin);
      await tester.tap(find.text('Task Template').first);
      await tester.pumpAndSettle();
      final create = find.widgetWithText(
        AdminCommandButton,
        'Create Task Check List',
      );
      await tester.tap(create);
      await tester.pumpAndSettle();
      expect(find.text('Zone'), findsNothing);
      expect(find.text('Instructions'), findsNothing);
      expect(find.text('Note'), findsOneWidget);
      final workTime = find.byKey(const ValueKey('duration_minutes'));
      expect(tester.widget<TextFormField>(workTime).initialValue, isEmpty);
      final submit = find.widgetWithText(
        AdminCommandButton,
        'Create task checklist',
      );

      final roleField = find.byKey(const ValueKey('required_job_role'));
      await tester.tap(roleField);
      await tester.pumpAndSettle();
      expect(find.text('Gardener'), findsOneWidget);
      expect(find.text('Pest Control Technician'), findsNothing);
      await tester.tap(find.text('Cleaner'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Create category'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('name')),
        'Lift inspection',
      );
      await tester.tap(find.text('Add task'));
      await tester.pumpAndSettle();
      final firstStep = find.widgetWithText(TextFormField, 'Task 1');
      await tester.enterText(firstStep, 'Check the control panel');
      await tester.tap(find.widgetWithText(FilledButton, 'Create category'));
      await tester.pumpAndSettle();
      expect(admin.categories['Lift inspection'], ['Check the control panel']);
      expect(find.text('Lift inspection'), findsOneWidget);
      expect(
        tester.widget<TextFormField>(firstStep).initialValue,
        'Check the control panel',
      );

      await tester.enterText(firstStep, 'Check the emergency button');
      await tester.tap(find.text('Add task'));
      await tester.pumpAndSettle();
      final secondStep = find.widgetWithText(TextFormField, 'Task 2');
      await tester.ensureVisible(secondStep);
      await tester.enterText(secondStep, 'Check the door sensor');
      await tester.enterText(
        find.byKey(const ValueKey('title')),
        'Arena lift checks',
      );
      final note = find.byKey(const ValueKey('instructions'));
      await tester.ensureVisible(note);
      await tester.enterText(note, 'Check before opening.');
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(admin.taskTemplates, isEmpty);
      expect(find.text('Enter Work time (minutes).'), findsOneWidget);
      await tester.ensureVisible(workTime);
      await tester.enterText(workTime, '45');
      await tester.tap(submit);
      await tester.pumpAndSettle();

      expect(admin.taskTemplates.single['required_job_role'], 'Cleaner');
      expect(admin.taskTemplates.single.containsKey('zone_id'), isFalse);
      expect(admin.taskTemplates.single['duration_minutes'], 45);
      expect(admin.taskTemplates.single['category'], 'Lift inspection');
      expect(
        admin.taskTemplates.single['instructions'],
        'Check before opening.',
      );
      expect(admin.taskTemplates.single['checklist'], [
        'Check the emergency button',
        'Check the door sensor',
      ]);
      expect(admin.categories['Lift inspection'], ['Check the control panel']);

      final edit = find.widgetWithText(AdminCommandButton, 'Edit');
      await tester.ensureVisible(edit);
      await tester.tap(edit);
      await tester.pumpAndSettle();
      expect(tester.widget<TextFormField>(workTime).initialValue, '45');
      final title = find.byKey(const ValueKey('title'));
      final titleLabel = find.descendant(
        of: title,
        matching: find.text('Title'),
      );
      final formScroll = find
          .ancestor(of: title, matching: find.byType(SingleChildScrollView))
          .first;
      expect(
        tester.getTopLeft(titleLabel).dy,
        greaterThanOrEqualTo(tester.getTopLeft(formScroll).dy),
      );
      await tester.ensureVisible(find.byTooltip('Remove task 1'));
      await tester.tap(find.byTooltip('Remove task 1'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextFormField>(firstStep).initialValue,
        'Check the door sensor',
      );
      await tester.tap(find.widgetWithText(AdminCommandButton, 'Save changes'));
      await tester.pumpAndSettle();
      expect(admin.taskTemplates.single['checklist'], [
        'Check the door sensor',
      ]);
    },
  );

  testWidgets('Empty admin lists display the task illustration and a message', (
    tester,
  ) async {
    await _enterAdmin(
      tester,
      AccountRole.administrator,
      data: _TestAdministration(emptyLists: true),
    );
    for (final (page, message) in const [
      ('Task Template', 'No task templates yet.'),
      ('Task approvals', 'No tasks are awaiting approval.'),
      ('Leave requests', 'No pending leave requests.'),
      ('Overdue tasks', 'No overdue tasks.'),
    ]) {
      await tester.tap(find.text(page));
      await tester.pumpAndSettle();
      final emptyState = tester.widget<AdminIllustratedEmptyState>(
        find.widgetWithText(AdminIllustratedEmptyState, message),
      );
      expect(emptyState.asset, 'assets/tasks/empty-tasks.png');
      expect(tester.widget<DataTable>(find.byType(DataTable)).rows, isEmpty);
    }
  });

  testWidgets('Flutter Web admin login rejects worker accounts', (
    tester,
  ) async {
    await _enterAdmin(tester, AccountRole.worker);
    expect(
      find.text('Use an Administrator or Super Administrator account.'),
      findsOneWidget,
    );
    expect(find.text('Worker accounts'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Facility scheduling previews and approves for one location', (
    tester,
  ) async {
    final client = _FacilityScheduleClient();
    final data = _TestAdministration(emptyLists: true, client: client)
      ..taskTemplates.addAll([
        {
          'id': 'air-conditioner',
          'title': 'Air-conditioner Maintenance',
          'category': 'Air-conditioner Maintenance',
          'checklist': ['Check the air filter', 'Test the thermostat'],
          'duration_minutes': 45,
          'is_active': true,
        },
        {
          'id': 'patrol',
          'title': 'Security Patrol',
          'category': 'Security Patrol',
          'checklist': ['Check entrances'],
          'duration_minutes': 20,
          'is_active': true,
        },
        {
          'id': 'toilet-cleaning',
          'title': 'Toilet Cleaning',
          'category': 'Cleaning',
          'is_active': true,
        },
      ]);
    await _enterAdmin(tester, AccountRole.administrator, data: data);
    await tester.tap(find.text('Facilities'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(AdminCommandButton, 'Schedules'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(AdminCommandButton, 'Assign task template'),
    );
    await tester.pumpAndSettle();

    expect(find.text('Block D'), findsOneWidget);
    expect(find.text('Select all results'), findsNothing);
    expect(find.text('Checklist'), findsNothing);
    final dropdown = find.byKey(const ValueKey('template'));
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    expect(find.text('Toilet Cleaning'), findsNothing);
    await tester.tap(find.text('Security Patrol').last);
    await tester.pumpAndSettle();
    expect(find.text('Check entrances'), findsOneWidget);
    expect(find.text('20'), findsOneWidget);

    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Air-conditioner Maintenance').last);
    await tester.pumpAndSettle();
    expect(find.text('Check entrances'), findsNothing);
    expect(find.text('Check the air filter'), findsOneWidget);
    expect(find.text('Test the thermostat'), findsOneWidget);
    expect(find.text('45'), findsOneWidget);

    final firstTask = find.widgetWithText(TextFormField, 'Task 1');
    await tester.ensureVisible(firstTask);
    await tester.enterText(firstTask, 'Inspect the Block D air filter');
    final remove = find.byTooltip('Remove task 2');
    await tester.ensureVisible(remove);
    await tester.tap(remove);
    await tester.pumpAndSettle();
    final addTask = find.text('Add task');
    await tester.ensureVisible(addTask);
    await tester.tap(addTask);
    await tester.pumpAndSettle();
    final secondTask = find.widgetWithText(TextFormField, 'Task 2');
    await tester.ensureVisible(secondTask);
    await tester.enterText(secondTask, 'Record the filter condition');

    final endDate = find.text('Ends on · Choose date');
    await tester.ensureVisible(endDate);
    await tester.tap(endDate);
    await tester.pumpAndSettle();
    final today = adminToday();
    final picker = find.byType(WorkerCalendarDialog);
    final todayLabel = MaterialLocalizations.of(tester.element(picker))
        .formatFullDate(today);
    await tester.tap(find.byTooltip(todayLabel));
    await tester.pumpAndSettle();

    final chooseTime = find.text('Choose time');
    await tester.ensureVisible(chooseTime);
    await tester.tap(chooseTime);
    await tester.pumpAndSettle();
    final cancelTime = find.descendant(
      of: find.byType(TimePickerDialog),
      matching: find.widgetWithText(TextButton, 'Cancel'),
    );
    expect(
      tester.widget<TextButton>(cancelTime).style,
      AdminCommandButton.pickerStyle,
    );
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    final generate = find.text('Auto Schedule');
    await tester.ensureVisible(generate);
    await tester.tap(generate);
    await tester.pumpAndSettle();

    expect(client.requests.single['target_facilities'], ['building']);
    expect(client.requests.single['target_template'], 'air-conditioner');
    expect(client.requests.single['work_minutes'], 45);
    const editedChecklist = [
      'Inspect the Block D air filter',
      'Record the filter condition',
    ];
    expect(client.requests.single['checklist_override'], editedChecklist);
    expect(find.text('Inspect the Block D air filter'), findsOneWidget);
    expect(find.text('Record the filter condition'), findsOneWidget);
    expect(find.text('Test the thermostat'), findsNothing);
    expect(find.text('Draft assignments'), findsOneWidget);
    expect(find.text('Test Technician'), findsOneWidget);
    final approve = find.text('Approve assignments');
    await tester.ensureVisible(approve);
    await tester.tap(approve);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: find.byType(AlertDialog), matching: approve),
    );
    await tester.pumpAndSettle();
    expect(client.requests.last['target_facilities'], ['building']);
    final reviewed = client.requests.last['reviewed'] as AdminRow;
    expect(reviewed['rows'], isNotEmpty);
    expect(reviewed['checklist'], editedChecklist);
    expect(data.taskTemplates.first['checklist'], [
      'Check the air filter',
      'Test the thermostat',
    ]);
    expect(find.text('1 assignments approved.'), findsOneWidget);
    await tester.ensureVisible(find.text('Facility schedules'));
    await tester.tap(find.text('Facility schedules'));
    await tester.pumpAndSettle();
    expect(find.text('Block D schedules'), findsOneWidget);
  });

  testWidgets('Facilities loads ten rows per page and searches all pages', (
    tester,
  ) async {
    final data = _TestAdministration()
      ..createdFacilities.addAll([
        for (var index = 1; index <= 12; index++)
          {
            'id': 'test-building-$index',
            'name': 'Facility ${index.toString().padLeft(2, '0')}',
            'facility_type': index == 12 ? 'outdoor_area' : 'building',
            'is_active': true,
            'effective_active': true,
          },
      ]);
    await _enterAdmin(tester, AccountRole.administrator, data: data);
    await tester.tap(find.text('Facilities'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<DataTable>(find.byType(DataTable)).rows,
      hasLength(10),
    );
    expect(find.text('Facility 12 ›'), findsNothing);
    final next = find.text('Next');
    await tester.ensureVisible(next);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(tester.widget<DataTable>(find.byType(DataTable)).rows, hasLength(3));
    expect(find.text('Facility 12 ›'), findsOneWidget);
    final search = find.byType(TextField);
    await tester.ensureVisible(search);
    await tester.enterText(search, 'Facility 02');
    await tester.tap(find.widgetWithText(AdminCommandButton, 'Search'));
    await tester.pumpAndSettle();
    expect(find.text('Facility 02 ›'), findsOneWidget);
    expect(find.text('Facility 12 ›'), findsNothing);
    await tester.enterText(search, 'Facility 12');
    await tester.tap(find.widgetWithText(AdminCommandButton, 'Search'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Facility 12 ›'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(AdminCommandButton, 'Edit facility'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('name')), 'Outdoor court');
    await tester.tap(find.widgetWithText(AdminCommandButton, 'Save changes'));
    await tester.pumpAndSettle();
    expect(find.text('Outdoor court'), findsOneWidget);
  });

  testWidgets(
    'Schedule picker pages locations and selects all filtered matches',
    (tester) async {
      final data = _TestAdministration()
        ..createdFacilities.addAll([
          for (var index = 1; index <= 51; index++)
            {
              'id': 'light-$index',
              'name': 'Light ${index.toString().padLeft(2, '0')}',
              'facility_type': 'asset',
              'parent_id': 'floor',
              'is_active': true,
              'effective_active': true,
            },
        ]);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AdminRangeSchedule(
                data: data,
                template: const {
                  'id': 'maintenance',
                  'title': 'Lighting Maintenance',
                  'category': 'Maintenance',
                  'duration_minutes': 30,
                },
                back: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final locationPanel = find.widgetWithText(AdminPanel, 'Facilities');
      final search = find.descendant(
        of: locationPanel,
        matching: find.byType(TextField),
      );
      await tester.enterText(search, 'Light');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('50 of 51 results · 0 selected'), findsOneWidget);

      final selectAll = find.text('Select all results');
      await tester.ensureVisible(selectAll);
      await tester.tap(selectAll);
      await tester.pumpAndSettle();
      expect(find.text('50 of 51 results · 51 selected'), findsOneWidget);

      final next = find.text('Next');
      await tester.ensureVisible(next);
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(find.text('1 of 51 results · 51 selected'), findsOneWidget);
      final last = find.widgetWithText(
        CheckboxListTile,
        'Block D / Level 1 / Light 51',
      );
      expect(tester.widget<CheckboxListTile>(last).value, isTrue);
      await tester.ensureVisible(last);
      await tester.tap(last);
      await tester.pumpAndSettle();
      expect(find.text('1 of 51 results · 50 selected'), findsOneWidget);

      await tester.ensureVisible(search);
      await tester.enterText(search, 'Light 01');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('1 of 1 results · 50 selected'), findsOneWidget);
      expect(find.text('Block D / Level 1 / Light 01'), findsOneWidget);
    },
  );

  testWidgets('Patrol bulk selection can use only top-level facilities', (
    tester,
  ) async {
    final data = _TestAdministration()
      ..createdFacilities.addAll([
        for (var index = 1; index <= 50; index++)
          {
            'id': 'building-$index',
            'name': 'Building ${index.toString().padLeft(2, '0')}',
            'facility_type': 'building',
            'effective_active': true,
          },
        {
          'id': 'lecture-hall',
          'name': 'Lecture Hall',
          'facility_type': 'building',
          'effective_active': true,
        },
        {
          'id': 'light',
          'name': 'Entrance Light',
          'facility_type': 'asset',
          'parent_id': 'floor',
          'effective_active': true,
        },
      ]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AdminRangeSchedule(
              data: data,
              template: const {
                'id': 'patrol',
                'title': 'Security Patrol',
                'category': 'Security Patrol',
                'duration_minutes': 60,
              },
              back: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final search = find.descendant(
      of: find.widgetWithText(AdminPanel, 'Facilities'),
      matching: find.byType(TextField),
    );
    Future<void> searchFor(String value) async {
      await tester.ensureVisible(search);
      await tester.enterText(search, value);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
    }

    Future<void> tapLabel(String label) async {
      final target = find.text(label);
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await searchFor('Entrance Light');
    await tapLabel('Block D / Level 1 / Entrance Light');
    expect(find.text('1 of 1 results · 1 selected'), findsOneWidget);

    await searchFor('');
    await tapLabel('Top-level facilities only');
    expect(find.text('50 of 52 results · 0 selected'), findsOneWidget);
    expect(find.text('Block D / Level 1'), findsNothing);

    await tapLabel('Select all results');
    expect(find.text('50 of 52 results · 52 selected'), findsOneWidget);
    await tapLabel('Next');
    final lectureHall = find.widgetWithText(CheckboxListTile, 'Lecture Hall');
    expect(tester.widget<CheckboxListTile>(lectureHall).value, isTrue);
    expect(find.text('2 of 52 results · 52 selected'), findsOneWidget);

    await searchFor('Entrance Light');
    expect(find.text('No facilities match these filters.'), findsOneWidget);
    await tapLabel('Top-level facilities only');
    expect(find.text('1 of 1 results · 53 selected'), findsOneWidget);
    final property = find.widgetWithText(
      CheckboxListTile,
      'Block D / Level 1 / Entrance Light',
    );
    expect(tester.widget<CheckboxListTile>(property).value, isTrue);
  });

  testWidgets(
    'Grouped patrol reviews and approves one route for the selection',
    (tester) async {
      final client = _GroupedPatrolClient();
      final data = _TestAdministration(emptyLists: true, client: client)
        ..createdFacilities.add({
          'id': 'block-k',
          'name': 'Block K',
          'facility_type': 'building',
          'effective_active': true,
        });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AdminRangeSchedule(
                data: data,
                template: const {
                  'id': 'patrol',
                  'title': 'Security Patrol',
                  'category': 'Security Patrol',
                  'duration_minutes': 20,
                },
                back: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> tapLabel(String label) async {
        final target = find.text(label);
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tapLabel('Top-level facilities only');
      await tapLabel('Select all results');
      await tapLabel('Schedule as one Security Patrol route');
      expect(
        find.text('Hourly · 60 minutes per round · 11 rounds per day'),
        findsOneWidget,
      );
      expect(
        find.text('8:00 AM–12:00 PM and 1:00 PM–8:00 PM · Malaysia time'),
        findsOneWidget,
      );
      expect(find.text('Work time per location (minutes)'), findsNothing);
      expect(find.text('Add time'), findsNothing);
      await tapLabel('Ends on · Choose date');
      final picker = find.byType(WorkerCalendarDialog);
      final date = tester.widget<WorkerCalendarDialog>(picker).selected;
      final todayLabel = MaterialLocalizations.of(tester.element(picker))
          .formatFullDate(date ?? adminToday());
      await tester.tap(find.byTooltip(todayLabel));
      await tester.pumpAndSettle();
      await tapLabel('Auto Schedule');

      expect(client.requests.single['target_facilities'], [
        'building',
        'block-k',
      ]);
      expect(client.requests.single['target_template'], 'patrol');
      expect(
        client.requests.single.keys,
        unorderedEquals([
          'target_facilities',
          'target_template',
          'first_date',
          'last_date',
        ]),
      );
      expect(find.text('Patrol route (2 facilities)'), findsOneWidget);
      await tapLabel('Route locations · 2 selected');
      expect(find.text('1. Block D\n2. Block K'), findsOneWidget);

      await tapLabel('Approve assignments');
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Approve assignments'),
        ),
      );
      await tester.pumpAndSettle();
      expect(client.requests.last['reviewed'], hasLength(1));
      expect(find.text('1 assignments approved.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Schedule opens the location and time form inline', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AdminRangeSchedule(
              data: _TestAdministration(),
              template: const {
                'id': 'cleaning',
                'title': 'Toilet Cleaning',
                'category': 'Toilet Cleaning',
                'duration_minutes': 90,
              },
              back: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final facilities = find.widgetWithText(AdminPanel, 'Toilets to clean');
    final timing = find.widgetWithText(AdminPanel, 'Dates and times');
    expect(tester.getTopLeft(timing).dy, tester.getTopLeft(facilities).dy);
    expect(
      tester.getTopLeft(timing).dx,
      greaterThan(tester.getTopRight(facilities).dx),
    );
    expect(tester.getTopRight(timing).dx, closeTo(1440, 1));

    tester.view.physicalSize = const Size(600, 850);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(timing).dx, tester.getTopLeft(facilities).dx);
    expect(
      tester.getTopLeft(timing).dy,
      greaterThan(tester.getBottomLeft(facilities).dy),
    );
    expect(tester.getSize(timing).width, closeTo(600, 1));

    expect(find.text('Choose locations and times'), findsNothing);
    expect(find.text('Toilets to clean'), findsOneWidget);
    expect(find.text('Block D / Level 1 / Female Toilet'), findsOneWidget);
    expect(find.text('Block D / Level 1'), findsNothing);
    expect(find.text('Auto Schedule'), findsOneWidget);
    await tester.ensureVisible(find.text('Auto Schedule'));
    await tester.tap(find.text('Auto Schedule'));
    await tester.pumpAndSettle();
    expect(find.text('Select at least one location.'), findsOneWidget);

    final today = adminToday();
    final startButton = find.text('Starts on · ${isoDate(today)}');
    await tester.ensureVisible(startButton);
    await tester.tap(startButton);
    await tester.pumpAndSettle();
    expect(find.text('Choose start date'), findsOneWidget);
    await tester.tap(find.byTooltip('Close calendar'));
    await tester.pumpAndSettle();

    Future<void> selectRepeat(String current, String next) async {
      final repeat = find.byKey(const ValueKey('frequency'));
      await tester.ensureVisible(repeat);
      await tester.tap(
        find.descendant(of: repeat, matching: find.text(current)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(next).last);
      await tester.pumpAndSettle();
    }

    Future<void> selectEnd(int interval) async {
      final endButton = find.text('Ends on · Choose date');
      await tester.ensureVisible(endButton);
      await tester.tap(endButton);
      await tester.pumpAndSettle();
      final picker = find.byType(WorkerCalendarDialog);
      final calendar = tester.widget<WorkerCalendarDialog>(picker);
      final firstRepeat = today.add(Duration(days: interval));
      final nextRepeat = firstRepeat.add(Duration(days: interval));
      expect(DateUtils.isSameDay(calendar.firstDate, firstRepeat), isTrue);
      expect(calendar.selectableDay!(today), isFalse);
      expect(
        calendar.selectableDay!(firstRepeat.subtract(const Duration(days: 1))),
        isFalse,
      );
      expect(calendar.selectableDay!(firstRepeat), isTrue);
      expect(
        calendar.selectableDay!(firstRepeat.add(const Duration(days: 1))),
        isFalse,
      );
      expect(calendar.selectableDay!(nextRepeat), isTrue);
      final label = MaterialLocalizations.of(tester.element(picker))
          .formatFullDate(firstRepeat);
      await tester.tap(find.byTooltip(label));
      await tester.pumpAndSettle();
      expect(find.text('Ends on · ${isoDate(firstRepeat)}'), findsOneWidget);
    }

    await selectRepeat('Daily', 'Weekly');
    await selectEnd(7);
    await selectRepeat('Weekly', 'Monthly');
    await selectEnd(30);

    final timeButton = find.text('Choose time');
    await tester.ensureVisible(timeButton);
    await tester.tap(timeButton);
    await tester.pumpAndSettle();
    expect(find.text('Start time · Malaysia time'), findsOneWidget);
    final timeInputs = find.descendant(
      of: find.byType(TimePickerDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(timeInputs.at(0), '4');
    await tester.tap(
      find.descendant(
        of: find.byType(TimePickerDialog),
        matching: find.text('PM'),
      ),
    );
    await tester.enterText(timeInputs.at(1), '37');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('4:37 PM'), findsOneWidget);
  });

  testWidgets('Review selects a task, date and assigned worker', (
    tester,
  ) async {
    final data = _TestAdministration();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AdminScheduleReview(data: data, back: () {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(CalendarDatePicker), findsNothing);
    expect(find.text('Zone'), findsNothing);
    await tester.tap(find.text('Toilet Cleaning'));
    await tester.pumpAndSettle();
    final picker = tester.widget<CalendarDatePicker>(
      find.byType(CalendarDatePicker),
    );
    final today = adminToday();
    final day = DateTime(today.year, today.month, today.day - 1);
    picker.onDateChanged(day);
    await tester.pumpAndSettle();
    expect(data.reviewDay, day);
    expect(find.text('Block D'), findsOneWidget);
    expect(find.text('11:00 AM–12:30 PM'), findsOneWidget);
    expect(find.text('Overdue'), findsOneWidget);
    final field = find.byType(TextField);
    await tester.ensureVisible(field);
    await tester.enterText(field, 'HIDAYAH');
    await tester.pumpAndSettle();
    expect(find.text('Nur Hidayah · EMP-CLEAN-11'), findsOneWidget);
    await tester.enterText(field, 'Faiz');
    await tester.pumpAndSettle();
    expect(find.text('No assignments match that worker name.'), findsOneWidget);
    expect(find.text('Nur Hidayah · EMP-CLEAN-11'), findsNothing);
  });
}
