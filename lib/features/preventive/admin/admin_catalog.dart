import 'package:flutter/material.dart';

import '../../corrective/corrective_room_qr.dart';
import 'admin_data.dart';
import 'admin_scheduling.dart';
import 'admin_task_template_form.dart';
import 'admin_widgets.dart';

const _types = {
  'building': 'Building',
  'floor': 'Floor',
  'room': 'Space',
  'outdoor_area': 'Outdoor area',
  'asset': 'Property',
  'other': 'Other',
};

const _facilityTypeLabelKey = 'facility_type_label';

String? _facilityTypeLabel(AdminRow row) {
  final label = (row['metadata'] as Map?)?[_facilityTypeLabelKey];
  return label is String && label.trim().isNotEmpty
      ? label
      : _types[row['facility_type']];
}

const _childTypes = {
  'building': ['floor', 'room', 'asset'],
  'floor': ['room', 'asset'],
  'room': ['asset'],
  'asset': <String>[],
};
const _addLabels = {
  'floor': 'Add level',
  'room': 'Add Space',
  'asset': 'Add property',
};

String taskCategory(AdminRow row) {
  const legacy = {
    'Toilet Cleaning': 'Cleaning',
    'Facility Safety Inspection': 'Inspection',
    'Mosquito Control Site Check': 'Pest Control',
  };
  final title = row['title'] as String;
  final category = row['category'] as String;
  return legacy[title] == category ? title : category;
}

bool isToilet(AdminRow row) =>
    row['facility_type'] == 'room' &&
    (row['metadata'] as Map?)?['room_type'] == 'toilet';

Map<String, String> namedOptions(List<AdminRow> rows, {String name = 'name'}) =>
    {for (final row in rows) row['id'] as String: row[name] as String};

String pathFor(AdminRow start, Map<dynamic, AdminRow> byId) {
  final names = <String>[];
  final visited = <Object?>{};
  for (
    AdminRow? row = start;
    row != null && visited.add(row['id']);
    row = byId[row['parent_id']]
  ) {
    names.add(row['name'] as String);
  }
  return names.reversed.join(' / ');
}

class AdminFacilities extends StatefulWidget {
  const AdminFacilities({super.key, required this.data, required this.padding});
  final AdminData data;
  final EdgeInsets padding;

  @override
  State<AdminFacilities> createState() => _AdminFacilitiesState();
}

class _AdminFacilitiesState extends State<AdminFacilities> {
  final navigator = GlobalKey<NavigatorState>();
  final revision = ValueNotifier(0);

  @override
  void dispose() {
    revision.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => NavigatorPopHandler<void>(
    onPopWithResult: (_) => navigator.currentState?.pop(),
    child: Navigator(key: navigator, onGenerateRoute: (_) => facilityRoute([])),
  );

  Route<void> facilityRoute(List<String> trail) => MaterialPageRoute<void>(
    settings: RouteSettings(name: trail.isEmpty ? '/' : trail.last),
    builder: (_) => SingleChildScrollView(
      padding: widget.padding,
      child: _FacilityPage(
        data: widget.data,
        revision: revision,
        trail: trail,
        open: (id) =>
            navigator.currentState!.push<void>(facilityRoute([...trail, id])),
      ),
    ),
  );
}

class _FacilityPage extends StatefulWidget {
  const _FacilityPage({
    required this.data,
    required this.revision,
    required this.trail,
    required this.open,
  });

  final AdminData data;
  final ValueNotifier<int> revision;
  final List<String> trail;
  final ValueChanged<String> open;

  @override
  State<_FacilityPage> createState() => _FacilityPageState();
}

class _FacilityPageState extends State<_FacilityPage> {
  AdminData get data => widget.data;
  List<String> get trail => widget.trail;
  int page = 0;
  String search = '';
  ({AdminRow facility, String path})? schedule;
  late Future<FacilityPage> listing = data.facilityPage(trail, search, page);

  @override
  void initState() {
    super.initState();
    widget.revision.addListener(reload);
  }

  @override
  void dispose() {
    widget.revision.removeListener(reload);
    super.dispose();
  }

