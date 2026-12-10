import 'package:flutter/material.dart';

import '../../../core/utils/formatters.dart';

import 'admin_data.dart';
import 'admin_widgets.dart';

typedef PickedLocation = ({String path, String building, String category});

/// Shared modern palette for the redesigned scheduling workspace.
abstract final class ModernAdminPalette {
  static const canvas = Color(0xFFF8FAFC);
  static const surface = Color(0xFFFFFFFF);
  static const subtle = Color(0xFFF1F5F9);
  static const border = Color(0xFFE2E8F0);
  static const borderStrong = Color(0xFFCBD5E1);

  static const ink = Color(0xFF0F172A);
  static const inkSecondary = Color(0xFF334155);
  static const inkMuted = Color(0xFF64748B);
  static const inkFaint = Color(0xFF94A3B8);

  static const indigo = Color(0xFF4F46E5);
  static const indigoDark = Color(0xFF4338CA);
  static const indigoSoft = Color(0xFFEEF2FF);
  static const indigoBorder = Color(0xFFC7D2FE);

  static const emerald = Color(0xFF10B981);
  static const emeraldDark = Color(0xFF065F46);
  static const emeraldSoft = Color(0xFFECFDF5);
  static const emeraldBorder = Color(0xFFA7F3D0);

  static const amber = Color(0xFFF59E0B);
  static const amberDark = Color(0xFF92400E);
  static const amberSoft = Color(0xFFFFFBEB);
  static const amberBorder = Color(0xFFFDE68A);

  static const rose = Color(0xFFEF4444);
  static const roseDark = Color(0xFF991B1B);
  static const roseSoft = Color(0xFFFEF2F2);
  static const roseBorder = Color(0xFFFECACA);

  static List<BoxShadow> get cardShadow => const [
    BoxShadow(
      color: Color(0x0A0F172A),
      blurRadius: 16,
      offset: Offset(0, 4),
    ),
    BoxShadow(
      color: Color(0x050F172A),
      blurRadius: 4,
      offset: Offset(0, 1),
    ),
  ];
}

class AdminLocationPicker extends StatefulWidget {
  const AdminLocationPicker({
    super.key,
    required this.data,
    required this.selected,
    required this.onChanged,
    this.disabled = false,
    this.title = 'Locations',
    this.allowedSpaceTypes = const [],
    this.allowedCategories = const [],
    this.embedded = false,
  });

  final AdminData data;
  final Map<String, PickedLocation> selected;
  final VoidCallback onChanged;
  final bool disabled;
  final String title;
  final List<String> allowedSpaceTypes;
  final List<String> allowedCategories;

  /// When true, renders without an outer card wrapper (for embedding inside a step card).
  final bool embedded;

  @override
  State<AdminLocationPicker> createState() => _AdminLocationPickerState();
}

class _AdminLocationPickerState extends State<AdminLocationPicker> {
  final _searchController = TextEditingController();
  String search = '';
  String building = '';
  final selectedCategories = <String>{};
  int page = 0;
  bool selectingAll = false;
  String? error;
  late Future<PickerLocationPage> pending = _fetch(0);

