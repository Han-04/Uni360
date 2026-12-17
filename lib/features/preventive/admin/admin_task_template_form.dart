import 'package:flutter/material.dart';

import '../presentation/widgets/tarumt_patrol_map.dart';
import 'admin_data.dart';
import 'admin_location_picker.dart' show ModernAdminPalette;
import 'admin_widgets.dart';

const cleaningSpaceTypes = {
  'room': 'Room',
  'toilet': 'Toilet',
  'corridor': 'Corridor',
  'stairs': 'Stairs',
  'lecture_hall': 'Lecture hall',
};

const taskScheduleFrequencies = {
  'temporary': 'Temporary',
  'daily': 'Daily',
  'weekly': 'Weekly',
  'monthly': 'Monthly',
};

String taskFrequencyLabel(Object? value) =>
    taskScheduleFrequencies[value?.toString()] ?? 'Temporary';

InputDecoration _templateFieldDecoration(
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
    borderSide: const BorderSide(color: ModernAdminPalette.indigo, width: 1.5),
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

Future<void> showTaskTemplateDetails(
  BuildContext context,
  AdminRow template, {
  required String category,
}) {
  final title = (template['title'] ?? '').toString();
  final note = fieldText(template, 'instructions');
  final checkpoints = parsePatrolCheckpoints(template['patrol_checkpoints']);
  final checklist = (template['checklist'] as List? ?? const []).cast<String>();
  final active = template['is_active'] == true;
  final freq = taskFrequencyLabel(template['schedule_frequency']);
  final details = [
    (Icons.label_outline_rounded, 'Category', category),
    (Icons.repeat_rounded, 'Schedule type', freq),
    (
      Icons.schedule_rounded,
      'Work time',
      '${template['duration_minutes'] ?? 0} min',
    ),
    (
      Icons.badge_outlined,
      'Required job role',
      optionalField(template, 'required_job_role') ?? 'Any job role',
    ),
  ];

  return showDialog<void>(
    context: context,
    builder: (dialogContext) => Dialog(
      backgroundColor: ModernAdminPalette.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680, maxHeight: 780),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 22, 16, 16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: ModernAdminPalette.indigoSoft,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(
                        color: ModernAdminPalette.indigoBorder,
                      ),
                    ),
                    child: const Icon(
                      Icons.checklist_rtl_rounded,
                      color: ModernAdminPalette.indigo,
                      size: 23,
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
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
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
                                  const SizedBox(width: 5),
                                  Text(
                                    active ? 'Active' : 'Inactive',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: active
                                          ? ModernAdminPalette.emeraldDark
                                          : ModernAdminPalette.inkMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: ModernAdminPalette.indigoSoft,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: ModernAdminPalette.indigoBorder,
                                ),
                              ),
                              child: Text(
                                freq,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: ModernAdminPalette.indigoDark,
                                ),
                              ),
                            ),
                          ],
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

            // Body
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 4 Detail Tiles
                    LayoutBuilder(
                      builder: (_, constraints) {
                        final twoCols = constraints.maxWidth >= 460;
                        final tileWidth = twoCols
                            ? (constraints.maxWidth - 12) / 2
                            : constraints.maxWidth;
                        return Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            for (final (icon, label, value) in details)
                              Container(
                                width: tileWidth,
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: ModernAdminPalette.canvas,
                                  borderRadius: BorderRadius.circular(13),
                                  border: Border.all(
                                    color: ModernAdminPalette.border,
                                  ),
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
                                        icon,
                                        size: 17,
                                        color: ModernAdminPalette.indigo,
                                      ),
                                    ),
                                    const SizedBox(width: 11),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            label.toUpperCase(),
                                            style: const TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w700,
                                              letterSpacing: 0.6,
                                              color:
                                                  ModernAdminPalette.inkMuted,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            value,
                                            style: const TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w700,
                                              color: ModernAdminPalette.ink,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 18),

                    // Checklist Card
                    AdminTaskChecklist(items: checklist),

                    // Patrol Route Section
                    if (checkpoints.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      Container(
                        decoration: BoxDecoration(
                          color: ModernAdminPalette.surface,
                          borderRadius: BorderRadius.circular(15),
                          border: Border.all(color: ModernAdminPalette.border),
                        ),
                        clipBehavior: Clip.antiAlias,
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
                                  const Icon(
                                    Icons.route_rounded,
                                    size: 17,
                                    color: ModernAdminPalette.indigo,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'PATROL ROUTE & CHECKPOINTS (${checkpoints.length})',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.7,
                                        color: ModernAdminPalette.inkMuted,
                                      ),
                                    ),
                                  ),
                                  FilledButton.tonalIcon(
                                    style: FilledButton.styleFrom(
                                      backgroundColor:
                                          ModernAdminPalette.indigoSoft,
                                      foregroundColor:
                                          ModernAdminPalette.indigoDark,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 8,
                                      ),
                                      minimumSize: Size.zero,
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(9),
                                      ),
                                    ),
                                    onPressed: () => showPatrolQrCodesDialog(
                                      dialogContext,
                                      checkpoints,
                                      title: '$title · Checkpoint QR Codes',
                                    ),
                                    icon: const Icon(
                                      Icons.qr_code_2_rounded,
                                      size: 16,
                                    ),
                                    label: const Text(
                                      'View / Print QR codes',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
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
                            Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(12),
                                    child: TarumtPatrolMapCanvas(
                                      checkpoints: checkpoints,
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      for (final cp in checkpoints)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 6,
                                          ),
                                          decoration: BoxDecoration(
                                            color: ModernAdminPalette.subtle,
                                            borderRadius: BorderRadius.circular(
                                              9,
                                            ),
                                            border: Border.all(
                                              color: ModernAdminPalette.border,
                                            ),
                                          ),
                                          child: Text(
                                            '${cp.order}. ${cp.label}',
                                            style: const TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w600,
                                              color: ModernAdminPalette
                                                  .inkSecondary,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],

                    // Note Card
                    if (note.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      Container(
                        decoration: BoxDecoration(
                          color: ModernAdminPalette.canvas,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: ModernAdminPalette.border),
                        ),
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Row(
                              children: [
                                Icon(
                                  Icons.notes_rounded,
                                  size: 16,
                                  color: ModernAdminPalette.indigo,
                                ),
                                SizedBox(width: 7),
                                Text(
                                  'NOTE',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.7,
                                    color: ModernAdminPalette.inkMuted,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              note,
                              style: const TextStyle(
                                fontSize: 13.5,
                                color: ModernAdminPalette.inkSecondary,
                                height: 1.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),

            const Divider(height: 1, color: ModernAdminPalette.border),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: ModernAdminPalette.indigo,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 22,
                        vertical: 13,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    child: const Text(
                      'Close',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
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

class AdminTaskChecklist extends StatelessWidget {
  const AdminTaskChecklist({super.key, required this.items});

  final List<String> items;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: ModernAdminPalette.surface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: ModernAdminPalette.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: ModernAdminPalette.canvas,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                const Icon(
                  Icons.fact_check_outlined,
                  size: 17,
                  color: ModernAdminPalette.indigo,
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'CHECKLIST',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.7,
                      color: ModernAdminPalette.inkMuted,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: ModernAdminPalette.border),
                  ),
                  child: Text(
                    '${items.length} ${items.length == 1 ? 'step' : 'steps'}',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: ModernAdminPalette.inkMuted,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: ModernAdminPalette.border),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (items.isEmpty)
                  const Text(
                    'No tasks added yet.',
                    style: TextStyle(
                      fontSize: 13,
                      color: ModernAdminPalette.inkMuted,
                    ),
                  ),
                for (final (index, task) in items.indexed) ...[
                  if (index > 0)
                    const Divider(height: 20, color: ModernAdminPalette.border),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        label: 'Task ${index + 1}',
                        excludeSemantics: true,
                        child: Container(
                          width: 26,
                          height: 26,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: ModernAdminPalette.indigoSoft,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: ModernAdminPalette.indigoBorder,
                            ),
                          ),
                          child: Text(
                            '${index + 1}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: ModernAdminPalette.indigoDark,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(
                            task,
                            style: const TextStyle(
                              fontSize: 13.5,
                              color: ModernAdminPalette.ink,
                              height: 1.45,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Future<bool> showTaskTemplateForm(
  BuildContext context, {
  required AdminData data,
  required Map<String, List<String>> categories,
  required List<String> workerRoles,
  AdminRow? template,
  String? existingCategory,
}) async {
  final saved = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _TaskTemplateEditorDialog(
      data: data,
      categories: categories,
      workerRoles: workerRoles,
      template: template,
      existingCategory: existingCategory,
    ),
  );
  return saved == true;
}

class _TaskTemplateEditorDialog extends StatefulWidget {
  const _TaskTemplateEditorDialog({
    required this.data,
    required this.categories,
    required this.workerRoles,
    this.template,
    this.existingCategory,
  });

  final AdminData data;
  final Map<String, List<String>> categories;
  final List<String> workerRoles;
  final AdminRow? template;
  final String? existingCategory;

  @override
  State<_TaskTemplateEditorDialog> createState() =>
      _TaskTemplateEditorDialogState();
}

class _TaskTemplateEditorDialogState extends State<_TaskTemplateEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final Map<String, List<String>> _catalog;
  final _drafts = <String, List<AdminChecklistStep>>{};
  late final Set<String> _spaces;
  late List<PatrolCheckpoint> _checkpoints;
  late bool _enablePatrolRoute;
  late final Map<String, String> _roleOptions;

  late final TextEditingController _titleController;
  late final TextEditingController _durationController;
  late final TextEditingController _instructionsController;
  late final TextEditingController _certificationController;
  late final TextEditingController _equipmentController;

  String? _category;
  String? _scheduleFrequency;
  String _requiredJobRole = '';

  bool _busy = false;
  String? _error;
  List<PatrolFacilityOption> _patrolFacilities = const [];

  bool get _isEdit => widget.template != null;

  @override
  void initState() {
    super.initState();
    _loadPatrolFacilities();
    _catalog = Map.of(widget.categories);
    _spaces = (widget.template?['cleaning_space_types'] as List? ?? [])
        .cast<String>()
        .toSet();
    _checkpoints = parsePatrolCheckpoints(
      widget.template?['patrol_checkpoints'],
    );
    _enablePatrolRoute = _checkpoints.isNotEmpty;

    _category = widget.existingCategory;
    if (_category != null) {
      _catalog.putIfAbsent(_category!, () => const []);
      _drafts[_category!] = [
        for (final text in (widget.template?['checklist'] as List? ?? const []))
          AdminChecklistStep(text as String),
      ];
    }

    _roleOptions = {
      '': 'Any job role',
      for (final role in widget.workerRoles) role: role,
    };
    if (widget.template?['required_job_role'] case final String savedRole) {
      _roleOptions.putIfAbsent(
        savedRole,
        () => '$savedRole (previously selected)',
      );
      _requiredJobRole = savedRole;
    }

    final savedFreq = widget.template?['schedule_frequency']?.toString();
    _scheduleFrequency =
        savedFreq != null && taskScheduleFrequencies.containsKey(savedFreq)
        ? savedFreq
        : null;

    _titleController = TextEditingController(
      text: (widget.template?['title'] ?? '').toString(),
    );
    _durationController = TextEditingController(
      text: widget.template?['duration_minutes']?.toString() ?? '',
    );
    _instructionsController = TextEditingController(
      text: (widget.template?['instructions'] ?? '').toString(),
    );
    _certificationController = TextEditingController(
      text: (widget.template?['cleaning_certification'] ?? '').toString(),
    );
    _equipmentController = TextEditingController(
      text: (widget.template?['cleaning_equipment'] ?? '').toString(),
    );
  }

  Future<void> _loadPatrolFacilities() async {
    final items = await loadPatrolFacilityOptions();
    if (mounted && items.isNotEmpty) {
      setState(() {
        _patrolFacilities = items;
        if (_checkpoints.isNotEmpty) {
          _checkpoints = linkPatrolCheckpointsToFacilities(_checkpoints, items);
        }
      });
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _durationController.dispose();
    _instructionsController.dispose();
    _certificationController.dispose();
    _equipmentController.dispose();
    super.dispose();
  }

  List<AdminChecklistStep> _stepsFor(String? category) {
    final key = category ?? '';
    return _drafts.putIfAbsent(
      key,
      () => [
        for (final item in _catalog[key] ?? const []) AdminChecklistStep(item),
      ],
    );
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final category = (_category ?? '').trim();
    final frequency = (_scheduleFrequency ?? '').trim();
    if (category.isEmpty || frequency.isEmpty) return;

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final steps = _stepsFor(category);
      final cert = _certificationController.text.trim();
      final equip = _equipmentController.text.trim();
      final isPatrolCategory = category.toLowerCase().contains('patrol');
      final isToiletCleaning = category.toLowerCase() == 'toilet cleaning';
      await widget.data.saveTaskTemplate({
        'title': _titleController.text.trim(),
        'category': category,
        'schedule_frequency': frequency,
        'instructions': _instructionsController.text.trim(),
        'checklist': [for (final step in steps) step.text.trim()],
        'required_job_role': _requiredJobRole.trim().isEmpty
            ? null
            : _requiredJobRole.trim(),
        'duration_minutes': int.parse(_durationController.text.trim()),
        'patrol_checkpoints': isPatrolCategory && _enablePatrolRoute
            ? [for (final cp in _checkpoints) cp.toTemplateJson()]
            : const [],
        if (isToiletCleaning) ...{
          'cleaning_space_types': const ['toilet'],
          'cleaning_certification': cert.isEmpty ? null : cert,
          'cleaning_equipment': equip.isEmpty ? null : equip,
        } else if (_spaces.isNotEmpty ||
            widget.template?['cleaning_space_types'] != null) ...{
          'cleaning_space_types': _spaces.toList(),
          'cleaning_certification': cert.isEmpty ? null : cert,
          'cleaning_equipment': equip.isEmpty ? null : equip,
        },
      }, id: widget.template?['id'] as String?);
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
    final names = _catalog.keys.toList()..sort();
    final category = _category ?? '';
    final steps = _stepsFor(_category);
    final isToiletCleaning = category.trim().toLowerCase() == 'toilet cleaning';
    final showCleaningSection =
        !isToiletCleaning &&
        (category.toLowerCase().contains('clean') || _spaces.isNotEmpty);
    final showPatrolSection = category.toLowerCase().contains('patrol');

    return Dialog(
      backgroundColor: ModernAdminPalette.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680, maxHeight: 820),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 22, 16, 16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: ModernAdminPalette.indigoSoft,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(
                        color: ModernAdminPalette.indigoBorder,
                      ),
                    ),
                    child: Icon(
                      _isEdit
                          ? Icons.edit_note_rounded
                          : Icons.add_task_rounded,
                      color: ModernAdminPalette.indigo,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _isEdit
                              ? 'Edit Task Template'
                              : 'Create Task Template',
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
                              ? 'Update checklist steps, scheduling frequency, and requirements.'
                              : 'Define a reusable checklist and scheduling profile for campus work.',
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
            ),
            const Divider(height: 1, color: ModernAdminPalette.border),

            // Form Body
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Title
                      TextFormField(
                        controller: _titleController,
                        enabled: !_busy,
                        maxLength: 120,
                        decoration: _templateFieldDecoration(
                          'Title',
                          hint: 'e.g. Air-conditioner Service, Toilet Cleaning',
                          icon: Icons.title_rounded,
                        ).copyWith(counterText: ''),
                        validator: (value) => (value ?? '').trim().isEmpty
                            ? 'Title is required.'
                            : null,
                      ),
                      const SizedBox(height: 14),

                      // Category + Add Category button
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              initialValue: names.contains(_category)
                                  ? _category
                                  : null,
                              decoration: _templateFieldDecoration(
                                'Category',
                                icon: Icons.label_outline_rounded,
                              ),
                              dropdownColor: ModernAdminPalette.surface,
                              borderRadius: BorderRadius.circular(12),
                              items: [
                                for (final name in names)
                                  DropdownMenuItem(
                                    value: name,
                                    child: Text(
                                      name,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: ModernAdminPalette.ink,
                                      ),
                                    ),
                                  ),
                              ],
                              validator: (value) => (value ?? '').trim().isEmpty
                                  ? 'Choose a category.'
                                  : null,
                              onChanged: _busy
                                  ? null
                                  : (value) =>
                                        setState(() => _category = value),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Tooltip(
                            message: 'Create category',
                            child: SizedBox(
                              height: 50,
                              child: FilledButton.tonalIcon(
                                style: FilledButton.styleFrom(
                                  backgroundColor:
                                      ModernAdminPalette.indigoSoft,
                                  foregroundColor:
                                      ModernAdminPalette.indigoDark,
                                  side: const BorderSide(
                                    color: ModernAdminPalette.indigoBorder,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                onPressed: _busy
                                    ? null
                                    : () async {
                                        final created = await _createCategory(
                                          context,
                                          widget.data,
                                        );
                                        if (created == null || !mounted) return;
                                        setState(() {
                                          _catalog[created.name] =
                                              created.checklist;
                                          _category = created.name;
                                        });
                                      },
                                icon: const Icon(Icons.add_rounded, size: 19),
                                label: const Text(
                                  'New',
                                  style: TextStyle(fontWeight: FontWeight.w700),
                                ),
                              ),
                            ),
                          ),
                          if ((_category ?? '').trim().isNotEmpty) ...[
                            const SizedBox(width: 8),
                            Tooltip(
                              message: 'Edit category',
                              child: SizedBox(
                                height: 50,
                                width: 46,
                                child: OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor:
                                        ModernAdminPalette.indigoDark,
                                    backgroundColor:
                                        ModernAdminPalette.indigoSoft,
                                    side: const BorderSide(
                                      color: ModernAdminPalette.indigoBorder,
                                    ),
                                    padding: EdgeInsets.zero,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                  onPressed: _busy
                                      ? null
                                      : () async {
                                          final current = _category!;
                                          final updated = await _editCategory(
                                            context,
                                            widget.data,
                                            name: current,
                                            checklist:
                                                _catalog[current] ?? const [],
                                          );
                                          if (updated == null || !mounted) {
                                            return;
                                          }
                                          setState(() {
                                            if (updated.name != current) {
                                              _catalog.remove(current);
                                              _drafts.remove(current);
                                            }
                                            _catalog[updated.name] =
                                                updated.checklist;
                                            _drafts[updated.name] = [
                                              for (final item
                                                  in updated.checklist)
                                                AdminChecklistStep(item),
                                            ];
                                            _category = updated.name;
                                          });
                                        },
                                  child: const Icon(
                                    Icons.edit_outlined,
                                    size: 18,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Tooltip(
                              message: 'Remove category',
                              child: SizedBox(
                                height: 50,
                                width: 46,
                                child: OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor:
                                        ModernAdminPalette.roseDark,
                                    backgroundColor:
                                        ModernAdminPalette.roseSoft,
                                    side: const BorderSide(
                                      color: ModernAdminPalette.roseBorder,
                                    ),
                                    padding: EdgeInsets.zero,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                  onPressed: _busy
                                      ? null
                                      : () async {
                                          final current = _category!;
                                          final removed = await _deleteCategory(
                                            context,
                                            widget.data,
                                            name: current,
                                          );
                                          if (removed != true || !mounted) {
                                            return;
                                          }
                                          setState(() {
                                            _catalog.remove(current);
                                            _drafts.remove(current);
                                            _category = null;
                                          });
                                        },
                                  child: const Icon(
                                    Icons.delete_outline_rounded,
                                    size: 18,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 14),

                      // Schedule type + Work time
                      LayoutBuilder(
                        builder: (_, constraints) {
                          final wide = constraints.maxWidth >= 460;
                          final freqField = DropdownButtonFormField<String>(
                            initialValue: _scheduleFrequency,
                            decoration: _templateFieldDecoration(
                              'Schedule type',
                              icon: Icons.repeat_rounded,
                            ),
                            dropdownColor: ModernAdminPalette.surface,
                            borderRadius: BorderRadius.circular(12),
                            items: [
                              for (final entry
                                  in taskScheduleFrequencies.entries)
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
                            validator: (value) => (value ?? '').trim().isEmpty
                                ? 'Choose a schedule type.'
                                : null,
                            onChanged: _busy
                                ? null
                                : (value) =>
                                      setState(() => _scheduleFrequency = value),
                          );
                          final durationField = TextFormField(
                            controller: _durationController,
                            enabled: !_busy,
                            keyboardType: TextInputType.number,
                            decoration: _templateFieldDecoration(
                              'Work time (minutes)',
                              hint: 'e.g. 30',
                              icon: Icons.schedule_rounded,
                            ),
                            validator: (value) {
                              final raw = (value ?? '').trim();
                              if (raw.isEmpty) {
                                return 'Enter work time in minutes.';
                              }
                              final parsed = int.tryParse(raw);
                              if (parsed == null ||
                                  parsed < 1 ||
                                  parsed > 720) {
                                return 'Enter a number from 1 to 720.';
                              }
                              return null;
                            },
                          );
                          if (!wide) {
                            return Column(
                              children: [
                                freqField,
                                const SizedBox(height: 14),
                                durationField,
                              ],
                            );
                          }
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: freqField),
                              const SizedBox(width: 12),
                              Expanded(child: durationField),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 14),

                      // Required job role
                      DropdownButtonFormField<String>(
                        initialValue: _roleOptions.containsKey(_requiredJobRole)
                            ? _requiredJobRole
                            : '',
                        decoration: _templateFieldDecoration(
                          'Required job role',
                          icon: Icons.badge_outlined,
                        ),
                        dropdownColor: ModernAdminPalette.surface,
                        borderRadius: BorderRadius.circular(12),
                        items: [
                          for (final entry in _roleOptions.entries)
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
                            : (value) => setState(
                                () => _requiredJobRole = value ?? '',
                              ),
                      ),

                      // Cleaning Space Types Section
                      if (showCleaningSection) ...[
                        const SizedBox(height: 16),
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: ModernAdminPalette.canvas,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: ModernAdminPalette.border,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Row(
                                children: [
                                  Icon(
                                    Icons.cleaning_services_outlined,
                                    size: 17,
                                    color: ModernAdminPalette.indigo,
                                  ),
                                  SizedBox(width: 8),
                                  Text(
                                    'CLEANING SPACE TYPES',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.7,
                                      color: ModernAdminPalette.inkMuted,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  for (final entry
                                      in cleaningSpaceTypes.entries)
                                    InkWell(
                                      borderRadius: BorderRadius.circular(9),
                                      onTap: _busy
                                          ? null
                                          : () => setState(() {
                                              if (_spaces.contains(entry.key)) {
                                                _spaces.remove(entry.key);
                                              } else {
                                                _spaces.add(entry.key);
                                              }
                                            }),
                                      child: AnimatedContainer(
                                        duration: const Duration(
                                          milliseconds: 130,
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 8,
                                        ),
                                        decoration: BoxDecoration(
                                          color: _spaces.contains(entry.key)
                                              ? ModernAdminPalette.indigo
                                              : ModernAdminPalette.surface,
                                          borderRadius: BorderRadius.circular(
                                            9,
                                          ),
                                          border: Border.all(
                                            color: _spaces.contains(entry.key)
                                                ? ModernAdminPalette.indigo
                                                : ModernAdminPalette.border,
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            if (_spaces.contains(entry.key)) ...[
                                              const Icon(
                                                Icons.check_rounded,
                                                size: 15,
                                                color: Colors.white,
                                              ),
                                              const SizedBox(width: 5),
                                            ],
                                            Text(
                                              entry.value,
                                              style: TextStyle(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w700,
                                                color:
                                                    _spaces.contains(entry.key)
                                                    ? Colors.white
                                                    : ModernAdminPalette
                                                          .inkSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              if (_spaces.isNotEmpty) ...[
                                const SizedBox(height: 14),
                                TextFormField(
                                  controller: _certificationController,
                                  enabled: !_busy,
                                  maxLength: 120,
                                  decoration: _templateFieldDecoration(
                                    'Required certification (optional)',
                                    icon: Icons.verified_outlined,
                                  ).copyWith(counterText: ''),
                                ),
                                const SizedBox(height: 12),
                                TextFormField(
                                  controller: _equipmentController,
                                  enabled: !_busy,
                                  maxLength: 120,
                                  decoration: _templateFieldDecoration(
                                    'Shared equipment name (optional)',
                                    icon: Icons.build_outlined,
                                  ).copyWith(counterText: ''),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],

                      const SizedBox(height: 16),
                      AdminChecklistEditor(
                        title: 'Checklist',
                        steps: steps,
                        refresh: () => setState(() {}),
                        canAdd: category.isNotEmpty,
                      ),
                      const SizedBox(height: 16),

                      // Patrol Route Toggle Card (only for Security Patrol category)
                      if (showPatrolSection) ...[
                        InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: _busy
                              ? null
                              : () => setState(() {
                                  _enablePatrolRoute = !_enablePatrolRoute;
                                  if (_enablePatrolRoute &&
                                      _checkpoints.isEmpty) {
                                    _checkpoints =
                                        linkPatrolCheckpointsToFacilities(
                                          defaultTarumtPatrolCheckpoints(),
                                          _patrolFacilities,
                                        );
                                  }
                                }),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 140),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 15,
                              vertical: 13,
                            ),
                            decoration: BoxDecoration(
                              color: _enablePatrolRoute
                                  ? ModernAdminPalette.indigoSoft
                                  : ModernAdminPalette.canvas,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: _enablePatrolRoute
                                    ? ModernAdminPalette.indigoBorder
                                    : ModernAdminPalette.border,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.map_outlined,
                                  size: 21,
                                  color: _enablePatrolRoute
                                      ? ModernAdminPalette.indigo
                                      : ModernAdminPalette.inkMuted,
                                ),
                                const SizedBox(width: 12),
                                const Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Patrol route with checkpoints (TAR UMT Map)',
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                          color: ModernAdminPalette.ink,
                                        ),
                                      ),
                                      SizedBox(height: 2),
                                      Text(
                                        'Define ordered QR checkpoints on the TAR UMT map and replay guard routes in Task Approval.',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: ModernAdminPalette.inkMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Switch(
                                  value: _enablePatrolRoute,
                                  activeTrackColor: ModernAdminPalette.indigo,
                                  onChanged: _busy
                                      ? null
                                      : (value) => setState(() {
                                          _enablePatrolRoute = value;
                                          if (value && _checkpoints.isEmpty) {
                                            _checkpoints =
                                                linkPatrolCheckpointsToFacilities(
                                                  defaultTarumtPatrolCheckpoints(),
                                                  _patrolFacilities,
                                                );
                                          }
                                        }),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (_enablePatrolRoute) ...[
                          const SizedBox(height: 12),
                          PatrolCheckpointEditor(
                            checkpoints: _checkpoints,
                            facilities: _patrolFacilities,
                            onChanged: (next) =>
                                setState(() => _checkpoints = next),
                          ),
                        ],
                        const SizedBox(height: 16),
                      ],

                      // Note
                      TextFormField(
                        controller: _instructionsController,
                        enabled: !_busy,
                        minLines: 3,
                        maxLines: 5,
                        maxLength: 4000,
                        decoration: _templateFieldDecoration(
                          'Note',
                          hint: 'Safety reminders, special instructions, or handoff notes…',
                          icon: Icons.notes_rounded,
                        ).copyWith(counterText: ''),
                        validator: (value) => (value ?? '').trim().isEmpty
                            ? 'Note is required.'
                            : null,
                      ),

                      if (_error case final msg?) ...[
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: ModernAdminPalette.roseSoft,
                            borderRadius: BorderRadius.circular(11),
                            border: Border.all(
                              color: ModernAdminPalette.roseBorder,
                            ),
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
                    ],
                  ),
                ),
              ),
            ),

            const Divider(height: 1, color: ModernAdminPalette.border),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              child: Row(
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
                        horizontal: 22,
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
                            _isEdit ? Icons.check_rounded : Icons.add_rounded,
                            size: 18,
                          ),
                    label: Text(
                      _busy
                          ? 'Saving…'
                          : _isEdit
                          ? 'Save changes'
                          : 'Create Task Template',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<({String name, List<String> checklist})?> _createCategory(
  BuildContext context,
  AdminData data,
) => showDialog<({String name, List<String> checklist})>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _CreateCategoryDialog(data: data),
);

Future<({String name, List<String> checklist})?> _editCategory(
  BuildContext context,
  AdminData data, {
  required String name,
  required List<String> checklist,
}) => showDialog<({String name, List<String> checklist})>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _CreateCategoryDialog(
    data: data,
    initialName: name,
    initialChecklist: checklist,
  ),
);

Future<bool?> _deleteCategory(
  BuildContext context,
  AdminData data, {
  required String name,
}) => showDialog<bool>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _DeleteCategoryDialog(data: data, categoryName: name),
);

class _CreateCategoryDialog extends StatefulWidget {
  const _CreateCategoryDialog({
    required this.data,
    this.initialName,
    this.initialChecklist = const [],
  });

  final AdminData data;
  final String? initialName;
  final List<String> initialChecklist;

  @override
  State<_CreateCategoryDialog> createState() => _CreateCategoryDialogState();
}

class _CreateCategoryDialogState extends State<_CreateCategoryDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _nameController = TextEditingController(
    text: widget.initialName ?? '',
  );
  late final _steps = <AdminChecklistStep>[
    for (final item in widget.initialChecklist) AdminChecklistStep(item),
  ];
  bool _busy = false;
  String? _error;

  bool get _isEdit => (widget.initialName ?? '').isNotEmpty;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final name = _nameController.text.trim();
      final checklist = [for (final step in _steps) step.text.trim()];
      if (_isEdit) {
        await widget.data.updateTaskCategory(
          widget.initialName!,
          name,
          checklist,
        );
      } else {
        await widget.data.createTaskCategory(name, checklist);
      }
      if (mounted) Navigator.pop(context, (name: name, checklist: checklist));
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
      constraints: const BoxConstraints(maxWidth: 520, maxHeight: 700),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _formKey,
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
                      color: ModernAdminPalette.indigoSoft,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(
                        color: ModernAdminPalette.indigoBorder,
                      ),
                    ),
                    child: const Icon(
                      Icons.create_new_folder_outlined,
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
                          _isEdit ? 'Edit category' : 'Create category',
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                            color: ModernAdminPalette.ink,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _isEdit
                              ? 'Update the category name and its default checklist.'
                              : 'Add a reusable task category and optional default checklist.',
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
                    onPressed: _busy ? null : () => Navigator.pop(context),
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: ModernAdminPalette.inkMuted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              TextFormField(
                controller: _nameController,
                enabled: !_busy,
                maxLength: 120,
                decoration: _templateFieldDecoration(
                  'Category name',
                  hint: 'e.g. Plumbing, Electrical Inspection',
                  icon: Icons.label_outline_rounded,
                ).copyWith(counterText: ''),
                validator: (value) => (value ?? '').trim().isEmpty
                    ? 'Category name is required.'
                    : null,
              ),
              const SizedBox(height: 16),
              AdminChecklistEditor(
                title: 'Default checklist',
                steps: _steps,
                refresh: () => setState(() {}),
              ),
              if (_error case final msg?) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.roseSoft,
                    borderRadius: BorderRadius.circular(11),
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
                    onPressed: _busy ? null : () => Navigator.pop(context),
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
                            _isEdit ? Icons.check_rounded : Icons.add_rounded,
                            size: 18,
                          ),
                    label: Text(
                      _busy
                          ? (_isEdit ? 'Saving…' : 'Creating…')
                          : (_isEdit ? 'Save category' : 'Create category'),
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

class _DeleteCategoryDialog extends StatefulWidget {
  const _DeleteCategoryDialog({
    required this.data,
    required this.categoryName,
  });

  final AdminData data;
  final String categoryName;

  @override
  State<_DeleteCategoryDialog> createState() => _DeleteCategoryDialogState();
}

class _DeleteCategoryDialogState extends State<_DeleteCategoryDialog> {
  bool _busy = false;
  String? _error;

  Future<void> _confirm() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.data.deleteTaskCategory(widget.categoryName);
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
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.roseSoft,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: ModernAdminPalette.roseBorder),
                  ),
                  child: const Icon(
                    Icons.delete_outline_rounded,
                    color: ModernAdminPalette.rose,
                    size: 21,
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'Remove category?',
                    style: TextStyle(
                      fontSize: 17.5,
                      fontWeight: FontWeight.w800,
                      color: ModernAdminPalette.ink,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              'Remove "${widget.categoryName}" from task categories? Categories used by active templates cannot be removed.',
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
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: ModernAdminPalette.roseSoft,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: ModernAdminPalette.roseBorder),
                ),
                child: Text(
                  msg,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: ModernAdminPalette.roseDark,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: ModernAdminPalette.inkMuted,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 11,
                    ),
                  ),
                  onPressed: _busy ? null : () => Navigator.pop(context, false),
                  child: const Text(
                    'Cancel',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: ModernAdminPalette.rose,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 11,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: _busy ? null : _confirm,
                  icon: _busy
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.delete_outline_rounded, size: 17),
                  label: Text(
                    _busy ? 'Removing…' : 'Remove',
                    style: const TextStyle(fontWeight: FontWeight.w700),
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

class AdminChecklistStep {
  AdminChecklistStep([this.text = '']);

  String text;
}

class AdminChecklistEditor extends StatelessWidget {
  const AdminChecklistEditor({
    super.key,
    required this.title,
    required this.steps,
    required this.refresh,
    this.canAdd = true,
  });

  final String title;
  final List<AdminChecklistStep> steps;
  final VoidCallback refresh;
  final bool canAdd;

  @override
  Widget build(BuildContext context) => Container(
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
          color: ModernAdminPalette.canvas,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              const Icon(
                Icons.fact_check_outlined,
                size: 16,
                color: ModernAdminPalette.indigo,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title.toUpperCase(),
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.7,
                    color: ModernAdminPalette.inkMuted,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: ModernAdminPalette.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: ModernAdminPalette.border),
                ),
                child: Text(
                  '${steps.length} ${steps.length == 1 ? 'task' : 'tasks'}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: ModernAdminPalette.inkMuted,
                  ),
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: ModernAdminPalette.border),
        Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (steps.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    canAdd
                        ? 'No tasks added yet. Click "Add task" below to create checklist steps.'
                        : 'Choose a category above to load its default tasks.',
                    style: const TextStyle(
                      fontSize: 13,
                      color: ModernAdminPalette.inkMuted,
                    ),
                  ),
                ),
              for (final (index, step) in steps.indexed)
                Padding(
                  key: ObjectKey(step),
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 28,
                        height: 44,
                        alignment: Alignment.center,
                        child: Container(
                          width: 24,
                          height: 24,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: ModernAdminPalette.indigoSoft,
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Text(
                            '${index + 1}',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: ModernAdminPalette.indigoDark,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextFormField(
                          initialValue: step.text,
                          minLines: 1,
                          maxLines: 3,
                          decoration: _templateFieldDecoration(
                            'Task ${index + 1}',
                          ).copyWith(isDense: true),
                          onChanged: (value) => step.text = value,
                          validator: (value) => (value ?? '').trim().isEmpty
                              ? 'Enter a task or remove it.'
                              : null,
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: 'Remove task ${index + 1}',
                        onPressed: () {
                          steps.removeAt(index);
                          refresh();
                        },
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          size: 19,
                          color: ModernAdminPalette.rose,
                        ),
                      ),
                    ],
                  ),
                ),
              if (canAdd)
                FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    backgroundColor: ModernAdminPalette.indigoSoft,
                    foregroundColor: ModernAdminPalette.indigoDark,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: () {
                    steps.add(AdminChecklistStep());
                    refresh();
                  },
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text(
                    'Add task',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}