  void reload() {
    final next = data.facilityPage(trail, search, page);
    setState(() {
      listing = next;
    });
  }

  void _catalogChanged() => widget.revision.value++;

  void backTo(String route) =>
      Navigator.of(context).popUntil(ModalRoute.withName(route));

  Future<void> edit({
    AdminRow? row,
    AdminRow? parent,
    String? childType,
  }) async {
    final metadata = Map<String, dynamic>.from(
      row?['metadata'] as Map? ?? const {},
    );
    final createType = parent == null ? 'building' : childType;
    final addLabel = parent == null
        ? 'Create facility'
        : _addLabels[createType] ?? 'Add sub-location';
    final saved = await adminForm(
      context,
      row != null ? 'Edit facility' : addLabel,
      {
        'name': row?['name'],
        'facility_type': row?['facility_type'] ?? createType ?? 'room',
        _facilityTypeLabelKey: metadata[_facilityTypeLabelKey],
        'toilet': false,
      },
      (values, refresh) => [
        const SizedBox(height: 12),
        if (parent != null && row == null)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Text('Inside ${parent['name']}'),
          ),
        adminText(
          values,
          'name',
          switch (createType) {
            'floor' when row == null => 'Level name',
            'room' when row == null => 'Space name',
            'asset' when row == null => 'Property name',
            _ => 'Facility name',
          },
          required: true,
          max: 120,
        ),
        adminText(values, _facilityTypeLabelKey, 'Type', max: 120),
        if (row != null || createType == null)
          adminSelect(
            values,
            'facility_type',
            'Hierarchy type',
            _types,
            refresh,
            required: true,
          ),
        if (row != null)
          Text(
            'Parent facility · ${row['parent_id'] == null ? 'No parent' : parent?['name'] ?? 'Current parent'}',
          ),
        if (row == null && values['facility_type'] == 'room')
          adminCheck(values, 'toilet', 'Mark as toilet', refresh),
        if (row == null && values['facility_type'] == 'room')
          const Text('This space gets a permanent reporting QR when saved.'),
      ],
      (values) async {
        final updatedMetadata = {...metadata};
        final type = values['facility_type'];
        final customType = optionalField(values, _facilityTypeLabelKey);
        if (type == 'room' &&
            (values['toilet'] == true ||
                customType?.toLowerCase() == 'toilet')) {
          updatedMetadata['room_type'] = 'toilet';
        } else if (type != 'room' && updatedMetadata['room_type'] == 'toilet') {
          updatedMetadata.remove('room_type');
        }
        final displayType =
            customType ??
            (updatedMetadata['room_type'] == 'toilet' ? 'Toilet' : null);
        if (displayType == null) {
          updatedMetadata.remove(_facilityTypeLabelKey);
        } else {
          updatedMetadata[_facilityTypeLabelKey] = displayType;
        }
        final payload = {
          'name': fieldText(values, 'name'),
          'facility_type': type,
          'metadata': updatedMetadata,
          if (row == null) 'parent_id': parent?['id'],
        };
        await data.saveFacility(payload, id: row?['id'] as String?);
      },
      action: row == null ? addLabel : 'Save changes',
      dialogTheme: adminCatalogDialogTheme(context),
      useCommandButton: true,
    );
    if (saved && mounted) {
      if (row == null) {
        search = '';
        page = 0;
      }
      _catalogChanged();
      adminMessage(context, 'Facility saved.');
    }
  }

  Future<void> _deactivateRecord(AdminRow row) async {
    final saved = await adminDeactivate(
      context,
      'Deactivate facility?',
      'Assigned and in-progress work orders for ${row['name']} and its sub-locations will be cancelled. Submitted and completed work orders will be kept.',
      () => data.write(
        data
            .table('preventive_facility')
            .update({'is_active': false})
            .eq('id', row['id'])
            .eq('is_active', true),
      ),
    );
    if (saved && mounted) {
      _catalogChanged();
      adminMessage(context, 'Facility deactivated.');
    }
  }