  List<String> get _sortedCategories => selectedCategories.toList()..sort();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant AdminLocationPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.allowedSpaceTypes.join(',') !=
            widget.allowedSpaceTypes.join(',') ||
        oldWidget.allowedCategories.join(',') !=
            widget.allowedCategories.join(',')) {
      selectedCategories.clear();
      building = '';
      search = '';
      _searchController.clear();
      page = 0;
      error = null;
      pending = _fetch(0);
    }
  }

  Future<PickerLocationPage> _fetch(int? pageNumber) =>
      widget.data.preventivePickerLocations(
        search: search,
        building: building,
        spaceCategories: _sortedCategories,
        allowedSpaceTypes: widget.allowedSpaceTypes,
        allowedCategories: widget.allowedCategories,
        page: pageNumber,
      );

  void _reload({int pageNumber = 0}) {
    setState(() {
      page = pageNumber;
      error = null;
      pending = _fetch(pageNumber);
    });
  }

  PickedLocation _details(AdminRow row) => (
    path: row['path'] as String,
    building: (row['building'] ?? '') as String,
    category: (row['category'] ?? '') as String,
  );

  int _matchingSelectedCount() {
    final query = search.trim().toLowerCase();
    final cats = {for (final c in selectedCategories) c.trim().toLowerCase()};
    return widget.selected.values
        .where(
          (loc) =>
              (building.isEmpty || loc.building == building) &&
              (cats.isEmpty || cats.contains(loc.category.toLowerCase())) &&
              (query.isEmpty || loc.path.toLowerCase().contains(query)),
        )
        .length;
  }

  Future<void> _pickCategories(List<String> allCategories) async {
    final draft = {...selectedCategories};
    final applied = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final allSelected =
              allCategories.isNotEmpty && draft.length == allCategories.length;
          return Dialog(
            backgroundColor: ModernAdminPalette.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: ModernAdminPalette.indigoSoft,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.tune_rounded,
                            color: ModernAdminPalette.indigo,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Filter space categories',
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                  color: ModernAdminPalette.ink,
                                ),
                              ),
                              Text(
                                'Select one or more categories to include',
                                style: TextStyle(
                                  fontSize: 12.5,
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
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: ModernAdminPalette.subtle,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              foregroundColor: ModernAdminPalette.indigo,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: () => setDialogState(() {
                              if (allSelected) {
                                draft.clear();
                              } else {
                                draft
                                  ..clear()
                                  ..addAll(allCategories);
                              }
                            }),
                            icon: Icon(
                              allSelected
                                  ? Icons.deselect_rounded
                                  : Icons.select_all_rounded,
                              size: 16,
                            ),
                            label: Text(
                              allSelected ? 'Clear all' : 'Select all',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: draft.isEmpty
                                  ? ModernAdminPalette.surface
                                  : ModernAdminPalette.indigoSoft,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              draft.isEmpty
                                  ? 'All categories'
                                  : '${draft.length} selected',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: draft.isEmpty
                                    ? ModernAdminPalette.inkMuted
                                    : ModernAdminPalette.indigo,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 320),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: allCategories.length,
                        separatorBuilder: (_, _) => const Divider(
                          height: 1,
                          color: ModernAdminPalette.subtle,
                        ),
                        itemBuilder: (context, index) {
                          final cat = allCategories[index];
                          final checked = draft.contains(cat);
                          return InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => setDialogState(() {
                              if (checked) {
                                draft.remove(cat);
                              } else {
                                draft.add(cat);
                              }
                            }),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 8,
                              ),
                              child: Row(
                                children: [
                                  Checkbox(
                                    value: checked,
                                    activeColor: ModernAdminPalette.indigo,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(5),
                                    ),
                                    onChanged: (value) => setDialogState(() {
                                      if (value == true) {
                                        draft.add(cat);
                                      } else {
                                        draft.remove(cat);
                                      }
                                    }),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      cat,
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: checked
                                            ? FontWeight.w600
                                            : FontWeight.w500,
                                        color: checked
                                            ? ModernAdminPalette.ink
                                            : ModernAdminPalette.inkSecondary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: ModernAdminPalette.inkMuted,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                          ),
                          onPressed: () => Navigator.pop(dialogContext, false),
                          child: const Text('Cancel'),
                        ),
                        const SizedBox(width: 8),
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
                          onPressed: () => Navigator.pop(dialogContext, true),
                          child: const Text('Apply filters'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    if (applied == true && mounted) {
      selectedCategories
        ..clear()
        ..addAll(draft);
      _reload();
    }
  }

  Future<void> _toggleSelectAll() async {
    if (widget.disabled || selectingAll) return;
    final filterCategories = _sortedCategories;
    final filterKey = '$search|$building|${filterCategories.join(',')}';
    setState(() {
      selectingAll = true;
      error = null;
    });
    try {
      final result = await widget.data.preventivePickerLocations(
        search: search,
        building: building,
        spaceCategories: filterCategories,
        allowedSpaceTypes: widget.allowedSpaceTypes,
        allowedCategories: widget.allowedCategories,
        page: null,
      );
      if (!mounted ||
          filterKey != '$search|$building|${_sortedCategories.join(',')}') {
        return;
      }
      final matches = {
        for (final row in result.rows) row['id'] as String: _details(row),
      };
      if (matches.keys.every(widget.selected.containsKey)) {
        matches.keys.forEach(widget.selected.remove);
      } else {
        widget.selected.addAll(matches);
      }
      widget.onChanged();
      setState(() {});
    } catch (e) {
      if (mounted) setState(() => error = adminError(e));
    } finally {
      if (mounted) setState(() => selectingAll = false);
    }
  }

  Widget _buildBody(BuildContext context) {
    final matchingSelected = _matchingSelectedCount();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Modern Search + Filter toolbar
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _searchController,
                enabled: !widget.disabled && !selectingAll,
                onSubmitted: (value) {
                  search = value.trim();
                  _reload();
                },
                decoration: InputDecoration(
                  hintText: 'Search building, floor, room, or asset…',
                  hintStyle: const TextStyle(
                    color: ModernAdminPalette.inkFaint,
                    fontSize: 13.5,
                  ),
                  prefixIcon: const Icon(
                    Icons.search_rounded,
                    color: ModernAdminPalette.inkMuted,
                    size: 20,
                  ),
                  suffixIcon: _searchController.text.isNotEmpty || search.isNotEmpty
                      ? IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: ModernAdminPalette.inkMuted,
                          ),
                          onPressed: () {
                            _searchController.clear();
                            search = '';
                            _reload();
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: ModernAdminPalette.subtle,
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
            const SizedBox(width: 10),
            FilledButton.tonalIcon(
              style: FilledButton.styleFrom(
                backgroundColor: ModernAdminPalette.indigoSoft,
                foregroundColor: ModernAdminPalette.indigo,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: widget.disabled || selectingAll
                  ? null
                  : () {
                      search = _searchController.text.trim();
                      _reload();
                    },
              icon: const Icon(Icons.search_rounded, size: 18),
              label: const Text(
                'Search',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        AdminLoad(
          pending,
          (result) {
            final buildingValue = result.buildings.contains(building)
                ? building
                : '';
            final activeCategories = _sortedCategories
                .where(result.categories.contains)
                .toList();
            final rangeStart = result.total == 0 ? 0 : page * 50 + 1;
            final rangeEnd = (page * 50 + result.rows.length).clamp(
              0,
              result.total,
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    // Modern Building dropdown
                    Container(
                      height: 42,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: buildingValue.isEmpty
                            ? ModernAdminPalette.surface
                            : ModernAdminPalette.indigoSoft,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: buildingValue.isEmpty
                              ? ModernAdminPalette.border
                              : ModernAdminPalette.indigoBorder,
                        ),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: buildingValue,
                          icon: const Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 18,
                            color: ModernAdminPalette.inkMuted,
                          ),
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                            color: ModernAdminPalette.ink,
                          ),
                          dropdownColor: ModernAdminPalette.surface,
                          borderRadius: BorderRadius.circular(12),
                          items: [
                            const DropdownMenuItem(
                              value: '',
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.apartment_rounded,
                                    size: 16,
                                    color: ModernAdminPalette.inkMuted,
                                  ),
                                  SizedBox(width: 8),
                                  Text('All buildings'),
                                ],
                              ),
                            ),
                            for (final name in result.buildings)
                              DropdownMenuItem(value: name, child: Text(name)),
                          ],
                          onChanged: widget.disabled || selectingAll
                              ? null
                              : (value) {
                                  building = value ?? '';
                                  _reload();
                                },
                        ),
                      ),
                    ),
                    // Modern Multi-Select Space Categories pill button
                    InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap:
                          widget.disabled ||
                              selectingAll ||
                              result.categories.isEmpty
                          ? null
                          : () => _pickCategories(result.categories),
                      child: Container(
                        height: 42,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          color: activeCategories.isEmpty
                              ? ModernAdminPalette.surface
                              : ModernAdminPalette.indigoSoft,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: activeCategories.isEmpty
                                ? ModernAdminPalette.border
                                : ModernAdminPalette.indigoBorder,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.category_outlined,
                              size: 16,
                              color: activeCategories.isEmpty
                                  ? ModernAdminPalette.inkMuted
                                  : ModernAdminPalette.indigo,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              activeCategories.isEmpty
                                  ? 'Space categories'
                                  : 'Space categories',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500,
                                color: activeCategories.isEmpty
                                    ? ModernAdminPalette.ink
                                    : ModernAdminPalette.indigoDark,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: activeCategories.isEmpty
                                    ? ModernAdminPalette.subtle
                                    : ModernAdminPalette.indigo,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                activeCategories.isEmpty
                                    ? 'All'
                                    : '${activeCategories.length}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: activeCategories.isEmpty
                                      ? ModernAdminPalette.inkMuted
                                      : Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (widget.selected.isNotEmpty)
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          foregroundColor: ModernAdminPalette.rose,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: widget.disabled || selectingAll
                            ? null
                            : () {
                                widget.selected.clear();
                                widget.onChanged();
                                setState(() {});
                              },
                        icon: const Icon(Icons.delete_sweep_outlined, size: 17),
                        label: const Text(
                          'Clear selection',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                      ),
                  ],
                ),
                if (activeCategories.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final cat in activeCategories)
                        Container(
                          padding: const EdgeInsets.only(
                            left: 10,
                            right: 6,
                            top: 4,
                            bottom: 4,
                          ),
                          decoration: BoxDecoration(
                            color: ModernAdminPalette.indigoSoft,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: ModernAdminPalette.indigoBorder,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                cat,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: ModernAdminPalette.indigoDark,
                                ),
                              ),
                              const SizedBox(width: 4),
                              InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: widget.disabled || selectingAll
                                    ? null
                                    : () {
                                        selectedCategories.remove(cat);
                                        _reload();
                                      },
                                child: const Icon(
                                  Icons.close_rounded,
                                  size: 14,
                                  color: ModernAdminPalette.indigo,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 14),
                // Selection bar
                Container(
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: ModernAdminPalette.border),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        color: ModernAdminPalette.subtle,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            Checkbox(
                              tristate: true,
                              activeColor: ModernAdminPalette.indigo,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(5),
                              ),
                              value: matchingSelected == 0
                                  ? false
                                  : matchingSelected >= result.total &&
                                        result.total > 0
                                  ? true
                                  : null,
                              onChanged:
                                  widget.disabled ||
                                      selectingAll ||
                                      result.total == 0
                                  ? null
                                  : (_) => _toggleSelectAll(),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                selectingAll
                                    ? 'Updating selection…'
                                    : 'Select all matching (${result.total})',
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: ModernAdminPalette.ink,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: widget.selected.isEmpty
                                    ? ModernAdminPalette.surface
                                    : ModernAdminPalette.emeraldSoft,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: widget.selected.isEmpty
                                      ? ModernAdminPalette.border
                                      : ModernAdminPalette.emeraldBorder,
                                ),
                              ),
                              child: Text(
                                '${widget.selected.length} selected',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: widget.selected.isEmpty
                                      ? ModernAdminPalette.inkMuted
                                      : ModernAdminPalette.emeraldDark,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Divider(
                        height: 1,
                        color: ModernAdminPalette.border,
                      ),
                      if (error case final message?)
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(
                            message,
                            style: const TextStyle(
                              color: ModernAdminPalette.roseDark,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      if (result.rows.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 28,
                          ),
                          child: Center(
                            child: Column(
                              children: [
                                Icon(
                                  Icons.location_off_outlined,
                                  color: ModernAdminPalette.inkFaint,
                                  size: 28,
                                ),
                                SizedBox(height: 8),
                                Text(
                                  'No matching locations found',
                                  style: TextStyle(
                                    color: ModernAdminPalette.inkMuted,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      else
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 330),
                          child: ListView.separated(
                            key: ValueKey((
                              page,
                              search,
                              building,
                              activeCategories.join(','),
                            )),
                            shrinkWrap: true,
                            itemCount: result.rows.length,
                            separatorBuilder: (_, _) => const Divider(
                              height: 1,
                              color: ModernAdminPalette.subtle,
                            ),
                            itemBuilder: (context, index) {
                              final location = result.rows[index];
                              final id = location['id'] as String;
                              final isChecked = widget.selected.containsKey(id);
                              final path = location['path'] as String;
                              final parts = path.split(' / ');
                              final leaf = parts.last;
                              final prefix = parts.length > 1
                                  ? parts
                                        .sublist(0, parts.length - 1)
                                        .join(' / ')
                                  : null;
                              final cat = (location['category'] ?? '') as String;
                              final lastServiced =
                                  location['last_serviced_on']?.toString();

                              return Material(
                                color: isChecked
                                    ? ModernAdminPalette.indigoSoft.withValues(
                                        alpha: 0.45,
                                      )
                                    : ModernAdminPalette.surface,
                                child: InkWell(
                                  onTap: widget.disabled || selectingAll
                                      ? null
                                      : () {
                                          if (isChecked) {
                                            widget.selected.remove(id);
                                          } else {
                                            widget.selected[id] = _details(
                                              location,
                                            );
                                          }
                                          widget.onChanged();
                                          setState(() {});
                                        },
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 10,
                                    ),
                                    child: Row(
                                      children: [
                                        Checkbox(
                                          value: isChecked,
                                          activeColor:
                                              ModernAdminPalette.indigo,
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              5,
                                            ),
                                          ),
                                          onChanged:
                                              widget.disabled || selectingAll
                                              ? null
                                              : (checked) {
                                                  if (checked == true) {
                                                    widget.selected[id] =
                                                        _details(location);
                                                  } else {
                                                    widget.selected.remove(id);
                                                  }
                                                  widget.onChanged();
                                                  setState(() {});
                                                },
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                leaf,
                                                style: const TextStyle(
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w600,
                                                  color: ModernAdminPalette.ink,
                                                ),
                                              ),
                                              if (prefix != null)
                                                Text(
                                                  prefix,
                                                  style: const TextStyle(
                                                    fontSize: 12,
                                                    color: ModernAdminPalette
                                                        .inkMuted,
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                        if (lastServiced != null) ...[
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 3,
                                            ),
                                            decoration: BoxDecoration(
                                              color: ModernAdminPalette
                                                  .emeraldSoft,
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              'Serviced $lastServiced',
                                              style: const TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                                color: ModernAdminPalette
                                                    .emeraldDark,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                        ],
                                        if (cat.isNotEmpty)
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 9,
                                              vertical: 4,
                                            ),
                                            decoration: BoxDecoration(
                                              color: ModernAdminPalette.subtle,
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                            child: Text(
                                              cat,
                                              style: const TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w600,
                                                color: ModernAdminPalette
                                                    .inkSecondary,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      if (result.total > 50) ...[
                        const Divider(
                          height: 1,
                          color: ModernAdminPalette.border,
                        ),
                        Container(
                          color: ModernAdminPalette.canvas,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          child: Row(
                            children: [
                              Text(
                                'Showing $rangeStart–$rangeEnd of ${result.total}',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: ModernAdminPalette.inkMuted,
                                ),
                              ),
                              const Spacer(),
                              IconButton(
                                tooltip: 'Previous page',
                                onPressed: page > 0
                                    ? () => _reload(pageNumber: page - 1)
                                    : null,
                                icon: const Icon(
                                  Icons.chevron_left_rounded,
                                  size: 20,
                                ),
                              ),
                              Text(
                                'Page ${page + 1}',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: ModernAdminPalette.ink,
                                ),
                              ),
                              IconButton(
                                tooltip: 'Next page',
                                onPressed: (page + 1) * 50 < result.total
                                    ? () => _reload(pageNumber: page + 1)
                                    : null,
                                icon: const Icon(
                                  Icons.chevron_right_rounded,
                                  size: 20,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            );
          },
          retry: () => _reload(pageNumber: page),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.embedded) return _buildBody(context);
    return Container(
      decoration: BoxDecoration(
        color: ModernAdminPalette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: ModernAdminPalette.border),
        boxShadow: ModernAdminPalette.cardShadow,
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                widget.title,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: ModernAdminPalette.ink,
                ),
              ),
              const Spacer(),
              Text(
                '${widget.selected.length} selected',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: ModernAdminPalette.indigo,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _buildBody(context),
        ],
      ),
    );
  }
}

class AdminDraftDaysView extends StatefulWidget {
  const AdminDraftDaysView({super.key, required this.result});

  final AdminRow result;

  static int assignedCount(AdminRow result) => adminRows(result['days']).fold(
    0,
    (sum, day) => sum + adminRows(day['assignments']).length,
  );

  static int unassignedCount(AdminRow result) => adminRows(result['days']).fold(
    0,
    (sum, day) => sum + adminRows(day['unassigned']).length,
  );

  static int uniqueWorkerCount(AdminRow result) {
    final ids = <String>{};
    for (final day in adminRows(result['days'])) {
      for (final row in adminRows(day['assignments'])) {
        final id = row['worker_id']?.toString() ?? row['worker_name']?.toString();
        if (id != null && id.isNotEmpty) ids.add(id);
      }
    }
    return ids.length;
  }

  @override
  State<AdminDraftDaysView> createState() => _AdminDraftDaysViewState();
}

class _AdminDraftDaysViewState extends State<AdminDraftDaysView> {
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool _matches(AdminRow row, String q) {
    final location = (row['path'] ?? '').toString().toLowerCase();
    final worker = (row['worker_name'] ?? '').toString().toLowerCase();
    return location.contains(q) || worker.contains(q);
  }

  @override
  Widget build(BuildContext context) {
    final days = adminRows(widget.result['days']);
    final assigned = AdminDraftDaysView.assignedCount(widget.result);
    final unassigned = AdminDraftDaysView.unassignedCount(widget.result);
    final total = assigned + unassigned;
    final coveragePct = total == 0 ? 0 : ((assigned / total) * 100).round();
    final workers = AdminDraftDaysView.uniqueWorkerCount(widget.result);

    final q = _query.trim().toLowerCase();
    final filteredDays = <({
      String date,
      List<AdminRow> assignments,
      List<AdminRow> unassigned,
    })>[];
    var matchingCount = 0;

    for (final day in days) {
      final dayAssignments = adminRows(day['assignments']);
      final dayUnassigned = adminRows(day['unassigned']);
      if (q.isEmpty) {
        filteredDays.add((
          date: day['date'] as String,
          assignments: dayAssignments,
          unassigned: dayUnassigned,
        ));
      } else {
        final matchedAssigned = [
          for (final row in dayAssignments)
            if (_matches(row, q)) row,
        ];
        final matchedUnassigned = [
          for (final row in dayUnassigned)
            if (_matches(row, q)) row,
        ];
        if (matchedAssigned.isNotEmpty || matchedUnassigned.isNotEmpty) {
          matchingCount += matchedAssigned.length + matchedUnassigned.length;
          filteredDays.add((
            date: day['date'] as String,
            assignments: matchedAssigned,
            unassigned: matchedUnassigned,
          ));
        }
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Modern KPI stat strip
        Wrap(
          spacing: 14,
          runSpacing: 14,
          children: [
            _MetricCard(
              icon: Icons.check_circle_outline_rounded,
              iconColor: ModernAdminPalette.emerald,
              iconBg: ModernAdminPalette.emeraldSoft,
              label: 'Assigned tasks',
              value: '$assigned',
              badge: '$coveragePct% coverage',
              badgeColor: ModernAdminPalette.emeraldDark,
              badgeBg: ModernAdminPalette.emeraldSoft,
            ),
            _MetricCard(
              icon: unassigned == 0
                  ? Icons.verified_outlined
                  : Icons.warning_amber_rounded,
              iconColor: unassigned == 0
                  ? ModernAdminPalette.emerald
                  : ModernAdminPalette.amber,
              iconBg: unassigned == 0
                  ? ModernAdminPalette.emeraldSoft
                  : ModernAdminPalette.amberSoft,
              label: 'Unassigned',
              value: '$unassigned',
              badge: unassigned == 0 ? 'All covered' : 'Capacity limit',
              badgeColor: unassigned == 0
                  ? ModernAdminPalette.emeraldDark
                  : ModernAdminPalette.amberDark,
              badgeBg: unassigned == 0
                  ? ModernAdminPalette.emeraldSoft
                  : ModernAdminPalette.amberSoft,
            ),
            _MetricCard(
              icon: Icons.groups_outlined,
              iconColor: ModernAdminPalette.indigo,
              iconBg: ModernAdminPalette.indigoSoft,
              label: 'Active days · Staff',
              value: '${days.length}d · $workers',
              badge: 'OR-Tools optimized',
              badgeColor: ModernAdminPalette.indigoDark,
              badgeBg: ModernAdminPalette.indigoSoft,
            ),
          ],
        ),
        const SizedBox(height: 18),
        if (days.isNotEmpty) ...[
          // Modern Search Bar (Location & Worker Name)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: ModernAdminPalette.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: ModernAdminPalette.border),
              boxShadow: ModernAdminPalette.cardShadow,
            ),
            child: Wrap(
              spacing: 12,
              runSpacing: 10,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: 260,
                    maxWidth: 460,
                  ),
                  child: TextField(
                    controller: _searchController,
                    onChanged: (value) => setState(() => _query = value),
                    decoration: InputDecoration(
                      hintText: 'Search by location or worker name…',
                      hintStyle: const TextStyle(
                        color: ModernAdminPalette.inkFaint,
                        fontSize: 13.5,
                      ),
                      prefixIcon: const Icon(
                        Icons.search_rounded,
                        size: 20,
                        color: ModernAdminPalette.inkMuted,
                      ),
                      suffixIcon: _query.isNotEmpty
                          ? IconButton(
                              tooltip: 'Clear search',
                              icon: const Icon(
                                Icons.close_rounded,
                                size: 18,
                                color: ModernAdminPalette.inkMuted,
                              ),
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _query = '');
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
                if (q.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: matchingCount == 0
                          ? ModernAdminPalette.amberSoft
                          : ModernAdminPalette.indigoSoft,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: matchingCount == 0
                            ? ModernAdminPalette.amberBorder
                            : ModernAdminPalette.indigoBorder,
                      ),
                    ),
                    child: Text(
                      matchingCount == 0
                          ? 'No matching tasks'
                          : '$matchingCount matching ${matchingCount == 1 ? 'task' : 'tasks'} across ${filteredDays.length} ${filteredDays.length == 1 ? 'day' : 'days'}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: matchingCount == 0
                            ? ModernAdminPalette.amberDark
                            : ModernAdminPalette.indigoDark,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],
        if (days.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: ModernAdminPalette.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: ModernAdminPalette.border),
            ),
            child: const Center(
              child: Text(
                'No work is due for these dates.',
                style: TextStyle(color: ModernAdminPalette.inkMuted),
              ),
            ),
          )
        else if (filteredDays.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 38),
            decoration: BoxDecoration(
              color: ModernAdminPalette.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: ModernAdminPalette.border),
            ),
            child: Center(
              child: Column(
                children: [
                  const Icon(
                    Icons.search_off_rounded,
                    size: 30,
                    color: ModernAdminPalette.inkFaint,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'No tasks match "${_query.trim()}"',
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: ModernAdminPalette.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Try searching another building, room, asset, or worker name.',
                    style: TextStyle(
                      fontSize: 13,
                      color: ModernAdminPalette.inkMuted,
                    ),
                  ),
                ],
              ),
            ),
          )
        else
          for (var i = 0; i < filteredDays.length; i++) ...[
            _DraftDayCard(
              key: ValueKey((filteredDays[i].date, q.isNotEmpty)),
              date: filteredDays[i].date,
              assignments: filteredDays[i].assignments,
              unassigned: filteredDays[i].unassigned,
              initiallyExpanded: q.isNotEmpty ? i < 5 : i == 0,
            ),
            if (i < filteredDays.length - 1) const SizedBox(height: 12),
          ],
      ],
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.icon,
    required this.iconColor,
    required this.iconBg,
    required this.label,
    required this.value,
    required this.badge,
    required this.badgeColor,
    required this.badgeBg,
  });

  final IconData icon;
  final Color iconColor;
  final Color iconBg;
  final String label;
  final String value;
  final String badge;
  final Color badgeColor;
  final Color badgeBg;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 245,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: ModernAdminPalette.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: ModernAdminPalette.border),
        boxShadow: ModernAdminPalette.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, color: iconColor, size: 19),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  badge,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: badgeColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            value,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: ModernAdminPalette.ink,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: const TextStyle(
              fontSize: 12.5,
              color: ModernAdminPalette.inkMuted,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _DraftDayCard extends StatefulWidget {
  const _DraftDayCard({
    super.key,
    required this.date,
    required this.assignments,
    required this.unassigned,
    required this.initiallyExpanded,
  });

  final String date;
  final List<AdminRow> assignments;
  final List<AdminRow> unassigned;
  final bool initiallyExpanded;

  @override
  State<_DraftDayCard> createState() => _DraftDayCardState();
}

class _DraftDayCardState extends State<_DraftDayCard> {
  static const pageSize = 25;
  late bool expanded = widget.initiallyExpanded;
  int page = 0;

  @override
  void didUpdateWidget(covariant _DraftDayCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final total = widget.assignments.length + widget.unassigned.length;
    if (page * pageSize >= total && page != 0) {
      page = 0;
    }
  }

  String _time(int minutes) =>
      clockLabel(minutes ~/ 60 % 24, minutes % 60);

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final allRows = [...widget.assignments, ...widget.unassigned];
    final count = allRows.length;
    final visible = allRows.skip(page * pageSize).take(pageSize).toList();
    final rangeStart = count == 0 ? 0 : page * pageSize + 1;
    final rangeEnd = (page * pageSize + visible.length).clamp(0, count);

    return Container(
      decoration: BoxDecoration(
        color: ModernAdminPalette.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: ModernAdminPalette.border),
        boxShadow: ModernAdminPalette.cardShadow,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => setState(() => expanded = !expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: ModernAdminPalette.indigoSoft,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.calendar_today_rounded,
                          size: 14,
                          color: ModernAdminPalette.indigo,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          widget.date,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: ModernAdminPalette.indigoDark,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: ModernAdminPalette.emeraldSoft,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '${widget.assignments.length} assigned',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: ModernAdminPalette.emeraldDark,
                      ),
                    ),
                  ),
                  if (widget.unassigned.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: ModernAdminPalette.amberSoft,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        '${widget.unassigned.length} unassigned',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: ModernAdminPalette.amberDark,
                        ),
                      ),
                    ),
                  ],
                  const Spacer(),
                  Icon(
                    expanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    color: ModernAdminPalette.inkMuted,
                  ),
                ],
              ),
            ),
          ),
          if (expanded) ...[
            const Divider(height: 1, color: ModernAdminPalette.border),
            // Modern table header
            Container(
              color: ModernAdminPalette.canvas,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              child: const Row(
                children: [
                  Expanded(flex: 2, child: _TableHeaderLabel('TASK')),
                  Expanded(flex: 3, child: _TableHeaderLabel('LOCATION')),
                  Expanded(flex: 2, child: _TableHeaderLabel('TIME')),
                  Expanded(flex: 2, child: _TableHeaderLabel('WORKER')),
                ],
              ),
            ),
            const Divider(height: 1, color: ModernAdminPalette.border),
            if (visible.isEmpty)
              const Padding(
                padding: EdgeInsets.all(20),
                child: Text(
                  'No assignments for this date.',
                  style: TextStyle(color: ModernAdminPalette.inkMuted),
                ),
              )
            else
              for (var i = 0; i < visible.length; i++) ...[
                _buildRow(visible[i]),
                if (i < visible.length - 1)
                  const Divider(height: 1, color: ModernAdminPalette.subtle),
              ],
            if (count > pageSize) ...[
              const Divider(height: 1, color: ModernAdminPalette.border),
              Container(
                color: ModernAdminPalette.canvas,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Text(
                      'Showing $rangeStart–$rangeEnd of $count',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: ModernAdminPalette.inkMuted,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Previous page',
                      onPressed: page > 0
                          ? () => setState(() => page -= 1)
                          : null,
                      icon: const Icon(Icons.chevron_left_rounded, size: 20),
                    ),
                    Text(
                      'Page ${page + 1}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: ModernAdminPalette.ink,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Next page',
                      onPressed: (page + 1) * pageSize < count
                          ? () => setState(() => page += 1)
                          : null,
                      icon: const Icon(Icons.chevron_right_rounded, size: 20),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildRow(AdminRow row) {
    final workerName = row['worker_name']?.toString();
    final isAssigned = workerName != null && workerName.isNotEmpty;
    final start = row['starts'];
    final end = row['ends'];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: Text(
              (row['title'] ?? '').toString(),
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: ModernAdminPalette.ink,
              ),
            ),
          ),
          Expanded(
            flex: 3,
            child: Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Text(
                (row['path'] ?? '—').toString(),
                style: const TextStyle(
                  fontSize: 13,
                  color: ModernAdminPalette.inkSecondary,
                ),
              ),
            ),
          ),
          Expanded(
            flex: 2,
            child: Align(
              alignment: Alignment.centerLeft,
              child: start is int && end is int
                  ? Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: ModernAdminPalette.subtle,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '${_time(start)} – ${_time(end)}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: ModernAdminPalette.inkSecondary,
                        ),
                      ),
                    )
                  : const Text(
                      '—',
                      style: TextStyle(color: ModernAdminPalette.inkFaint),
                    ),
            ),
          ),
          Expanded(
            flex: 2,
            child: isAssigned
                ? Row(
                    children: [
                      CircleAvatar(
                        radius: 13,
                        backgroundColor: ModernAdminPalette.indigoSoft,
                        foregroundColor: ModernAdminPalette.indigoDark,
                        child: Text(
                          _initials(workerName),
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          workerName,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: ModernAdminPalette.ink,
                          ),
                        ),
                      ),
                    ],
                  )
                : Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: ModernAdminPalette.amberSoft,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      (row['reason'] ?? 'Unassigned').toString(),
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: ModernAdminPalette.amberDark,
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _TableHeaderLabel extends StatelessWidget {
  const _TableHeaderLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Text(
    label,
    style: const TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.7,
      color: ModernAdminPalette.inkMuted,
    ),
  );
}
