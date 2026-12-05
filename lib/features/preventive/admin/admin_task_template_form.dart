import 'package:flutter/material.dart';

import 'admin_data.dart';
import 'admin_widgets.dart';

const cleaningSpaceTypes = {
  'room': 'Room',
  'toilet': 'Toilet',
  'corridor': 'Corridor',
  'stairs': 'Stairs',
  'lecture_hall': 'Lecture hall',
};

Future<void> showTaskTemplateDetails(
  BuildContext context,
  AdminRow template, {
  required String category,
}) {
  final text = Theme.of(context).textTheme;
  final note = fieldText(template, 'instructions');
  final details = [
    (Icons.label_outline, 'Category', category),
    (Icons.schedule, 'Work time', '${template['duration_minutes']} min'),
    (
      Icons.badge_outlined,
      'Required job role',
      optionalField(template, 'required_job_role') ?? 'Any job role',
    ),
  ];
  return adminDetails(context, template['title'] as String, [
    const SizedBox(height: 4),
    AdminPanel('Task details', [
      Wrap(
        spacing: 24,
        runSpacing: 16,
        children: [
          for (final (icon, label, value) in details)
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 250),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, size: 18),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(label, style: text.labelMedium),
                        const SizedBox(height: 4),
                        Text(value, style: text.bodyMedium),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    ]),
    const SizedBox(height: 16),
    AdminTaskChecklist(
      items: (template['checklist'] as List? ?? const []).cast<String>(),
    ),
    if (note.isNotEmpty) ...[
      const SizedBox(height: 16),
      AdminPanel('Note', [
        Text(note, style: text.bodyMedium?.copyWith(height: 1.45)),
      ]),
    ],
  ], catalogStyle: true);
}

class AdminTaskChecklist extends StatelessWidget {
  const AdminTaskChecklist({super.key, required this.items});

  final List<String> items;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return AdminPanel('Checklist', [
      if (items.isEmpty) const Text('No tasks added yet.'),
      for (final (index, task) in items.indexed) ...[
        if (index > 0) const Divider(height: 20),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              label: 'Task ${index + 1}',
              excludeSemantics: true,
              child: CircleAvatar(
                radius: 14,
                backgroundColor: const Color(0xFFF1F3F6),
                foregroundColor: Colors.black,
                child: Text('${index + 1}', style: text.labelMedium),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Text(
                  task,
                  style: text.bodyMedium?.copyWith(height: 1.45),
                ),
              ),
            ),
          ],
        ),
      ],
    ]);
  }
}