  Future<void> _deleteRecord(AdminRow row) async {
    final id = row['id'] as String;
    final Set<String> reviewedIds;
    try {
      reviewedIds = await data.facilityBranch(id);
    } catch (error) {
      if (mounted) adminMessage(context, adminError(error));
      return;
    }
    if (!mounted) return;
    final sublocations = reviewedIds.length - 1;
    final description = switch (sublocations) {
      0 => 'Permanently delete ${row['name']}?',
      1 => 'Permanently delete ${row['name']} and its sub-location?',
      _ =>
        'Permanently delete ${row['name']} and its $sublocations sub-locations?',
    };
    final saved = await adminForm(
      context,
      'Delete facility entry?',
      {},
      (_, _) => [Text(description)],
      (_) => data.deleteFacilityBranch(id, reviewedIds),
      action: 'Delete',
      dialogTheme: adminCatalogDialogTheme(context),
      useCommandButton: true,
    );
    if (!saved || !mounted) return;
    page = 0;
    _catalogChanged();
    adminMessage(context, 'Facility deleted.');
    if (id == trail.lastOrNull) {
      backTo(trail.length > 1 ? trail[trail.length - 2] : '/');
    }
  }

  Widget _deleteAction(AdminRow row) => AdminCommandButton(
    label: 'Delete',
    icon: Icons.delete_outline,
    onPressed: () => _deleteRecord(row),
  );

  Widget _roomQrAction(AdminRow room, Map<dynamic, AdminRow> byId) =>
      AdminCommandButton(
        label: 'Reporting QR',
        icon: Icons.qr_code,
        onPressed: () => showCorrectiveRoomQr(
          context,
          roomId: room['id'] as String,
          roomPath: pathFor(room, byId),
        ),
      );

  Widget _facilityWorkQrAction(
    AdminRow facility,
    Map<dynamic, AdminRow> byId,
  ) => AdminCommandButton(
    label: 'Work QR',
    icon: Icons.qr_code_2,
    onPressed: () async {
      final id = facility['id'] as String;
      try {
        final code = await data.facilityWorkQr(id);
        if (!mounted) return;
        if (code == null) {
          adminMessage(context, 'This facility has no work QR code.');
          return;
        }
        showFacilityWorkQr(
          context,
          facilityId: id,
          facilityPath: pathFor(facility, byId),
          code: code,
        );
      } catch (error) {
        if (mounted) adminMessage(context, adminError(error));
      }
    },
  );

