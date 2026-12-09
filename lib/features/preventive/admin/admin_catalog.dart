import 'package:flutter/material.dart';

import '../../corrective/corrective_facility_qr_screen.dart';
import '../../corrective/corrective_room_qr.dart';
import 'admin_data.dart';
import 'admin_location_picker.dart' show ModernAdminPalette;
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

IconData _facilityTypeIcon(String? type, {bool toilet = false}) {
  if (toilet) return Icons.wc_rounded;
  return switch (type) {
    'building' => Icons.apartment_rounded,
    'floor' => Icons.layers_rounded,
    'room' => Icons.meeting_room_rounded,
    'outdoor_area' => Icons.park_rounded,
    'asset' => Icons.inventory_2_rounded,
    _ => Icons.location_city_rounded,
  };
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
    builder: (_) => ColoredBox(
      color: ModernAdminPalette.canvas,
      child: SingleChildScrollView(
        padding: widget.padding,
        child: _FacilityPage(
          data: widget.data,
          revision: revision,
          trail: trail,
          open: (id) =>
              navigator.currentState!.push<void>(facilityRoute([...trail, id])),
          openHistory: () =>
              navigator.currentState!.push<void>(historyRoute()),
        ),
      ),
    ),
  );

  Route<void> historyRoute() => MaterialPageRoute<void>(
    settings: const RouteSettings(name: '/history'),
    builder: (_) => ColoredBox(
      color: ModernAdminPalette.canvas,
      child: SingleChildScrollView(
        padding: widget.padding,
        child: _FacilityHistoryPage(
          data: widget.data,
          revision: revision,
          onBack: () => navigator.currentState?.pop(),
        ),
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
    required this.openHistory,
  });

  final AdminData data;
  final ValueNotifier<int> revision;
  final List<String> trail;
  final ValueChanged<String> open;
  final VoidCallback openHistory;

  @override
  State<_FacilityPage> createState() => _FacilityPageState();
}

class _FacilityPageState extends State<_FacilityPage> {
  final _searchController = TextEditingController();
  AdminData get data => widget.data;
  List<String> get trail => widget.trail;
  int page = 0;
  String search = '';
  late Future<FacilityPage> listing = data.facilityPage(trail, search, page);

  @override
  void initState() {
    super.initState();
    widget.revision.addListener(reload);
  }

  @override
  void dispose() {
    widget.revision.removeListener(reload);
    _searchController.dispose();
    super.dispose();
  }

  void reload() {
    final next = data.facilityPage(trail, search, page);
    setState(() {
      listing = next;
    });
  }

  void _applySearch(String value) {
    search = value.trim();
    page = 0;
    reload();
  }

  void _catalogChanged() => widget.revision.value++;

  void backTo(String route) =>
      Navigator.of(context).popUntil(ModalRoute.withName(route));