Future<bool> showTaskTemplateForm(
  BuildContext context, {
  required AdminData data,
  required Map<String, List<String>> categories,
  required List<String> workerRoles,
  AdminRow? template,
  String? existingCategory,
}) {
  final catalog = Map.of(categories);
  final drafts = <String, List<AdminChecklistStep>>{};
  final spaces = (template?['cleaning_space_types'] as List? ?? [])
      .cast<String>()
      .toSet();
  if (existingCategory != null) {
    catalog.putIfAbsent(existingCategory, () => const []);
    drafts[existingCategory] = [
      for (final text in (template?['checklist'] as List? ?? const []))
        AdminChecklistStep(text as String),
    ];
  }

  final roleOptions = {
    '': 'Any job role',
    for (final role in workerRoles) role: role,
  };
  if (template?['required_job_role'] case final String savedRole) {
    roleOptions.putIfAbsent(
      savedRole,
      () => '$savedRole (previously selected)',
    );
  }

  return adminForm(
    context,
    template == null ? 'Create task checklist' : 'Edit task checklist',
    {
      'title': template?['title'],
      'category': existingCategory,
      'duration_minutes': template?['duration_minutes'],
      'required_job_role': template?['required_job_role'] ?? '',
      'instructions': template?['instructions'],
      'cleaning_certification': template?['cleaning_certification'],
      'cleaning_equipment': template?['cleaning_equipment'],
    },
    (values, refresh) {
      final category = fieldText(values, 'category');
      final names = catalog.keys.toList()..sort();
      final steps = drafts.putIfAbsent(
        category,
        () => [
          for (final item in catalog[category] ?? const [])
            AdminChecklistStep(item),
        ],
      );
      return [
        const SizedBox(height: 12),
        adminText(values, 'title', 'Title', required: true, max: 120),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: adminSelect(
                values,
                'category',
                'Category',
                {for (final name in names) name: name},
                refresh,
                required: true,
              ),
            ),
            const SizedBox(width: 8),
            IconButton.outlined(
              tooltip: 'Create category',
              style: IconButton.styleFrom(
                foregroundColor: Colors.black,
                backgroundColor: Colors.white,
                minimumSize: const Size(48, 48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () async {
                final created = await _createCategory(context, data);
                if (created == null || !context.mounted) return;
                catalog[created.name] = created.checklist;
                values['category'] = created.name;
                refresh();
              },
              icon: const Icon(Icons.add),
            ),
          ],
        ),
        adminText(
          values,
          'duration_minutes',
          'Work time (minutes)',
          required: true,
          minimumNumber: 1,
          maximumNumber: 720,
        ),
        adminSelect(
          values,
          'required_job_role',
          'Required job role',
          roleOptions,
          refresh,
        ),
        if (category.toLowerCase().contains('clean') || spaces.isNotEmpty) ...[
          const SizedBox(height: 12),
          const Text('Cleaning space types'),
          Wrap(
            spacing: 8,
            children: [
              for (final entry in cleaningSpaceTypes.entries)
                FilterChip(
                  label: Text(entry.value),
                  selected: spaces.contains(entry.key),
                  onSelected: (selected) {
                    if (selected) {
                      spaces.add(entry.key);
                    } else {
                      spaces.remove(entry.key);
                    }
                    refresh();
                  },
                ),
            ],
          ),
          if (spaces.isNotEmpty) ...[
            adminText(
              values,
              'cleaning_certification',
              'Required certification (optional)',
              max: 120,
            ),
            adminText(
              values,
              'cleaning_equipment',
              'Shared equipment name (optional)',
              max: 120,
            ),
          ],
        ],
        AdminChecklistEditor(
          title: 'Checklist',
          steps: steps,
          refresh: refresh,
          canAdd: category.isNotEmpty,
        ),
        const SizedBox(height: 16),
        adminText(
          values,
          'instructions',
          'Note',
          required: true,
          max: 4000,
          lines: 3,
        ),
      ];
    },
    (values) async {
      final category = fieldText(values, 'category');
      await data.saveTaskTemplate({
        'title': fieldText(values, 'title'),
        'category': category,
        'instructions': fieldText(values, 'instructions'),
        'checklist': [for (final step in drafts[category]!) step.text.trim()],
        'required_job_role': optionalField(values, 'required_job_role'),
        'duration_minutes': int.parse(fieldText(values, 'duration_minutes')),
        if (spaces.isNotEmpty || template?['cleaning_space_types'] != null) ...{
          'cleaning_space_types': spaces.toList(),
          'cleaning_certification': optionalField(
            values,
            'cleaning_certification',
          ),
          'cleaning_equipment': optionalField(values, 'cleaning_equipment'),
        },
      }, id: template?['id'] as String?);
    },
    action: template == null ? 'Create task checklist' : 'Save changes',
    dialogTheme: adminCatalogDialogTheme(context),
    useCommandButton: true,
  );
}

Future<({String name, List<String> checklist})?> _createCategory(
  BuildContext context,
  AdminData data,
) async {
  final steps = <AdminChecklistStep>[];
  ({String name, List<String> checklist})? created;
  final saved = await adminForm(
    context,
    'Create category',
    {},
    (values, refresh) => [
      const SizedBox(height: 12),
      adminText(values, 'name', 'Category name', required: true, max: 120),
      AdminChecklistEditor(
        title: 'Default checklist',
        steps: steps,
        refresh: refresh,
      ),
    ],
    (values) async {
      final name = fieldText(values, 'name');
      final checklist = [for (final step in steps) step.text.trim()];
      await data.createTaskCategory(name, checklist);
      created = (name: name, checklist: checklist);
    },
    action: 'Create category',
    dialogTheme: adminCatalogDialogTheme(context),
  );
  return saved ? created : null;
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
  Widget build(BuildContext context) => Card(
    color: Colors.white,
    margin: EdgeInsets.zero,
    elevation: 3,
    shadowColor: const Color(0x52172940),
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ColoredBox(
          color: Colors.black,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Text(
              title,
              style: Theme.of(context).textTheme.titleSmall
                  ?.copyWith(color: Colors.white),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (steps.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(4),
                  child: Text(
                    canAdd
                        ? 'No tasks added yet.'
                        : 'Choose a category to load its default tasks.',
                  ),
                ),
              for (final (index, step) in steps.indexed)
                Padding(
                  key: ObjectKey(step),
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextFormField(
                          initialValue: step.text,
                          minLines: 1,
                          maxLines: 3,
                          decoration: InputDecoration(
                            labelText: 'Task ${index + 1}',
                            prefixIcon: const Icon(
                              Icons.check_box_outline_blank,
                            ),
                            fillColor: const Color(0xFFF5F7FA),
                            isDense: true,
                          ),
                          onChanged: (value) => step.text = value,
                          validator: (value) => (value ?? '').trim().isEmpty
                              ? 'Enter a task or remove it.'
                              : null,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Remove task ${index + 1}',
                        onPressed: () {
                          steps.removeAt(index);
                          refresh();
                        },
                        icon: const Icon(Icons.remove_circle_outline),
                      ),
                    ],
                  ),
                ),
              if (canAdd)
                TextButton.icon(
                  onPressed: () {
                    steps.add(AdminChecklistStep());
                    refresh();
                  },
                  icon: const Icon(Icons.add),
                  label: const Text('Add task'),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}