  Widget body(FacilityPage result) {
    final byId = {for (final row in result.trail) row['id']: row};
    final parent = trail.isEmpty ? null : byId[trail.last];
    if (trail.isNotEmpty && parent == null) {
      return TextButton(
        onPressed: () => backTo('/'),
        child: const Text('Back to Facilities'),
      );
    }
    final currentType = parent?['facility_type'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (parent != null)
          Wrap(
            children: [
              adminAction('Facilities', () => backTo('/')),
              for (final id in trail.take(trail.length - 1))
                if (byId[id] case final node?)
                  adminAction('/ ${node['name']}', () => backTo(id)),
            ],
          ),
        AdminHeading(
          (parent?['name'] as String?) ?? 'Facilities',
          subtitle: switch (currentType) {
            'building' => 'Levels, spaces and properties in this building.',
            'floor' => 'Spaces and properties on this level.',
            'room' => 'Equipment and other properties in this space.',
            'asset'
                when byId[parent?['parent_id']]?['facility_type'] == 'room' =>
              'Space property',
            'asset' => 'Facility property',
            _ => 'Open a facility to see its locations and properties.',
          },
          actions: [
            if (parent != null && currentType != 'asset')
              _facilityWorkQrAction(parent, byId),
            if (parent != null && currentType == 'room')
              _roomQrAction(parent, byId),
            if (parent != null && currentType != 'asset')
              AdminCommandButton(
                label: 'Edit facility',
                icon: Icons.edit_outlined,
                onPressed: () =>
                    edit(row: parent, parent: byId[parent['parent_id']]),
              ),
            if (parent != null)
              AdminCommandButton(
                label: 'Schedules for this location',
                icon: Icons.calendar_month_outlined,
                onPressed: () => setState(() {
                  schedule = (facility: parent, path: pathFor(parent, byId));
                }),
              ),
            if (parent == null)
              AdminCommandButton(label: 'Create facility', onPressed: edit)
            else
              for (final childType in _childTypes[currentType] ?? const [null])
                AdminCommandButton(
                  label: _addLabels[childType] ?? 'Add sub-location',
                  icon: switch (childType) {
                    'floor' => Icons.layers_outlined,
                    'room' => Icons.meeting_room_outlined,
                    'asset' => Icons.inventory_2_outlined,
                    _ => null,
                  },
                  onPressed: () => edit(parent: parent, childType: childType),
                ),
          ],
        ),
        if (currentType == 'asset')
          AdminTable(
            ['Type', 'Status', 'Actions'],
            [
              [
                adminCell(_facilityTypeLabel(parent!)),
                _facilityStatusBadge(parent),
                adminCommandRow([
                  AdminCommandButton.edit(
                    onPressed: () =>
                        edit(row: parent, parent: byId[parent['parent_id']]),
                  ),
                  if (parent['is_active'] == true)
                    AdminCommandButton.deactivate(
                      onPressed: () => _deactivateRecord(parent),
                    ),
                  _deleteAction(parent),
                ]),
              ],
            ],
            empty: 'No property details.',
            darkHeading: true,
          )
        else ...[
          AdminSearch(
            'Search by name',
            (value) {
              search = value;
              page = 0;
              reload();
            },
            key: ValueKey((trail, search)),
            initial: search,
          ),
          AdminTable(
            ['Facility', 'Type', 'Status', 'Actions'],
            [
              for (final row in result.rows)
                [
                  adminAction(
                    '${row['name']} ›',
                    () => widget.open(row['id'] as String),
                  ),
                  adminCell(_facilityTypeLabel(row)),
                  _facilityStatusBadge(row),
                  adminCommandRow([
                    if (row['facility_type'] != 'asset')
                      _facilityWorkQrAction(row, byId),
                    if (row['facility_type'] == 'room')
                      _roomQrAction(row, byId),
                    AdminCommandButton.edit(
                      onPressed: () => edit(row: row, parent: parent),
                    ),
                    AdminCommandButton(
                      label: 'Schedules',
                      icon: Icons.calendar_month_outlined,
                      onPressed: () => setState(() {
                        schedule = (facility: row, path: pathFor(row, byId));
                      }),
                    ),
                    if (row['is_active'] == true)
                      AdminCommandButton.deactivate(
                        onPressed: () => _deactivateRecord(row),
                      ),
                    if (const {
                      'floor',
                      'room',
                      'asset',
                    }.contains(row['facility_type']))
                      _deleteAction(row),
                  ]),
                ],
            ],
            empty: search.isNotEmpty
                ? 'No locations match your search.'
                : switch (currentType) {
                    'building' => 'No levels, rooms or properties added yet.',
                    'floor' => 'No rooms or properties added yet.',
                    'room' => 'No properties added yet.',
                    _ => 'No facilities added yet.',
                  },
            emptyIllustration: 'assets/facilities/empty-locations.png',
            darkHeading: true,
          ),
          if (page > 0 || result.hasNext)
            AdminPager(
              page: page,
              next: result.hasNext,
              change: (number) {
                page = number;
                reload();
              },
            ),
        ],
      ],
    );
  }

  AdminStatusBadge _facilityStatusBadge(AdminRow row) => AdminStatusBadge(
    active: row['is_active'] == true && row['effective_active'] == true,
    inactiveLabel: row['is_active'] == true ? 'Parent inactive' : 'Inactive',
  );

  @override
  Widget build(BuildContext context) {
    if (schedule case final location?) {
      return AdminFacilitySchedules(
        data: data,
        facility: location.facility,
        facilityPath: location.path,
        back: () => setState(() => schedule = null),
      );
    }
    return AdminLoad(listing, body, retry: reload);
  }
}