  Future<void> edit({
    AdminRow? row,
    AdminRow? parent,
    String? childType,
  }) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _FacilityEditorDialog(
        data: data,
        row: row,
        parent: parent,
        childType: childType,
      ),
    );
    if (saved == true && mounted) {
      if (row == null) {
        search = '';
        _searchController.clear();
        page = 0;
      }
      _catalogChanged();
      adminMessage(context, 'Facility saved.');
    }
  }

  Future<void> _deactivateRecord(AdminRow row) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _DeactivateFacilityDialog(
        row: row,
        onConfirm: () => data.write(
          data
              .table('preventive_facility')
              .update({'is_active': false})
              .eq('id', row['id'])
              .eq('is_active', true),
        ),
      ),
    );
    if (saved == true && mounted) {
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
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _DeleteFacilityDialog(
        row: row,
        sublocations: sublocations,
        onConfirm: () => data.deleteFacilityBranch(id, reviewedIds),
      ),
    );
    if (saved != true || !mounted) return;
    page = 0;
    _catalogChanged();
    adminMessage(context, 'Facility deleted.');
    if (id == trail.lastOrNull) {
      backTo(trail.length > 1 ? trail[trail.length - 2] : '/');
    }
  }

  Future<void> _openWorkQr(AdminRow facility, Map<dynamic, AdminRow> byId) =>
      configureFacilityQr(
        context,
    data.facilityQrRepository,
        facility: (
          id: facility['id'] as String,
          label: pathFor(facility, byId),
        ),
      );

  Widget _workQrButton(
    AdminRow facility,
    Map<dynamic, AdminRow> byId, {
    bool header = false,
  }) => OutlinedButton.icon(
    style: OutlinedButton.styleFrom(
      foregroundColor: ModernAdminPalette.inkSecondary,
      backgroundColor: ModernAdminPalette.surface,
      side: const BorderSide(color: ModernAdminPalette.border),
      padding: EdgeInsets.symmetric(
        horizontal: header ? 17 : 14,
        vertical: header ? 14 : 11,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    onPressed: () => _openWorkQr(facility, byId),
    icon: Icon(
      Icons.qr_code_2_rounded,
      size: header ? 18 : 17,
      color: ModernAdminPalette.indigo,
    ),
    label: const Text(
      'Set up / view QR',
      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
    ),
  );

  Widget _roomQrButton(
    AdminRow room,
    Map<dynamic, AdminRow> byId, {
    bool header = false,
  }) => FilledButton.tonalIcon(
    style: FilledButton.styleFrom(
      backgroundColor: ModernAdminPalette.emeraldSoft,
      foregroundColor: ModernAdminPalette.emeraldDark,
      side: const BorderSide(color: ModernAdminPalette.emeraldBorder),
      padding: EdgeInsets.symmetric(
        horizontal: header ? 17 : 14,
        vertical: header ? 14 : 11,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    onPressed: () => showCorrectiveRoomQr(
      context,
      roomId: room['id'] as String,
      roomPath: pathFor(room, byId),
    ),
    icon: Icon(Icons.qr_code_rounded, size: header ? 18 : 17),
    label: const Text(
      'Reporting QR',
      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
    ),
  );

  Widget _editButton(
    VoidCallback onPressed, {
    String label = 'Edit',
    bool header = false,
  }) => FilledButton.tonalIcon(
    style: FilledButton.styleFrom(
      backgroundColor: ModernAdminPalette.indigoSoft,
      foregroundColor: ModernAdminPalette.indigoDark,
      padding: EdgeInsets.symmetric(
        horizontal: header ? 17 : 15,
        vertical: header ? 14 : 11,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    onPressed: onPressed,
    icon: Icon(Icons.edit_outlined, size: header ? 18 : 17),
    label: Text(
      label,
      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
    ),
  );

  Widget _deactivateButton(VoidCallback onPressed) => OutlinedButton.icon(
    style: OutlinedButton.styleFrom(
      foregroundColor: ModernAdminPalette.amberDark,
      backgroundColor: ModernAdminPalette.amberSoft,
      side: const BorderSide(color: ModernAdminPalette.amberBorder),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    onPressed: onPressed,
    icon: const Icon(Icons.block_rounded, size: 17),
    label: const Text(
      'Deactivate',
      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
    ),
  );

  Widget _deleteButton(VoidCallback onPressed) => OutlinedButton.icon(
    style: OutlinedButton.styleFrom(
      foregroundColor: ModernAdminPalette.roseDark,
      backgroundColor: ModernAdminPalette.roseSoft,
      side: const BorderSide(color: ModernAdminPalette.roseBorder),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    onPressed: onPressed,
    icon: const Icon(Icons.delete_outline_rounded, size: 17),
    label: const Text(
      'Delete',
      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
    ),
  );

  Widget _statusPill(AdminRow row) {
    final active = row['is_active'] == true && row['effective_active'] == true;
    final parentInactive = row['is_active'] == true && !active;
    final label = active
        ? 'Active'
        : parentInactive
        ? 'Parent inactive'
        : 'Inactive';
    final bg = active
        ? ModernAdminPalette.emeraldSoft
        : parentInactive
        ? ModernAdminPalette.amberSoft
        : ModernAdminPalette.subtle;
    final border = active
        ? ModernAdminPalette.emeraldBorder
        : parentInactive
        ? ModernAdminPalette.amberBorder
        : ModernAdminPalette.border;
    final dot = active
        ? ModernAdminPalette.emerald
        : parentInactive
        ? ModernAdminPalette.amber
        : ModernAdminPalette.inkFaint;
    final fg = active
        ? ModernAdminPalette.emeraldDark
        : parentInactive
        ? ModernAdminPalette.amberDark
        : ModernAdminPalette.inkMuted;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, size: 7, color: dot),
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
  }

  Widget _typePill(AdminRow row) {
    final label = _facilityTypeLabel(row) ?? 'Facility';
    final toilet = isToilet(row);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: toilet
            ? ModernAdminPalette.indigoSoft
            : ModernAdminPalette.subtle,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: toilet
              ? ModernAdminPalette.indigoBorder
              : ModernAdminPalette.border,
        ),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: toilet
              ? ModernAdminPalette.indigoDark
              : ModernAdminPalette.inkSecondary,
        ),
      ),
    );
  }

  Widget _breadcrumbs(AdminRow parent, Map<dynamic, AdminRow> byId) => Container(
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
        _BreadcrumbChip(
          label: 'Facilities',
          icon: Icons.apartment_rounded,
          onTap: () => backTo('/'),
        ),
        for (final id in trail.take(trail.length - 1))
          if (byId[id] case final node?) ...[
            const Icon(
              Icons.chevron_right_rounded,
              size: 16,
              color: ModernAdminPalette.inkFaint,
            ),
            _BreadcrumbChip(
              label: (node['name'] ?? '').toString(),
              onTap: () => backTo(id),
            ),
          ],
        const Icon(
          Icons.chevron_right_rounded,
          size: 16,
          color: ModernAdminPalette.inkFaint,
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: ModernAdminPalette.indigoSoft,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            (parent['name'] ?? '').toString(),
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: ModernAdminPalette.indigoDark,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _buildAssetDetailCard(
    AdminRow asset,
    Map<dynamic, AdminRow> byId,
  ) => Container(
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
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          child: const Row(
            children: [
              Expanded(child: _FacilityHeader('TYPE')),
              SizedBox(width: 140, child: _FacilityHeader('STATUS')),
              SizedBox(
                width: 368,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: _FacilityHeader('ACTIONS'),
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: ModernAdminPalette.border),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: _typePill(asset),
                ),
              ),
              SizedBox(
                width: 140,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: _statusPill(asset),
                ),
              ),
              SizedBox(
                width: 368,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    _editButton(
                      () => edit(row: asset, parent: byId[asset['parent_id']]),
                    ),
                    if (asset['is_active'] == true) ...[
                      const SizedBox(width: 8),
                      _deactivateButton(() => _deactivateRecord(asset)),
                    ],
                    const SizedBox(width: 8),
                    _deleteButton(() => _deleteRecord(asset)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget body(FacilityPage result) {
    final byId = {for (final row in result.trail) row['id']: row};
    final parent = trail.isEmpty ? null : byId[trail.last];
    if (trail.isNotEmpty && parent == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: FilledButton.tonalIcon(
          style: FilledButton.styleFrom(
            backgroundColor: ModernAdminPalette.indigoSoft,
            foregroundColor: ModernAdminPalette.indigoDark,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(11),
            ),
          ),
          onPressed: () => backTo('/'),
          icon: const Icon(Icons.arrow_back_rounded, size: 18),
          label: const Text(
            'Back to Facilities',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      );
    }

    final currentType = parent?['facility_type'] as String?;
    final childTypes = parent == null
        ? const <String?>[]
        : (_childTypes[currentType] ?? const <String?>[null]);
    final headingTitle = (parent?['name'] as String?) ?? 'Facilities';
    final headingSubtitle = switch (currentType) {
      'building' => 'Levels, spaces and properties in this building.',
      'floor' => 'Spaces and properties on this level.',
      'room' => 'Equipment and other properties in this space.',
      'asset' when byId[parent?['parent_id']]?['facility_type'] == 'room' =>
        'Space property details and lifecycle controls.',
      'asset' => 'Facility property details and lifecycle controls.',
      _ => 'Open a facility to browse its levels, spaces, and properties.',
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (parent != null) _breadcrumbs(parent, byId),

          // Modern Hero Header
          SizedBox(
            width: double.infinity,
            child: Wrap(
              spacing: 16,
              runSpacing: 14,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Wrap(
                  spacing: 16,
                  runSpacing: 12,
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
                            _facilityTypeIcon(
                              currentType ?? 'building',
                              toilet: parent != null && isToilet(parent),
                            ),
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
                                    headingTitle,
                                    style: const TextStyle(
                                      fontSize: 26,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.6,
                                      color: ModernAdminPalette.ink,
                                    ),
                                  ),
                                  if (parent != null) _typePill(parent),
                                  if (parent != null) _statusPill(parent),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                headingSubtitle,
                                style: const TextStyle(
                                  fontSize: 14,
                                  color: ModernAdminPalette.inkMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (parent != null && currentType != 'asset')
                    _workQrButton(parent, byId, header: true),
                  if (parent != null && const {'building','floor','room'}.contains(currentType))
                    _roomQrButton(parent, byId, header: true),
                  if (parent != null && currentType != 'asset')
                    _editButton(
                      () =>
                          edit(row: parent, parent: byId[parent['parent_id']]),
                      label: 'Edit facility',
                      header: true,
                    ),
                  if (parent == null)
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
                        )
                        ),
                        onPressed: edit,
                        icon: const Icon(Icons.add_business_rounded, size: 19),
                        label: const Text(
                          'Create facility',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                      ),
                  ],
                ),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (parent != null && currentType != 'asset')
                      _workQrButton(parent, byId, header: true),
                    if (parent != null && currentType == 'room')
                      _roomQrButton(parent, byId, header: true),
                    if (parent != null && currentType != 'asset')
                      _editButton(
                        () => edit(
                          row: parent,
                          parent: byId[parent['parent_id']],
                        ),
                        label: 'Edit facility',
                        header: true,
                      ),
                    if (parent != null)
                      for (var i = 0; i < childTypes.length; i++)
                        if (i == 0)
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: ModernAdminPalette.indigo,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 14,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(11),
                              ),
                            ),
                            onPressed: () =>
                                edit(parent: parent, childType: childTypes[i]),
                            icon: Icon(
                              switch (childTypes[i]) {
                                'floor' => Icons.layers_outlined,
                                'room' => Icons.meeting_room_outlined,
                                'asset' => Icons.inventory_2_outlined,
                                _ => Icons.add_location_alt_outlined,
                              },
                              size: 18,
                            ),
                            label: Text(
                              _addLabels[childTypes[i]] ?? 'Add sub-location',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                              ),
                            ),
                          )
                        else
                          FilledButton.tonalIcon(
                            style: FilledButton.styleFrom(
                              backgroundColor: ModernAdminPalette.indigoSoft,
                              foregroundColor: ModernAdminPalette.indigoDark,
                              side: const BorderSide(
                                color: ModernAdminPalette.indigoBorder,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 13,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(11),
                              ),
                            ),
                            onPressed: () =>
                                edit(parent: parent, childType: childTypes[i]),
                            icon: Icon(
                              switch (childTypes[i]) {
                                'floor' => Icons.layers_outlined,
                                'room' => Icons.meeting_room_outlined,
                                'asset' => Icons.inventory_2_outlined,
                                _ => Icons.add_location_alt_outlined,
                              },
                              size: 18,
                            ),
                            label: Text(
                              _addLabels[childTypes[i]] ?? 'Add sub-location',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                              ),
                            ),
                          ),
                    if (parent == null)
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
                        onPressed: widget.openHistory,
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

          if (currentType == 'asset')
            _buildAssetDetailCard(parent!, byId)
          else
            // Main Elevated Directory Card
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
                  // Search Toolbar
                  Padding(
                    padding: const EdgeInsets.all(18),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      alignment: WrapAlignment.spaceBetween,
                      children: [
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            ConstrainedBox(
                              constraints: const BoxConstraints(
                                minWidth: 260,
                                maxWidth: 400,
                              ),
                              child: TextField(
                                controller: _searchController,
                                onSubmitted: _applySearch,
                                decoration: InputDecoration(
                                  hintText: 'Search by name…',
                                  hintStyle: const TextStyle(
                                    color: ModernAdminPalette.inkFaint,
                                    fontSize: 13.5,
                                  ),
                                  prefixIcon: const Icon(
                                    Icons.search_rounded,
                                    size: 20,
                                    color: ModernAdminPalette.inkMuted,
                                  ),
                                  suffixIcon:
                                      _searchController.text.isNotEmpty ||
                                          search.isNotEmpty
                                      ? IconButton(
                                          tooltip: 'Clear search',
                                          icon: const Icon(
                                            Icons.close_rounded,
                                            size: 18,
                                            color: ModernAdminPalette.inkMuted,
                                          ),
                                          onPressed: () {
                                            _searchController.clear();
                                            _applySearch('');
                                          },
                                        )
                                      : null,
                                  filled: true,
                                  fillColor: ModernAdminPalette.subtle,
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 12,
                                  ),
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
                                onChanged: (_) => setState(() {}),
                              ),
                            ),
                            FilledButton.tonalIcon(
                              style: FilledButton.styleFrom(
                                backgroundColor: ModernAdminPalette.indigoSoft,
                                foregroundColor: ModernAdminPalette.indigoDark,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 13,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(11),
                                ),
                              ),
                              onPressed: () =>
                                  _applySearch(_searchController.text),
                              icon: const Icon(Icons.search_rounded, size: 18),
                              label: const Text(
                                'Search',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                          ],
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: ModernAdminPalette.subtle,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: ModernAdminPalette.border,
                            ),
                          ),
                          child: Text(
                            '${result.rows.length} ${result.rows.length == 1 ? 'item' : 'items'} on page ${page + 1}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: ModernAdminPalette.inkMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: ModernAdminPalette.border),

                  if (result.rows.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 48,
                      ),
                      child: Center(
                        child: Column(
                          children: [
                            Container(
                              width: 56,
                              height: 56,
                              decoration: BoxDecoration(
                                color: ModernAdminPalette.subtle,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Icon(
                                search.isNotEmpty
                                    ? Icons.search_off_rounded
                                    : Icons.domain_add_rounded,
                                size: 28,
                                color: ModernAdminPalette.inkFaint,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              search.isNotEmpty
                                  ? 'No locations match "$search"'
                                  : switch (currentType) {
                                      'building' =>
                                        'No levels, spaces or properties added yet',
                                      'floor' =>
                                        'No spaces or properties added yet',
                                      'room' => 'No properties added yet',
                                      _ => 'No facilities added yet',
                                    },
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: ModernAdminPalette.ink,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              search.isNotEmpty
                                  ? 'Try a different name or clear the search filter.'
                                  : 'Use the button above to create a new entry.',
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
                    _buildFacilityTable(result.rows, parent, byId),

                  // Pagination Footer
                  if (page > 0 || result.hasNext) ...[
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
                                onPressed: result.hasNext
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
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildFacilityTable(
    List<AdminRow> rows,
    AdminRow? parent,
    Map<dynamic, AdminRow> byId,
  ) {
    final hasReportingQr = rows.any(
      (r) => const {'building', 'floor', 'room'}.contains(r['facility_type']),
    );
    final hasNonAsset = rows.any((r) => r['facility_type'] != 'asset');
    final hasDelete = rows.any(
      (r) => const {'floor', 'room', 'asset'}.contains(r['facility_type']),
    );
    final hasParentInactive = rows.any(
      (r) => r['is_active'] == true && r['effective_active'] != true,
    );

    const typeWidth = 118.0;
    final statusWidth = hasParentInactive ? 128.0 : 94.0;
    final qrWidth = hasReportingQr
        ? 290.0
        : hasNonAsset
        ? 136.0
        : 84.0;
    final actionsWidth = hasDelete ? 368.0 : 246.0;
    const minFacilityWidth = 160.0;
    const horizontalPadding = 32.0;
    final minTableWidth =
        horizontalPadding +
        minFacilityWidth +
        typeWidth +
        statusWidth +
        qrWidth +
        actionsWidth;

    return LayoutBuilder(
      builder: (context, constraints) {
        final tableWidth = constraints.maxWidth > minTableWidth
            ? constraints.maxWidth
            : minTableWidth;
        final tableContent = SizedBox(
          width: tableWidth,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Table Header
              Container(
                color: ModernAdminPalette.canvas,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    const Expanded(child: _FacilityHeader('FACILITY')),
                    const SizedBox(
                      width: typeWidth,
                      child: _FacilityHeader('TYPE'),
                    ),
                    SizedBox(
                      width: statusWidth,
                      child: const _FacilityHeader('STATUS'),
                    ),
                    SizedBox(
                      width: qrWidth,
                      child: const _FacilityHeader('QR CODE'),
                    ),
                    SizedBox(
                      width: actionsWidth,
                      child: const Align(
                        alignment: Alignment.centerRight,
                        child: _FacilityHeader('ACTIONS'),
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: ModernAdminPalette.border),
              for (var i = 0; i < rows.length; i++) ...[
                if (i > 0)
                  const Divider(height: 1, color: ModernAdminPalette.border),
                _buildFacilityRow(
                  rows[i],
                  parent,
                  byId,
                  typeWidth: typeWidth,
                  statusWidth: statusWidth,
                  qrWidth: qrWidth,
                  actionsWidth: actionsWidth,
                ),
              ],
            ],
          ),
        );

        if (constraints.maxWidth >= minTableWidth) return tableContent;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: tableContent,
        );
      },
    );
  }

  Widget _buildFacilityRow(
    AdminRow row,
    AdminRow? parent,
    Map<dynamic, AdminRow> byId, {
    required double typeWidth,
    required double statusWidth,
    required double qrWidth,
    required double actionsWidth,
  }) {
    final rowType = row['facility_type'] as String?;
    final toilet = isToilet(row);
    final canDelete = const {'floor', 'room', 'asset'}.contains(rowType);
    final hasWorkQr = rowType != 'asset';
    final hasRoomQr = const {'building','floor','room'}.contains(rowType);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Clickable Facility Name + Icon
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(right: 10),
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => widget.open(row['id'] as String),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 5,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: ModernAdminPalette.indigoSoft,
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Icon(
                          _facilityTypeIcon(rowType, toilet: toilet),
                          size: 17,
                          color: ModernAdminPalette.indigo,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          (row['name'] ?? '').toString(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: ModernAdminPalette.indigoDark,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Icon(
                        Icons.chevron_right_rounded,
                        size: 17,
                        color: ModernAdminPalette.inkFaint,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          // Type Pill
          SizedBox(
            width: typeWidth,
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: _typePill(row),
              ),
            ),
          ),
          // Status Pill
          SizedBox(
            width: statusWidth,
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: _statusPill(row),
              ),
            ),
          ),
          // Facility check-in and public reporting.
          SizedBox(
            width: qrWidth,
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: hasWorkQr || hasRoomQr
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (hasWorkQr) _workQrButton(row, byId),
                        if (hasWorkQr && hasRoomQr) const SizedBox(width: 8),
                        if (hasRoomQr) _roomQrButton(row, byId),
                      ],
                    )
                  : const Text(
                      '—',
                      style: TextStyle(
                        fontSize: 13,
                        color: ModernAdminPalette.inkFaint,
                      ),
                    ),
            ),
          ),
          // Actions Column (Edit, Deactivate, Delete on a single row)
          SizedBox(
            width: actionsWidth,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                _editButton(() => edit(row: row, parent: parent)),
                if (row['is_active'] == true) ...[
                  const SizedBox(width: 8),
                  _deactivateButton(() => _deactivateRecord(row)),
                ],
                if (canDelete) ...[
                  const SizedBox(width: 8),
                  _deleteButton(() => _deleteRecord(row)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AdminLoad(listing, body, retry: reload);
}

class _BreadcrumbChip extends StatelessWidget {
  const _BreadcrumbChip({required this.label, this.icon, required this.onTap});

  final String label;
  final IconData? icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(8),
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 15, color: ModernAdminPalette.indigo),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: ModernAdminPalette.inkSecondary,
            ),
          ),
        ],
      ),
    ),
  );
}

class _FacilityHeader extends StatelessWidget {
  const _FacilityHeader(this.text);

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

class _FacilityEditorDialog extends StatefulWidget {
  const _FacilityEditorDialog({
    required this.data,
    required this.row,
    required this.parent,
    required this.childType,
  });

  final AdminData data;
  final AdminRow? row;
  final AdminRow? parent;
  final String? childType;

  @override
  State<_FacilityEditorDialog> createState() => _FacilityEditorDialogState();
}

class _FacilityEditorDialogState extends State<_FacilityEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final Map<String, dynamic> _metadata;
  late final TextEditingController _nameController;
  late final TextEditingController _typeLabelController;
  late String _facilityType;
  bool _busy = false;
  String? _error;

  bool get _isEdit => widget.row != null;
  String? get _createType => widget.parent == null ? 'building' : widget.childType;
  String get _addLabel => widget.parent == null
      ? 'Create facility'
      : _addLabels[_createType] ?? 'Add sub-location';

  @override
  void initState() {
    super.initState();
    _metadata = Map<String, dynamic>.from(
      widget.row?['metadata'] as Map? ?? const {},
    );
    _nameController = TextEditingController(
      text: (widget.row?['name'] ?? '').toString(),
    );
    _typeLabelController = TextEditingController(
      text: (_metadata[_facilityTypeLabelKey] ?? '').toString(),
    );
    _facilityType =
        (widget.row?['facility_type'] as String?) ?? _createType ?? 'room';
  }

  @override
  void dispose() {
    _nameController.dispose();
    _typeLabelController.dispose();
    super.dispose();
  }

  InputDecoration _fieldDecoration(
    String label, {
    String? hint,
    IconData? icon,
  }) => InputDecoration(
    labelText: label,
    hintText: hint,
    labelStyle: const TextStyle(
      fontSize: 13.5,
      fontWeight: FontWeight.w600,
      color: ModernAdminPalette.inkMuted,
    ),
    hintStyle: const TextStyle(
      fontSize: 13.5,
      color: ModernAdminPalette.inkFaint,
    ),
    prefixIcon: icon != null
        ? Icon(icon, size: 19, color: ModernAdminPalette.inkMuted)
        : null,
    filled: true,
    fillColor: ModernAdminPalette.subtle,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: ModernAdminPalette.border),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: ModernAdminPalette.border),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(
        color: ModernAdminPalette.indigo,
        width: 1.5,
      ),
    ),
    errorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: ModernAdminPalette.rose),
    ),
    focusedErrorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: ModernAdminPalette.rose, width: 1.5),
    ),
  );

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final updatedMetadata = {..._metadata};
      final type = _facilityType;
      final rawCustomType = _typeLabelController.text.trim();
      final customType = rawCustomType.isEmpty ? null : rawCustomType;
      if (type == 'room' && customType?.toLowerCase() == 'toilet') {
        updatedMetadata['room_type'] = 'toilet';
      } else if (updatedMetadata['room_type'] == 'toilet') {
        updatedMetadata.remove('room_type');
      }
      if (customType == null) {
        updatedMetadata.remove(_facilityTypeLabelKey);
      } else {
        updatedMetadata[_facilityTypeLabelKey] = customType;
      }
      final payload = {
        'name': _nameController.text.trim(),
        'facility_type': type,
        'metadata': updatedMetadata,
        if (!_isEdit) 'parent_id': widget.parent?['id'],
      };
      await widget.data.saveFacility(
        payload,
        id: widget.row?['id'] as String?,
      );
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
  Widget build(BuildContext context) {
    final title = _isEdit ? 'Edit facility' : _addLabel;
    final nameLabel = switch (_createType) {
      'floor' when !_isEdit => 'Level name',
      'room' when !_isEdit => 'Space name',
      'asset' when !_isEdit => 'Property name',
      _ => 'Facility name',
    };

    return Dialog(
      backgroundColor: ModernAdminPalette.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Header
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: ModernAdminPalette.indigoSoft,
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(
                          color: ModernAdminPalette.indigoBorder,
                        ),
                      ),
                      child: Icon(
                        _isEdit
                            ? Icons.edit_location_alt_outlined
                            : _facilityTypeIcon(_facilityType),
                        color: ModernAdminPalette.indigo,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.4,
                              color: ModernAdminPalette.ink,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            _isEdit
                                ? 'Update this location name, type label, or hierarchy level.'
                                : 'Add a new location entry to your campus facility tree.',
                            style: const TextStyle(
                              fontSize: 13,
                              color: ModernAdminPalette.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: _busy
                          ? null
                          : () => Navigator.pop(context, false),
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 20,
                        color: ModernAdminPalette.inkMuted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),

                // Context Chip (Parent Location)
                if (widget.parent != null && !_isEdit) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: ModernAdminPalette.indigoSoft,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(
                        color: ModernAdminPalette.indigoBorder,
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.subdirectory_arrow_right_rounded,
                          size: 18,
                          color: ModernAdminPalette.indigo,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Inside ${widget.parent!['name']}',
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: ModernAdminPalette.indigoDark,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ] else if (_isEdit) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: ModernAdminPalette.subtle,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(color: ModernAdminPalette.border),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.account_tree_outlined,
                          size: 17,
                          color: ModernAdminPalette.inkMuted,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Parent facility · ${widget.row!['parent_id'] == null ? 'Top-level (No parent)' : widget.parent?['name'] ?? 'Current parent'}',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: ModernAdminPalette.inkSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                // Name Input
                TextFormField(
                  controller: _nameController,
                  enabled: !_busy,
                  maxLength: 120,
                  decoration: _fieldDecoration(
                    nameLabel,
                    hint: 'e.g. Block A, Level 1, A103, Air-conditioner',
                    icon: Icons.badge_outlined,
                  ).copyWith(counterText: ''),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return '$nameLabel is required.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),

                // Type label input
                TextFormField(
                  controller: _typeLabelController,
                  enabled: !_busy,
                  maxLength: 120,
                  decoration: _fieldDecoration(
                    'Type label (optional)',
                    hint: 'e.g. Lecture Hall, Toilet, Air-Conditioner, Lift',
                    icon: Icons.label_outline_rounded,
                  ).copyWith(counterText: ''),
                ),

                // Hierarchy Type selector (when editing or unspecified)
                if (_isEdit || _createType == null) ...[
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    initialValue: _types.containsKey(_facilityType)
                        ? _facilityType
                        : _types.keys.first,
                    decoration: _fieldDecoration(
                      'Hierarchy type',
                      icon: Icons.layers_outlined,
                    ),
                    dropdownColor: ModernAdminPalette.surface,
                    borderRadius: BorderRadius.circular(12),
                    items: [
                      for (final entry in _types.entries)
                        DropdownMenuItem(
                          value: entry.key,
                          child: Text(
                            entry.value,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: ModernAdminPalette.ink,
                            ),
                          ),
                        ),
                    ],
                    onChanged: _busy
                        ? null
                        : (value) {
                            if (value != null) {
                              setState(() => _facilityType = value);
                            }
                          },
                  ),
                ],

                // Reporting QR note when creating a space
                if (!_isEdit && _facilityType == 'room') ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: ModernAdminPalette.emeraldSoft,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(
                        color: ModernAdminPalette.emeraldBorder,
                      ),
                    ),
                    child: const Row(
                      children: [
                        Icon(
                          Icons.qr_code_rounded,
                          size: 18,
                          color: ModernAdminPalette.emeraldDark,
                        ),
                        SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            'This space gets a permanent reporting QR when saved.',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: ModernAdminPalette.emeraldDark,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                if (_error case final msg?) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: ModernAdminPalette.roseSoft,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(color: ModernAdminPalette.roseBorder),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.error_outline_rounded,
                          size: 18,
                          color: ModernAdminPalette.rose,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            msg,
                            style: const TextStyle(
                              fontSize: 13,
                              color: ModernAdminPalette.roseDark,
                            ),
                          ),
                        ),
                      ],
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
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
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
                        backgroundColor: ModernAdminPalette.indigo,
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
                          : Icon(
                              _isEdit
                                  ? Icons.check_rounded
                                  : Icons.add_rounded,
                              size: 18,
                            ),
                      label: Text(
                        _busy
                            ? 'Saving…'
                            : _isEdit
                            ? 'Save changes'
                            : _addLabel,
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
}

class _DeactivateFacilityDialog extends StatefulWidget {
  const _DeactivateFacilityDialog({
    required this.row,
    required this.onConfirm,
  });

  final AdminRow row;
  final Future<void> Function() onConfirm;

  @override
  State<_DeactivateFacilityDialog> createState() =>
      _DeactivateFacilityDialogState();
}

class _DeactivateFacilityDialogState extends State<_DeactivateFacilityDialog> {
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
  Widget build(BuildContext context) {
    final name = (widget.row['name'] ?? '').toString();
    final typeLabel = _facilityTypeLabel(widget.row) ?? 'Facility';

    return Dialog(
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
                      color: ModernAdminPalette.amberSoft,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: ModernAdminPalette.amberBorder),
                    ),
                    child: const Icon(
                      Icons.domain_disabled_rounded,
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
                          'Deactivate facility?',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                            color: ModernAdminPalette.ink,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Pause scheduling for this location and its children',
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
                child: Row(
                  children: [
                    Icon(
                      _facilityTypeIcon(
                        widget.row['facility_type'] as String?,
                        toilet: isToilet(widget.row),
                      ),
                      size: 20,
                      color: ModernAdminPalette.indigo,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: ModernAdminPalette.ink,
                            ),
                          ),
                          Text(
                            typeLabel,
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: ModernAdminPalette.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Assigned and in-progress work orders for $name and its sub-locations will be cancelled. Submitted and completed work orders will be kept.',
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
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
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
                        : const Icon(Icons.block_rounded, size: 18),
                    label: Text(
                      _busy ? 'Deactivating…' : 'Deactivate facility',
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
}

class _DeleteFacilityDialog extends StatefulWidget {
  const _DeleteFacilityDialog({
    required this.row,
    required this.sublocations,
    required this.onConfirm,
  });

  final AdminRow row;
  final int sublocations;
  final Future<void> Function() onConfirm;

  @override
  State<_DeleteFacilityDialog> createState() => _DeleteFacilityDialogState();
}

class _DeleteFacilityDialogState extends State<_DeleteFacilityDialog> {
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
  Widget build(BuildContext context) {
    final name = (widget.row['name'] ?? '').toString();
    final typeLabel = _facilityTypeLabel(widget.row) ?? 'Facility';
    final description = switch (widget.sublocations) {
      0 => 'Permanently delete $name? This action cannot be undone.',
      1 =>
        'Permanently delete $name and its 1 sub-location? This action cannot be undone.',
      final count =>
        'Permanently delete $name and its $count sub-locations? This action cannot be undone.',
    };

    return Dialog(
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
                      color: ModernAdminPalette.roseSoft,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: ModernAdminPalette.roseBorder),
                    ),
                    child: const Icon(
                      Icons.delete_forever_rounded,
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
                          'Delete facility entry?',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                            color: ModernAdminPalette.ink,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'This permanently removes the location from Uni360',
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
                child: Row(
                  children: [
                    Icon(
                      _facilityTypeIcon(
                        widget.row['facility_type'] as String?,
                        toilet: isToilet(widget.row),
                      ),
                      size: 20,
                      color: ModernAdminPalette.rose,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: ModernAdminPalette.ink,
                            ),
                          ),
                          Text(
                            widget.sublocations > 0
                                ? '$typeLabel · ${widget.sublocations} sub-location${widget.sublocations == 1 ? '' : 's'}'
                                : typeLabel,
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: ModernAdminPalette.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Text(
                description,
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
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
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
                        : const Icon(Icons.delete_outline_rounded, size: 18),
                    label: Text(
                      _busy ? 'Deleting…' : 'Delete',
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
}

IconData _templateIcon(String category, String title) {
  final text = '${category.toLowerCase()} ${title.toLowerCase()}';
  if (text.contains('patrol') || text.contains('security')) {
    return Icons.shield_outlined;
  }
  if (text.contains('toilet')) return Icons.wc_rounded;
  if (text.contains('clean') || text.contains('mop') || text.contains('sweep')) {
    return Icons.cleaning_services_outlined;
  }
  if (text.contains('air-conditioner') || text.contains('aircon')) {
    return Icons.ac_unit_rounded;
  }
  if (text.contains('lift') || text.contains('escalator')) {
    return Icons.elevator_outlined;
  }
  return Icons.checklist_rtl_rounded;
}

class AdminTaskTemplates extends StatefulWidget {
  const AdminTaskTemplates({super.key, required this.data});
  final AdminData data;

  @override
  State<AdminTaskTemplates> createState() => _AdminTaskTemplatesState();
}

class _AdminTaskTemplatesState extends State<AdminTaskTemplates> {
  final _searchController = TextEditingController();
  AdminData get data => widget.data;
  String search = '';
  String frequencyFilter = 'all';
  bool showingHistory = false;
  int page = 0;
  late var listing = load();
  bool openingEditor = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<List<AdminRow>> load() async {
    var query = data
        .table('preventive_task_definition')
        .select(taskFields)
        .eq('is_active', !showingHistory);
    if (search.isNotEmpty) {
      final escaped = search.replaceAllMapped(
        RegExp(r'[\\%_]'),
        (value) => '\\${value[0]}',
      );
      query = query.ilike('title', '%$escaped%');
    }
    if (frequencyFilter != 'all') {
      query = query.eq('schedule_frequency', frequencyFilter);
    }
    return query
        .order('title', ascending: true)
        .order('id')
        .range(page * 25, (page + 1) * 25);
  }

  void _setHistoryMode(bool value) {
    if (showingHistory == value) return;
    showingHistory = value;
    search = '';
    _searchController.clear();
    frequencyFilter = 'all';
    page = 0;
    reload();
  }

  void reload() {
    final next = load();
    setState(() {
      listing = next;
    });
  }

  void _applySearch(String value) {
    search = value.trim();
    page = 0;
    reload();
  }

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
        _searchController.clear();
        frequencyFilter = 'all';
        page = 0;
      }
      reload();
      adminMessage(context, 'Task template saved.');
    } catch (error) {
      if (mounted) adminMessage(context, adminError(error));
    } finally {
      openingEditor = false;
    }
  }

  Future<void> _deactivateRecord(AdminRow row) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _DeactivateTaskTemplateDialog(
        row: row,
        category: taskCategory(row),
        onConfirm: () => data.write(
          data
              .table('preventive_task_definition')
              .update({'is_active': false})
              .eq('id', row['id'])
              .eq('is_active', true),
        ),
      ),
    );
    if (saved == true && mounted) {
      reload();
      adminMessage(context, 'Task template deactivated.');
    }
  }

  Future<void> _reactivateRecord(AdminRow row) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ReactivateTaskTemplateDialog(
        row: row,
        category: taskCategory(row),
        onConfirm: () => data.write(
          data
              .table('preventive_task_definition')
              .update({'is_active': true})
              .eq('id', row['id'])
              .eq('is_active', false),
        ),
      ),
    );
    if (saved == true && mounted) {
      reload();
      adminMessage(context, 'Task template reactivated.');
    }
  }

  Widget _frequencyPill(Object? raw) {
    final value = raw?.toString() ?? 'temporary';
    final label = taskFrequencyLabel(raw);
    final (bg, border, fg) = switch (value) {
      'daily' => (
        ModernAdminPalette.indigoSoft,
        ModernAdminPalette.indigoBorder,
        ModernAdminPalette.indigoDark,
      ),
      'weekly' => (
        ModernAdminPalette.emeraldSoft,
        ModernAdminPalette.emeraldBorder,
        ModernAdminPalette.emeraldDark,
      ),
      'monthly' => (
        ModernAdminPalette.amberSoft,
        ModernAdminPalette.amberBorder,
        ModernAdminPalette.amberDark,
      ),
      _ => (
        ModernAdminPalette.subtle,
        ModernAdminPalette.border,
        ModernAdminPalette.inkSecondary,
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: border),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }

  Widget _statusPill(bool active) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: active
          ? ModernAdminPalette.emeraldSoft
          : ModernAdminPalette.subtle,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(
        color: active
            ? ModernAdminPalette.emeraldBorder
            : ModernAdminPalette.border,
      ),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.circle,
          size: 7,
          color: active
              ? ModernAdminPalette.emerald
              : ModernAdminPalette.inkFaint,
        ),
        const SizedBox(width: 6),
        Text(
          active ? 'Active' : 'Inactive',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: active
                ? ModernAdminPalette.emeraldDark
                : ModernAdminPalette.inkMuted,
          ),
        ),
      ],
    ),
  );

  Widget _buildTemplateTable(List<AdminRow> visibleRows) {
    const categoryWidth = 192.0;
    const freqWidth = 110.0;
    const statusWidth = 98.0;
    const actionsWidth = 362.0;
    const minTitleWidth = 186.0;
    const horizontalPadding = 32.0;
    const minTableWidth =
        horizontalPadding +
        minTitleWidth +
        categoryWidth +
        freqWidth +
        statusWidth +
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
                child: const Row(
                  children: [
                    Expanded(child: _FacilityHeader('TITLE')),
                    SizedBox(
                      width: categoryWidth,
                      child: _FacilityHeader('CATEGORY'),
                    ),
                    SizedBox(
                      width: freqWidth,
                      child: _FacilityHeader('SCHEDULE TYPE'),
                    ),
                    SizedBox(
                      width: statusWidth,
                      child: _FacilityHeader('STATUS'),
                    ),
                    SizedBox(
                      width: actionsWidth,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: _FacilityHeader('ACTIONS'),
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: ModernAdminPalette.border),
              for (var i = 0; i < visibleRows.length; i++) ...[
                if (i > 0)
                  const Divider(height: 1, color: ModernAdminPalette.border),
                _buildTemplateRow(
                  visibleRows[i],
                  categoryWidth: categoryWidth,
                  freqWidth: freqWidth,
                  statusWidth: statusWidth,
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

  Widget _buildTemplateRow(
    AdminRow row, {
    required double categoryWidth,
    required double freqWidth,
    required double statusWidth,
    required double actionsWidth,
  }) {
    final title = (row['title'] ?? '').toString();
    final category = taskCategory(row);
    final active = row['is_active'] == true;
    final minutes = row['duration_minutes'];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Title + Icon
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: ModernAdminPalette.indigoSoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      _templateIcon(category, title),
                      size: 18,
                      color: ModernAdminPalette.indigo,
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: ModernAdminPalette.ink,
                          ),
                        ),
                        if (minutes != null)
                          Text(
                            '$minutes min',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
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
          // Category Pill
          SizedBox(
            width: categoryWidth,
            child: Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.subtle,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: ModernAdminPalette.border),
                  ),
                  child: Text(
                    category,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: ModernAdminPalette.inkSecondary,
                    ),
                  ),
                ),
              ),
            ),
          ),
          // Schedule Type Pill
          SizedBox(
            width: freqWidth,
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: _frequencyPill(row['schedule_frequency']),
              ),
            ),
          ),
          // Status Pill
          SizedBox(
            width: statusWidth,
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: _statusPill(active),
              ),
            ),
          ),
          // Actions
          SizedBox(
            width: actionsWidth,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: ModernAdminPalette.inkSecondary,
                    backgroundColor: ModernAdminPalette.surface,
                    side: const BorderSide(color: ModernAdminPalette.border),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: () => showTaskTemplateDetails(
                    context,
                    row,
                    category: category,
                  ),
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
                ),
                if (active) ...[
                  const SizedBox(width: 8),
                  FilledButton.tonalIcon(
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
                    onPressed: () => edit(row),
                    icon: const Icon(Icons.edit_outlined, size: 17),
                    label: const Text(
                      'Edit',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: ModernAdminPalette.amberDark,
                      backgroundColor: ModernAdminPalette.amberSoft,
                      side: const BorderSide(
                        color: ModernAdminPalette.amberBorder,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: () => _deactivateRecord(row),
                    icon: const Icon(Icons.block_rounded, size: 17),
                    label: const Text(
                      'Deactivate',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ] else ...[
                  const SizedBox(width: 8),
                  FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      backgroundColor: ModernAdminPalette.emeraldSoft,
                      foregroundColor: ModernAdminPalette.emeraldDark,
                      side: const BorderSide(
                        color: ModernAdminPalette.emeraldBorder,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: () => _reactivateRecord(row),
                    icon: const Icon(Icons.restore_rounded, size: 17),
                    label: const Text(
                      'Reactivate',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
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

  @override
  Widget build(BuildContext context) => Padding(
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
                _BreadcrumbChip(
                  label: 'Task Template',
                  icon: Icons.checklist_rtl_rounded,
                  onTap: () => _setHistoryMode(false),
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
              Wrap(
                spacing: 16,
                runSpacing: 12,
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
                              : Icons.checklist_rtl_rounded,
                          color: ModernAdminPalette.indigo,
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            showingHistory
                                ? 'Task Template history'
                                : 'Task Template',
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
                                ? 'Deactivated task templates. Reactivate any entry to restore it.'
                                : 'Manage reusable checklists, patrol checkpoints, and task requirements.',
                            style: const TextStyle(
                              fontSize: 14,
                              color: ModernAdminPalette.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  if (!showingHistory)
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
                      onPressed: edit,
                      icon: const Icon(Icons.add_task_rounded, size: 19),
                      label: const Text(
                        'Create Task Template',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                    ),
                ],
              ),
              if (showingHistory)
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: ModernAdminPalette.inkSecondary,
                    backgroundColor: ModernAdminPalette.surface,
                    side: const BorderSide(color: ModernAdminPalette.border),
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
                    'Back to templates',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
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
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 22),

        // Main Elevated Directory Card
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
              // Search & Schedule Type Filter Toolbar
              Padding(
                padding: const EdgeInsets.all(18),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(
                        minWidth: 250,
                        maxWidth: 360,
                      ),
                      child: TextField(
                        controller: _searchController,
                        onSubmitted: _applySearch,
                        decoration: InputDecoration(
                          hintText: 'Search by title…',
                          hintStyle: const TextStyle(
                            color: ModernAdminPalette.inkFaint,
                            fontSize: 13.5,
                          ),
                          prefixIcon: const Icon(
                            Icons.search_rounded,
                            size: 20,
                            color: ModernAdminPalette.inkMuted,
                          ),
                          suffixIcon:
                              _searchController.text.isNotEmpty ||
                                  search.isNotEmpty
                              ? IconButton(
                                  tooltip: 'Clear search',
                                  icon: const Icon(
                                    Icons.close_rounded,
                                    size: 18,
                                    color: ModernAdminPalette.inkMuted,
                                  ),
                                  onPressed: () {
                                    _searchController.clear();
                                    _applySearch('');
                                  },
                                )
                              : null,
                          filled: true,
                          fillColor: ModernAdminPalette.subtle,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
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
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        backgroundColor: ModernAdminPalette.indigoSoft,
                        foregroundColor: ModernAdminPalette.indigoDark,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 13,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(11),
                        ),
                      ),
                      onPressed: () => _applySearch(_searchController.text),
                      icon: const Icon(Icons.search_rounded, size: 18),
                      label: const Text(
                        'Search',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    // Segmented Schedule Type Filter
                    Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: ModernAdminPalette.subtle,
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(color: ModernAdminPalette.border),
                      ),
                      child: Wrap(
                        spacing: 2,
                        runSpacing: 2,
                        children: [
                          for (final (value, label) in const [
                            ('all', 'All'),
                            ('daily', 'Daily'),
                            ('weekly', 'Weekly'),
                            ('monthly', 'Monthly'),
                            ('temporary', 'Temporary'),
                          ])
                            InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () {
                                if (value == frequencyFilter) return;
                                frequencyFilter = value;
                                page = 0;
                                reload();
                              },
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 140),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: frequencyFilter == value
                                      ? ModernAdminPalette.surface
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(8),
                                  boxShadow: frequencyFilter == value
                                      ? const [
                                          BoxShadow(
                                            color: Color(0x120F172A),
                                            blurRadius: 4,
                                            offset: Offset(0, 1),
                                          ),
                                        ]
                                      : null,
                                ),
                                child: Text(
                                  label,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: frequencyFilter == value
                                        ? ModernAdminPalette.indigoDark
                                        : ModernAdminPalette.inkMuted,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: ModernAdminPalette.border),

              AdminLoad(listing, (rows) {
                final visibleRows = rows.take(25).toList();
                final hasNext = rows.length > 25;

                if (visibleRows.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 48,
                    ),
                    child: Center(
                      child: Column(
                        children: [
                          Container(
                            width: 56,
                            height: 56,
                            decoration: BoxDecoration(
                              color: ModernAdminPalette.subtle,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Icon(
                              search.isNotEmpty || frequencyFilter != 'all'
                                  ? Icons.search_off_rounded
                                  : showingHistory
                                  ? Icons.history_toggle_off_rounded
                                  : Icons.assignment_add,
                              size: 28,
                              color: ModernAdminPalette.inkFaint,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            search.isEmpty && frequencyFilter == 'all'
                                ? (showingHistory
                                      ? 'No deactivated task templates'
                                      : 'No task templates yet')
                                : 'No matching task templates',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: ModernAdminPalette.ink,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            search.isEmpty && frequencyFilter == 'all'
                                ? (showingHistory
                                      ? 'Task templates you deactivate will appear here so you can reactivate them anytime.'
                                      : 'Click "Create Task Template" above to add your first template.')
                                : 'Try clearing the search query or choosing another schedule type.',
                            style: const TextStyle(
                              fontSize: 13,
                              color: ModernAdminPalette.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildTemplateTable(visibleRows),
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
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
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
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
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

class _DeactivateTaskTemplateDialog extends StatefulWidget {
  const _DeactivateTaskTemplateDialog({
    required this.row,
    required this.category,
    required this.onConfirm,
  });

  final AdminRow row;
  final String category;
  final Future<void> Function() onConfirm;

  @override
  State<_DeactivateTaskTemplateDialog> createState() =>
      _DeactivateTaskTemplateDialogState();
}

class _DeactivateTaskTemplateDialogState
    extends State<_DeactivateTaskTemplateDialog> {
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
  Widget build(BuildContext context) {
    final title = (widget.row['title'] ?? '').toString();
    final freq = taskFrequencyLabel(widget.row['schedule_frequency']);

    return Dialog(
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
                      color: ModernAdminPalette.amberSoft,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: ModernAdminPalette.amberBorder),
                    ),
                    child: const Icon(
                      Icons.assignment_late_outlined,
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
                          'Deactivate task template?',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                            color: ModernAdminPalette.ink,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Prevent future schedules from using this checklist',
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
                child: Row(
                  children: [
                    Icon(
                      _templateIcon(widget.category, title),
                      size: 20,
                      color: ModernAdminPalette.indigo,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: ModernAdminPalette.ink,
                            ),
                          ),
                          Text(
                            '${widget.category} · $freq',
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: ModernAdminPalette.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'New work orders for $title will be blocked. Existing work orders will be kept.',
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
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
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
                        : const Icon(Icons.block_rounded, size: 18),
                    label: Text(
                      _busy ? 'Deactivating…' : 'Deactivate template',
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
}

class _FacilityHistoryPage extends StatefulWidget {
  const _FacilityHistoryPage({
    required this.data,
    required this.revision,
    required this.onBack,
  });

  final AdminData data;
  final ValueNotifier<int> revision;
  final VoidCallback onBack;

  @override
  State<_FacilityHistoryPage> createState() => _FacilityHistoryPageState();
}

class _FacilityHistoryPageState extends State<_FacilityHistoryPage> {
  final _searchController = TextEditingController();
  AdminData get data => widget.data;
  int page = 0;
  String search = '';
  late Future<({List<AdminRow> rows, Map<dynamic, AdminRow> byId, bool hasNext})>
  listing = data.deactivatedFacilities(search, page);

  @override
  void initState() {
    super.initState();
    widget.revision.addListener(reload);
  }

  @override
  void dispose() {
    widget.revision.removeListener(reload);
    _searchController.dispose();
    super.dispose();
  }

  void reload() {
    final next = data.deactivatedFacilities(search, page);
    setState(() {
      listing = next;
    });
  }

  void _applySearch(String value) {
    search = value.trim();
    page = 0;
    reload();
  }

  void _catalogChanged() => widget.revision.value++;

  Future<void> _reactivateRecord(
    AdminRow row,
    Map<dynamic, AdminRow> byId,
  ) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ReactivateFacilityDialog(
        row: row,
        locationPath: pathFor(row, byId),
        onConfirm: () => data.write(
          data
              .table('preventive_facility')
              .update({'is_active': true})
              .eq('id', row['id'])
              .eq('is_active', false),
        ),
      ),
    );
    if (saved == true && mounted) {
      _catalogChanged();
      adminMessage(context, 'Facility reactivated.');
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
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _DeleteFacilityDialog(
        row: row,
        sublocations: sublocations,
        onConfirm: () => data.deleteFacilityBranch(id, reviewedIds),
      ),
    );
    if (saved != true || !mounted) return;
    page = 0;
    _catalogChanged();
    adminMessage(context, 'Facility deleted.');
  }

  Widget _typePill(AdminRow row) {
    final label = _facilityTypeLabel(row) ?? 'Facility';
    final toilet = isToilet(row);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: toilet
            ? ModernAdminPalette.indigoSoft
            : ModernAdminPalette.subtle,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: toilet
              ? ModernAdminPalette.indigoBorder
              : ModernAdminPalette.border,
        ),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: toilet
              ? ModernAdminPalette.indigoDark
              : ModernAdminPalette.inkSecondary,
        ),
      ),
    );
  }

  Widget _inactivePill() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: ModernAdminPalette.subtle,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: ModernAdminPalette.border),
    ),
    child: const Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.circle, size: 7, color: ModernAdminPalette.inkFaint),
        SizedBox(width: 6),
        Text(
          'Inactive',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: ModernAdminPalette.inkMuted,
          ),
        ),
      ],
    ),
  );

  Widget _reactivateButton(VoidCallback onPressed) => FilledButton.tonalIcon(
    style: FilledButton.styleFrom(
      backgroundColor: ModernAdminPalette.emeraldSoft,
      foregroundColor: ModernAdminPalette.emeraldDark,
      side: const BorderSide(color: ModernAdminPalette.emeraldBorder),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    onPressed: onPressed,
    icon: const Icon(Icons.restore_rounded, size: 17),
    label: const Text(
      'Reactivate',
      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
    ),
  );

  Widget _deleteButton(VoidCallback onPressed) => OutlinedButton.icon(
    style: OutlinedButton.styleFrom(
      foregroundColor: ModernAdminPalette.roseDark,
      backgroundColor: ModernAdminPalette.roseSoft,
      side: const BorderSide(color: ModernAdminPalette.roseBorder),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    onPressed: onPressed,
    icon: const Icon(Icons.delete_outline_rounded, size: 17),
    label: const Text(
      'Delete',
      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
    ),
  );

  @override
  Widget build(BuildContext context) => AdminLoad(
    listing,
    (result) => Padding(
      padding: const EdgeInsets.only(bottom: 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Breadcrumb pill bar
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
                _BreadcrumbChip(
                  label: 'Facilities',
                  icon: Icons.apartment_rounded,
                  onTap: widget.onBack,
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
                      child: const Icon(
                        Icons.history_rounded,
                        color: ModernAdminPalette.indigo,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 14),
                    const Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Facility history',
                            style: TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.6,
                              color: ModernAdminPalette.ink,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Deactivated facilities, levels, spaces, and properties. Reactivate any entry to restore it.',
                            style: TextStyle(
                              fontSize: 14,
                              color: ModernAdminPalette.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: ModernAdminPalette.inkSecondary,
                    backgroundColor: ModernAdminPalette.surface,
                    side: const BorderSide(color: ModernAdminPalette.border),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 14,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: widget.onBack,
                  icon: const Icon(Icons.arrow_back_rounded, size: 18),
                  label: const Text(
                    'Back to facilities',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),

          // Main Elevated Directory Card (matches Facilities page UI)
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
                // Search Toolbar
                Padding(
                  padding: const EdgeInsets.all(18),
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    alignment: WrapAlignment.spaceBetween,
                    children: [
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          ConstrainedBox(
                            constraints: const BoxConstraints(
                              minWidth: 260,
                              maxWidth: 400,
                            ),
                            child: TextField(
                              controller: _searchController,
                              onSubmitted: _applySearch,
                              decoration: InputDecoration(
                                hintText: 'Search deactivated facilities…',
                                hintStyle: const TextStyle(
                                  color: ModernAdminPalette.inkFaint,
                                  fontSize: 13.5,
                                ),
                                prefixIcon: const Icon(
                                  Icons.search_rounded,
                                  size: 20,
                                  color: ModernAdminPalette.inkMuted,
                                ),
                                suffixIcon:
                                    _searchController.text.isNotEmpty ||
                                        search.isNotEmpty
                                    ? IconButton(
                                        tooltip: 'Clear search',
                                        icon: const Icon(
                                          Icons.close_rounded,
                                          size: 18,
                                          color: ModernAdminPalette.inkMuted,
                                        ),
                                        onPressed: () {
                                          _searchController.clear();
                                          _applySearch('');
                                        },
                                      )
                                    : null,
                                filled: true,
                                fillColor: ModernAdminPalette.canvas,
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 12,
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
                                horizontal: 16,
                                vertical: 13,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(11),
                              ),
                            ),
                            onPressed: () =>
                                _applySearch(_searchController.text),
                            icon: const Icon(Icons.search_rounded, size: 18),
                            label: const Text(
                              'Search',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: ModernAdminPalette.subtle,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: ModernAdminPalette.border),
                        ),
                        child: Text(
                          '${result.rows.length} ${result.rows.length == 1 ? 'item' : 'items'} on page ${page + 1}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: ModernAdminPalette.inkMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: ModernAdminPalette.border),

                if (result.rows.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 48,
                    ),
                    child: Center(
                      child: Column(
                        children: [
                          Container(
                            width: 56,
                            height: 56,
                            decoration: BoxDecoration(
                              color: ModernAdminPalette.subtle,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Icon(
                              search.isNotEmpty
                                  ? Icons.search_off_rounded
                                  : Icons.history_toggle_off_rounded,
                              size: 28,
                              color: ModernAdminPalette.inkFaint,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            search.isNotEmpty
                                ? 'No deactivated facilities match "$search"'
                                : 'No deactivated facilities',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: ModernAdminPalette.ink,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            search.isNotEmpty
                                ? 'Try a different name or clear the search filter.'
                                : 'Facilities you deactivate will appear here so you can reactivate them anytime.',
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
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final compact = constraints.maxWidth < 760;
                      if (compact) {
                        return Column(
                          children: [
                            for (var i = 0; i < result.rows.length; i++) ...[
                              _buildCompactRow(result.rows[i], result.byId),
                              if (i < result.rows.length - 1)
                                const Divider(
                                  height: 1,
                                  color: ModernAdminPalette.subtle,
                                ),
                            ],
                          ],
                        );
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Container(
                            color: ModernAdminPalette.canvas,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 12,
                            ),
                            child: const Row(
                              children: [
                                Expanded(child: _FacilityHeader('FACILITY')),
                                SizedBox(width: 12),
                                SizedBox(
                                  width: 140,
                                  child: _FacilityHeader('TYPE'),
                                ),
                                SizedBox(width: 12),
                                SizedBox(
                                  width: 130,
                                  child: _FacilityHeader('STATUS'),
                                ),
                                SizedBox(width: 12),
                                SizedBox(
                                  width: 260,
                                  child: Align(
                                    alignment: Alignment.centerRight,
                                    child: _FacilityHeader('ACTIONS'),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Divider(
                            height: 1,
                            color: ModernAdminPalette.border,
                          ),
                          for (var i = 0; i < result.rows.length; i++) ...[
                            _buildDesktopRow(result.rows[i], result.byId),
                            if (i < result.rows.length - 1)
                              const Divider(
                                height: 1,
                                color: ModernAdminPalette.subtle,
                              ),
                          ],
                        ],
                      );
                    },
                  ),

                if (page > 0 || result.hasNext) ...[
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
                              onPressed: result.hasNext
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
            ),
          ),
        ],
      ),
    ),
    retry: reload,
  );

  String? _parentSubtitle(AdminRow row, Map<dynamic, AdminRow> byId) {
    final parentId = row['parent_id'];
    if (parentId == null) return null;
    final parent = byId[parentId];
    if (parent == null) return null;
    return pathFor(parent, byId);
  }

  Widget _buildDesktopRow(AdminRow row, Map<dynamic, AdminRow> byId) {
    final name = (row['name'] ?? '').toString();
    final parentPath = _parentSubtitle(row, byId);
    final type = row['facility_type'] as String?;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.subtle,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    _facilityTypeIcon(type, toilet: isToilet(row)),
                    size: 18,
                    color: ModernAdminPalette.inkMuted,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: ModernAdminPalette.ink,
                        ),
                      ),
                      if (parentPath != null && parentPath.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          parentPath,
                          maxLines: 1,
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
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 140,
            child: Align(
              alignment: Alignment.centerLeft,
              child: _typePill(row),
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 130,
            child: Align(
              alignment: Alignment.centerLeft,
              child: _inactivePill(),
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 260,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                _reactivateButton(() => _reactivateRecord(row, byId)),
                const SizedBox(width: 8),
                _deleteButton(() => _deleteRecord(row)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompactRow(AdminRow row, Map<dynamic, AdminRow> byId) {
    final name = (row['name'] ?? '').toString();
    final parentPath = _parentSubtitle(row, byId);
    final type = row['facility_type'] as String?;

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: ModernAdminPalette.subtle,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  _facilityTypeIcon(type, toilet: isToilet(row)),
                  size: 18,
                  color: ModernAdminPalette.inkMuted,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: ModernAdminPalette.ink,
                      ),
                    ),
                    if (parentPath != null && parentPath.isNotEmpty)
                      Text(
                        parentPath,
                        style: const TextStyle(
                          fontSize: 12,
                          color: ModernAdminPalette.inkMuted,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [_typePill(row), _inactivePill()],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _reactivateButton(() => _reactivateRecord(row, byId)),
              _deleteButton(() => _deleteRecord(row)),
            ],
          ),
        ],
      ),
    );
  }
}

class _ReactivateFacilityDialog extends StatefulWidget {
  const _ReactivateFacilityDialog({
    required this.row,
    required this.locationPath,
    required this.onConfirm,
  });

  final AdminRow row;
  final String locationPath;
  final Future<void> Function() onConfirm;

  @override
  State<_ReactivateFacilityDialog> createState() =>
      _ReactivateFacilityDialogState();
}

class _ReactivateFacilityDialogState extends State<_ReactivateFacilityDialog> {
  bool _busy = false;
  String? _error;

  Future<void> _confirm() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onConfirm();
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) setState(() => _error = adminError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = (widget.row['name'] ?? '').toString();
    final typeLabel = _facilityTypeLabel(widget.row) ?? 'Facility';

    return Dialog(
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
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: ModernAdminPalette.emeraldSoft,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(
                        color: ModernAdminPalette.emeraldBorder,
                      ),
                    ),
                    child: const Icon(
                      Icons.restore_rounded,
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
                          'Reactivate facility?',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                            color: ModernAdminPalette.ink,
                          ),
                        ),
                        SizedBox(height: 3),
                        Text(
                          'This facility will return to the active list and be available for scheduling again.',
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
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: ModernAdminPalette.canvas,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: ModernAdminPalette.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: ModernAdminPalette.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '$typeLabel · ${widget.locationPath}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: ModernAdminPalette.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.roseSoft,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: ModernAdminPalette.roseBorder),
                  ),
                  child: Text(
                    _error!,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: ModernAdminPalette.roseDark,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 22),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: ModernAdminPalette.inkSecondary,
                      side: const BorderSide(color: ModernAdminPalette.border),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: _busy
                        ? null
                        : () => Navigator.pop(context, false),
                    child: const Text(
                      'Cancel',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: ModernAdminPalette.emeraldDark,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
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
                        : const Icon(Icons.restore_rounded, size: 18),
                    label: Text(
                      _busy ? 'Reactivating…' : 'Reactivate',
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
}

class _ReactivateTaskTemplateDialog extends StatefulWidget {
  const _ReactivateTaskTemplateDialog({
    required this.row,
    required this.category,
    required this.onConfirm,
  });

  final AdminRow row;
  final String category;
  final Future<void> Function() onConfirm;

  @override
  State<_ReactivateTaskTemplateDialog> createState() =>
      _ReactivateTaskTemplateDialogState();
}

class _ReactivateTaskTemplateDialogState
    extends State<_ReactivateTaskTemplateDialog> {
  bool _busy = false;
  String? _error;

  Future<void> _confirm() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onConfirm();
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) setState(() => _error = adminError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = (widget.row['title'] ?? '').toString();

    return Dialog(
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
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: ModernAdminPalette.emeraldSoft,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(
                        color: ModernAdminPalette.emeraldBorder,
                      ),
                    ),
                    child: const Icon(
                      Icons.restore_rounded,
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
                          'Reactivate task template?',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                            color: ModernAdminPalette.ink,
                          ),
                        ),
                        SizedBox(height: 3),
                        Text(
                          'This template will return to the active list and be available for scheduling again.',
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
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: ModernAdminPalette.canvas,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: ModernAdminPalette.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: ModernAdminPalette.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${widget.category} · ${taskFrequencyLabel(widget.row['schedule_frequency'])}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: ModernAdminPalette.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.roseSoft,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: ModernAdminPalette.roseBorder),
                  ),
                  child: Text(
                    _error!,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: ModernAdminPalette.roseDark,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 22),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: ModernAdminPalette.inkSecondary,
                      side: const BorderSide(color: ModernAdminPalette.border),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: _busy
                        ? null
                        : () => Navigator.pop(context, false),
                    child: const Text(
                      'Cancel',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: ModernAdminPalette.emeraldDark,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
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
                        : const Icon(Icons.restore_rounded, size: 18),
                    label: Text(
                      _busy ? 'Reactivating…' : 'Reactivate template',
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
}