class AdminTaskTemplates extends StatefulWidget {
  const AdminTaskTemplates({super.key, required this.data});
  final AdminData data;

  @override
  State<AdminTaskTemplates> createState() => _AdminTaskTemplatesState();
}

class _AdminTaskTemplatesState extends State<AdminTaskTemplates> {
  AdminData get data => widget.data;
  String search = '';
  int page = 0;
  late var listing = load();
  bool openingEditor = false;
  AdminRow? template;

  Future<List<AdminRow>> load() async {
    var query = data.table('preventive_task_definition').select(taskFields);
    if (search.isNotEmpty) {
      final escaped = search.replaceAllMapped(
        RegExp(r'[\\%_]'),
        (value) => '\\${value[0]}',
      );
      query = query.ilike('title', '%$escaped%');
    }
    return query
        .order('title', ascending: true)
        .order('id')
        .range(page * 25, (page + 1) * 25);
  }

  void reload() {
    final next = load();
    setState(() {
      listing = next;
    });
  }

  void back() => setState(() {
    template = null;
    listing = load();
  });

  Future<void> edit([AdminRow? row]) async {
    if (openingEditor) return;
    openingEditor = true;
    try {
      final (categories, workerRoles) = await (
        data.taskCategories(),
        data.workerJobRoles(),
      ).wait;
      if (!mounted) return;
      final saved = await showTaskTemplateForm(
        context,
        data: data,
        categories: categories,
        workerRoles: workerRoles,
        template: row,
        existingCategory: row == null ? null : taskCategory(row),
      );
      if (!saved || !mounted) return;
      if (row == null) {
        search = '';
        page = 0;
      }
      reload();
      adminMessage(context, 'Task checklist saved.');
    } catch (error) {
      if (mounted) adminMessage(context, adminError(error));
    } finally {
      openingEditor = false;
    }
  }

  Future<void> _deactivateRecord(AdminRow row) async {
    final saved = await adminDeactivate(
      context,
      'Deactivate task template?',
      'New work orders for ${row['title']} will be blocked. Existing work orders will be kept.',
      () => data.write(
        data
            .table('preventive_task_definition')
            .update({'is_active': false})
            .eq('id', row['id'])
            .eq('is_active', true),
      ),
    );
    if (saved && mounted) {
      reload();
      adminMessage(context, 'Task template deactivated.');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (template case final row?) {
      return AdminRangeSchedule(data: data, template: row, back: back);
    }
    return AdminLoad(listing, (rows) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AdminHeading(
            'Task Template',
            subtitle: 'Manage reusable checklists and task requirements.',
            actions: [
              AdminCommandButton(
                label: 'Create Task Check List',
                onPressed: edit,
              ),
            ],
          ),
          AdminSearch(
            'Search by title',
            (value) {
              search = value;
              page = 0;
              reload();
            },
            key: ValueKey(search),
            initial: search,
          ),
          AdminTable(
            ['Title', 'Category', 'Status', 'Actions'],
            [
              for (final row in rows.take(25))
                [
                  adminCell(row['title']),
                  adminCell(taskCategory(row)),
                  AdminStatusBadge(active: row['is_active'] == true),
                  adminCommandRow([
                    AdminCommandButton(
                      label: 'View',
                      icon: Icons.visibility_outlined,
                      onPressed: () => showTaskTemplateDetails(
                        context,
                        row,
                        category: taskCategory(row),
                      ),
                    ),
                    AdminCommandButton.edit(onPressed: () => edit(row)),
                    if (row['is_active'] == true) ...[
                      if ((row['cleaning_space_types'] as List? ?? const [])
                          .isEmpty)
                        AdminCommandButton(
                          label: 'Schedule',
                          icon: Icons.event_available_outlined,
                          onPressed: () => setState(() => template = row),
                        ),
                      AdminCommandButton.deactivate(
                        onPressed: () => _deactivateRecord(row),
                      ),
                    ],
                  ]),
                ],
            ],
            empty: search.isEmpty
                ? 'No task templates yet.'
                : 'No task templates match your search.',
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
      );
    }, retry: reload);
  }
}
