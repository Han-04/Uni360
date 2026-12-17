import 'package:flutter/material.dart';

import '../../../core/widgets/curved_back_button.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/account/presentation/profile_avatar.dart';
import 'admin_data.dart';
import 'admin_location_picker.dart' show ModernAdminPalette;
import 'pointer_hover_fill.dart';

export 'admin_filter_menu.dart';

const _tableCardElevation = 5.0;
const _tableCardShadow = Color(0x52172940);
const adminEmptyTasksAsset = 'assets/tasks/empty-tasks.png';
const _deactivateAsset = 'assets/tasks/deactivate.png';

class AdminHeading extends StatelessWidget {
  const AdminHeading(
    this.title, {
    super.key,
    this.subtitle,
    this.actions = const [],
  });
  final String title;
  final String? subtitle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 24,
      runSpacing: 12,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: Theme.of(context).textTheme.headlineMedium
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            if (subtitle case final text?)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  text,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
        if (actions.isNotEmpty)
          Wrap(spacing: 8, runSpacing: 8, children: actions),
      ],
    ),
  );
}

class AdminLoad<T> extends StatelessWidget {
  const AdminLoad(this.future, this.builder, {super.key, required this.retry});

  final Future<T> future;
  final Widget Function(T) builder;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
    future: future,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const LinearProgressIndicator();
      }
      if (snapshot.hasError) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              adminError(snapshot.error!),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            TextButton(onPressed: retry, child: const Text('Retry')),
          ],
        );
      }
      return builder(snapshot.data as T);
    },
  );
}

class AdminTable extends StatelessWidget {
  const AdminTable(
    this.headers,
    this.rows, {
    super.key,
    required this.empty,
    this.framed = true,
    this.darkHeading = false,
    this.emptyIllustration,
    this.onRowTap,
    this.maxRowHeight = 78,
  });
  final List<String> headers;
  final List<List<Widget>> rows;
  final String empty;
  final bool framed;
  final bool darkHeading;
  final String? emptyIllustration;
  final ValueChanged<int>? onRowTap;
  final double maxRowHeight;

  @override
  Widget build(BuildContext context) {
    final illustration = rows.isEmpty ? emptyIllustration : null;
    final table = LayoutBuilder(
      builder: (context, size) {
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: size.maxWidth),
            child: DataTable(
              showCheckboxColumn: false,
              headingRowColor: darkHeading
                  ? const WidgetStatePropertyAll(Colors.black)
                  : DataTableTheme.of(context).headingRowColor ??
                        const WidgetStatePropertyAll(AppColors.background),
              headingTextStyle: darkHeading
                  ? Theme.of(context).textTheme.titleSmall
                        ?.copyWith(color: Colors.white)
                  : null,
              dataRowMinHeight: 56,
              dataRowMaxHeight: maxRowHeight,
              columns: [
                for (final name in headers) DataColumn(label: Text(name)),
              ],
              rows: [
                if (rows.isEmpty && illustration == null)
                  DataRow(
                    cells: [
                      DataCell(Text(empty)),
                      for (var i = 1; i < headers.length; i++) DataCell.empty,
                    ],
                  )
                else
                  for (final (index, row) in rows.indexed)
                    DataRow.byIndex(
                      index: index,
                      onSelectChanged: onRowTap == null
                          ? null
                          : (_) => onRowTap!(index),
                      cells: row.map(DataCell.new).toList(),
                    ),
              ],
            ),
          ),
        );
      },
    );
    final content = illustration == null
        ? table
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              table,
              AdminIllustratedEmptyState(empty, asset: illustration),
            ],
          );
    return framed
        ? Card(
            color: Colors.white,
            margin: const EdgeInsets.symmetric(vertical: 8),
            elevation: darkHeading ? _tableCardElevation : null,
            shadowColor: darkHeading ? _tableCardShadow : null,
            clipBehavior: Clip.antiAlias,
            child: content,
          )
        : content;
  }
}

class AdminPanel extends StatelessWidget {
  const AdminPanel(this.title, this.fields, {super.key});

  final String title;
  final List<Widget> fields;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    color: Colors.white,
    surfaceTintColor: Colors.transparent,
    shadowColor: const Color(0x40182942),
    elevation: 4,
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ColoredBox(
          color: Colors.black,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            child: Text(
              title,
              style: Theme.of(context).textTheme.titleSmall
                  ?.copyWith(color: Colors.white),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: fields,
          ),
        ),
      ],
    ),
  );
}

class AdminSectionCard extends StatelessWidget {
  const AdminSectionCard(
    this.title, {
    super.key,
    this.subtitle,
    this.actions = const [],
    required this.child,
  });

  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AdminHeading(title, subtitle: subtitle, actions: actions),
      Card(
        color: Colors.white,
        margin: EdgeInsets.zero,
        elevation: _tableCardElevation,
        shadowColor: _tableCardShadow,
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    ],
  );
}

class AdminIllustratedEmptyState extends StatelessWidget {
  const AdminIllustratedEmptyState(
    this.message, {
    super.key,
    required this.asset,
  });

  final String message;
  final String asset;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(24),
    child: Column(
      children: [
        Image.asset(
          asset,
          width: 160,
          height: 104,
          fit: BoxFit.contain,
          excludeFromSemantics: true,
        ),
        const SizedBox(height: 8),
        Text(message, style: Theme.of(context).textTheme.titleSmall),
      ],
    ),
  );
}

Widget adminCell(Object? value) => ConstrainedBox(
  constraints: const BoxConstraints(maxWidth: 300),
  child: Text(
    value == null || value == '' ? '—' : '$value',
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
  ),
);

Widget adminWorkerNameCell(AdminRow row) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    ExcludeSemantics(
      child: ProfileAvatar(
        name: row['full_name'] as String,
        dimension: 36,
        photoUrl: row['profile_photo_url'] as String?,
      ),
    ),
    const SizedBox(width: 12),
    Flexible(child: adminCell(row['full_name'])),
  ],
);

Widget adminActions(List<Widget> children) =>
    Wrap(spacing: 2, runSpacing: 2, children: children);

Widget adminCommandRow(List<Widget> children) =>
    Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: children);

Widget adminAction(String label, VoidCallback onTap) =>
    TextButton(onPressed: onTap, child: Text(label));

class AdminStatusBadge extends StatelessWidget {
  const AdminStatusBadge({
    super.key,
    required this.active,
    this.inactiveLabel = 'Inactive',
  });

  final bool active;
  final String inactiveLabel;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: active ? const Color(0xFFE0F3E8) : const Color(0xFFEDEFF3),
      borderRadius: BorderRadius.circular(24),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: Text(
        active ? 'Active' : inactiveLabel,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
          color: active ? const Color(0xFF17633B) : const Color(0xFF475569),
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );
}

class AdminScheduleTemplateSelector extends StatelessWidget {
  const AdminScheduleTemplateSelector({
    super.key,
    required this.templates,
    required this.selected,
    required this.busy,
    required this.reload,
    required this.onChanged,
  });

  final Future<List<AdminRow>> templates;
  final Set<String> selected;
  final bool busy;
  final VoidCallback reload;
  final ValueChanged<Set<String>> onChanged;

  @override
  Widget build(BuildContext context) => AdminLoad(templates, (rows) {
    if (rows.isEmpty) {
      return const Text(
        'No active templates are configured for this schedule.',
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Task templates', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final row in rows)
              FilterChip(
                label: Text(row['title'] as String),
                selected: selected.contains(row['id']),
                onSelected: busy
                    ? null
                    : (checked) {
                        final id = row['id'] as String;
                        final next = {...selected};
                        if (checked) {
                          next.add(id);
                        } else {
                          next.remove(id);
                        }
                        onChanged(next);
                      },
              ),
          ],
        ),
      ],
    );
  }, retry: reload);
}

class AdminCommandButton extends StatelessWidget {
  const AdminCommandButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.expand = false,
  });

  const AdminCommandButton.edit({super.key, required this.onPressed})
    : label = 'Edit',
      icon = Icons.edit_outlined,
      expand = false;

  const AdminCommandButton.deactivate({
    super.key,
    required this.onPressed,
    this.icon = Icons.block_outlined,
  }) : label = 'Deactivate',
       expand = false;

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool expand;

  static const _disabledForeground = Color(0xFF666666);
  static final _style =
      FilledButton.styleFrom(
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
        disabledBackgroundColor: const Color(0xFFF0F0F0),
        disabledForegroundColor: _disabledForeground,
        side: const BorderSide(color: Colors.black26),
        padding: EdgeInsets.zero,
      ).copyWith(
        overlayColor: const WidgetStateProperty<Color?>.fromMap({
          WidgetState.pressed: Colors.black12,
          WidgetState.focused: Colors.black12,
          WidgetState.any: Colors.transparent,
        }),
      );

  // Flutter's built-in pickers supply their own TextButton widgets.
  static final pickerStyle = _style.copyWith(
    minimumSize: const WidgetStatePropertyAll(Size(64, 36)),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    foregroundBuilder: (context, states, child) {
      if (child == null) return const SizedBox.shrink();
      Widget label(Color color) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: DefaultTextStyle.merge(
            style: TextStyle(color: color),
            child: child,
          ),
        ),
      );
      return states.contains(WidgetState.disabled)
          ? label(_disabledForeground)
          : PointerHoverFill(minHeight: 36, content: label);
    },
  );

  Widget _content(Color color) => Padding(
    padding: icon == null
        ? const EdgeInsets.symmetric(horizontal: 24, vertical: 8)
        : const EdgeInsetsDirectional.fromSTEB(16, 8, 24, 8),
    child: Center(
      widthFactor: 1,
      heightFactor: 1,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon case final symbol?) ...[
            Icon(symbol, color: color, size: 18),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Text(label, style: TextStyle(color: color)),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: onPressed,
    style: _style,
    clipBehavior: Clip.antiAlias,
    child: SizedBox(
      width: expand ? double.infinity : null,
      child: onPressed == null
          ? _content(_disabledForeground)
          : PointerHoverFill(minHeight: 52, content: _content),
    ),
  );
}

Widget adminBackAction(String label, VoidCallback onTap) => TextButton.icon(
  onPressed: onTap,
  icon: CurvedBackButton.icon,
  label: Text(label),
);

class AdminPager extends StatelessWidget {
  const AdminPager({
    super.key,
    required this.page,
    required this.next,
    required this.change,
  });
  final int page;
  final bool next;
  final ValueChanged<int> change;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Text('Page ${page + 1}'),
      TextButton(
        onPressed: page > 0 ? () => change(page - 1) : null,
        child: const Text('Previous'),
      ),
      TextButton(
        onPressed: next ? () => change(page + 1) : null,
        child: const Text('Next'),
      ),
    ],
  );
}

class AdminSearch extends StatefulWidget {
  const AdminSearch(this.label, this.onSearch, {super.key, this.initial = ''});
  final String label, initial;
  final ValueChanged<String> onSearch;

  @override
  State<AdminSearch> createState() => _AdminSearchState();
}

class _AdminSearchState extends State<AdminSearch> {
  late final controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      SizedBox(
        width: 310,
        child: TextField(
          controller: controller,
          decoration: InputDecoration(
            labelText: widget.label,
            prefixIcon: const Icon(Icons.search),
          ),
          onSubmitted: (value) => widget.onSearch(value.trim()),
        ),
      ),
      AdminCommandButton(
        label: 'Search',
        onPressed: () => widget.onSearch(controller.text.trim()),
      ),
    ],
  );
}

typedef AdminFormBody = List<Widget> Function(
  AdminRow values,
  VoidCallback refresh,
);

DialogThemeData adminCatalogDialogTheme(BuildContext context) =>
    DialogThemeData(
      backgroundColor: const Color(0xF7F5F7FA),
      surfaceTintColor: Colors.transparent,
      shadowColor: const Color(0x86182942),
      elevation: 26,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: const BorderSide(color: Colors.white70),
      ),
      titleTextStyle: Theme.of(context).textTheme.headlineSmall
          ?.copyWith(fontWeight: FontWeight.w800),
    );

Future<bool> adminForm(
  BuildContext context,
  String title,
  AdminRow initial,
  AdminFormBody fields,
  Future<void> Function(AdminRow values) save, {
  String action = 'Save changes',
  DialogThemeData? dialogTheme,
  bool useCommandButton = false,
  String? illustration,
  IconData? actionIcon,
}) async =>
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) {
        final form = _AdminForm(
          title,
          action,
          initial,
          fields,
          save,
          useCommandButton: useCommandButton,
          illustration: illustration,
          actionIcon: actionIcon,
        );
        return dialogTheme == null
            ? form
            : DialogTheme(data: dialogTheme, child: form);
      },
    ) ??
    false;

class _AdminForm extends StatefulWidget {
  const _AdminForm(
    this.title,
    this.action,
    this.initial,
    this.fields,
    this.save, {
    required this.useCommandButton,
    this.illustration,
    this.actionIcon,
  });
  final String title, action;
  final AdminRow initial;
  final AdminFormBody fields;
  final Future<void> Function(AdminRow) save;
  final bool useCommandButton;
  final String? illustration;
  final IconData? actionIcon;

  @override
  State<_AdminForm> createState() => _AdminFormState();
}

class _AdminFormState extends State<_AdminForm> {
  final _form = GlobalKey<FormState>();
  late final values = {...widget.initial};
  bool busy = false;
  String? error;

  Future<void> submit() async {
    if (busy || !_form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.save(values);
      if (mounted) Navigator.pop(context, true);
    } catch (failure) {
      if (mounted) {
        setState(() {
          busy = false;
          error = adminError(failure);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      title: switch (widget.illustration) {
        final asset? => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image.asset(
              asset,
              width: 100,
              height: 86,
              fit: BoxFit.contain,
              excludeFromSemantics: true,
            ),
            const SizedBox(height: 4),
            Text(widget.title, textAlign: TextAlign.center),
          ],
        ),
        null => Text(widget.title),
      },
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                IgnorePointer(
                  ignoring: busy,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: widget.fields(values, () {
                      if (mounted) setState(() {});
                    }),
                  ),
                ),
                if (busy) const LinearProgressIndicator(),
                if (error case final message?)
                  Text(
                    message,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        AdminCommandButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          label: 'Cancel',
        ),
        if (widget.useCommandButton)
          AdminCommandButton(
            label: widget.action,
            icon: widget.actionIcon,
            onPressed: busy ? null : submit,
          )
        else
          FilledButton(
            onPressed: busy ? null : submit,
            child: Text(widget.action),
          ),
      ],
    ),
  );
}

Widget adminText(
  AdminRow values,
  String key,
  String label, {
  bool required = false,
  bool secret = false,
  int? max,
  int min = 1,
  int lines = 1,
  int? minimumNumber,
  int? maximumNumber,
  VoidCallback? refresh,
}) => Padding(
  padding: const EdgeInsets.only(bottom: 12),
  child: TextFormField(
    key: ValueKey(key),
    initialValue: values[key]?.toString() ?? '',
    decoration: InputDecoration(labelText: label),
    maxLines: lines,
    obscureText: secret,
    keyboardType: minimumNumber != null ? TextInputType.number : null,
    onChanged: (value) {
      values[key] = value;
      refresh?.call();
    },
    validator: (value) {
      final text = secret ? value ?? '' : (value ?? '').trim();
      if (!required && text.isEmpty) return null;
      if (text.length < min) {
        return min == 1 ? 'Enter $label.' : 'Enter at least $min characters.';
      }
      if (max != null && text.length > max) {
        return 'Use at most $max characters.';
      }
      if (minimumNumber != null) {
        final number = int.tryParse(text);
        if (number == null ||
            number < minimumNumber ||
            number > maximumNumber!) {
          return 'Enter a whole number from $minimumNumber to $maximumNumber.';
        }
      }
      return null;
    },
  ),
);

Widget adminSelect(
  AdminRow values,
  String key,
  String label,
  Map<String, String> choices,
  VoidCallback refresh, {
  bool required = false,
}) => Padding(
  padding: const EdgeInsets.only(bottom: 12),
  child: DropdownButtonFormField<String>(
    key: ValueKey(key),
    initialValue: choices.containsKey(values[key])
        ? values[key] as String
        : null,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final item in choices.entries)
        DropdownMenuItem(
          value: item.key,
          child: Text(item.value, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: (value) {
      values[key] = value;
      refresh();
    },
    validator: (value) =>
        required && (value == null || value.isEmpty) ? 'Choose $label.' : null,
  ),
);

Widget adminCheck(
  AdminRow values,
  String key,
  String label,
  VoidCallback refresh,
) => CheckboxListTile(
  contentPadding: EdgeInsets.zero,
  controlAffinity: ListTileControlAffinity.leading,
  value: values[key] == true,
  title: Text(label),
  onChanged: (value) {
    values[key] = value;
    refresh();
  },
);

Future<DateTime?> pickAdminDate(
  BuildContext context,
  DateTime date, {
  DateTime? firstDate,
  DateTime? lastDate,
}) => showDialog<DateTime>(
  context: context,
  builder: (_) => _AdminDatePickerDialog(
    initialDate: date,
    firstDate: firstDate ?? DateTime.utc(1900),
    lastDate: lastDate ?? DateTime.utc(2200),
  ),
);

String fieldText(AdminRow values, String key) =>
    (values[key]?.toString() ?? '').trim();

String? optionalField(AdminRow values, String key) {
  final text = fieldText(values, key);
  return text.isEmpty ? null : text;
}

Future<bool> adminConfirm(
  BuildContext context,
  String title,
  String description,
  String action,
  Future<void> Function() save,
) => adminForm(
  context,
  title,
  {},
  (_, _) => [Text(description)],
  (_) => save(),
  action: action,
);

Future<bool> adminDeactivate(
  BuildContext context,
  String title,
  String description,
  Future<void> Function() save, {
  String action = 'Deactivate',
}) => adminForm(
  context,
  title,
  {},
  (_, _) => [Text(description, textAlign: TextAlign.center)],
  (_) => save(),
  action: action,
  dialogTheme: adminCatalogDialogTheme(context),
  useCommandButton: true,
  illustration: _deactivateAsset,
  actionIcon: Icons.block_outlined,
);

void adminMessage(BuildContext context, String message) {
  final wide = MediaQuery.sizeOf(context).width >= 820;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(message),
      behavior: SnackBarBehavior.floating,
      width: wide ? 420 : null,
    ),
  );
}

Future<void> adminDetails(
  BuildContext context,
  String title,
  List<Widget> body, {
  bool catalogStyle = false,
}) => showDialog<void>(
  context: context,
  builder: (context) {
    void close() => Navigator.pop(context);
    final dialog = AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: catalogStyle
                ? CrossAxisAlignment.stretch
                : CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: body,
          ),
        ),
      ),
      actions: [
        if (catalogStyle)
          AdminCommandButton(onPressed: close, label: 'Close')
        else
          TextButton(onPressed: close, child: const Text('Close')),
      ],
    );
    return catalogStyle
        ? DialogTheme(data: adminCatalogDialogTheme(context), child: dialog)
        : dialog;
  },
);

class _AdminDatePickerDialog extends StatefulWidget {
  const _AdminDatePickerDialog({
    required this.initialDate,
    required this.firstDate,
    required this.lastDate,
  });

  final DateTime initialDate;
  final DateTime firstDate;
  final DateTime lastDate;

  @override
  State<_AdminDatePickerDialog> createState() => _AdminDatePickerDialogState();
}

class _AdminDatePickerDialogState extends State<_AdminDatePickerDialog> {
  static const _months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  static const _shortMonths = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  static const _shortWeekdays = [
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun',
  ];
  static const _gridWeekdays = [
    'SUN',
    'MON',
    'TUE',
    'WED',
    'THU',
    'FRI',
    'SAT',
  ];

  late DateTime _first;
  late DateTime _last;
  late DateTime _selected;
  late DateTime _displayedMonth;
  bool _pickingYear = false;

  DateTime _dayOnly(DateTime d) => DateTime.utc(d.year, d.month, d.day);

  @override
  void initState() {
    super.initState();
    _first = _dayOnly(widget.firstDate);
    _last = _dayOnly(widget.lastDate);
    var init = _dayOnly(widget.initialDate);
    if (init.isBefore(_first)) init = _first;
    if (init.isAfter(_last)) init = _last;
    _selected = init;
    _displayedMonth = DateTime.utc(init.year, init.month, 1);
  }

  bool _isAllowed(DateTime day) => !day.isBefore(_first) && !day.isAfter(_last);

  bool get _canPrevMonth {
    final prevEnd = DateTime.utc(
      _displayedMonth.year,
      _displayedMonth.month,
      0,
    );
    return !prevEnd.isBefore(_first);
  }

  bool get _canNextMonth {
    final nextStart = DateTime.utc(
      _displayedMonth.year,
      _displayedMonth.month + 1,
      1,
    );
    return !nextStart.isAfter(_last);
  }

  void _stepMonth(int delta) {
    final next = DateTime.utc(
      _displayedMonth.year,
      _displayedMonth.month + delta,
      1,
    );
    setState(() => _displayedMonth = next);
  }

  String _selectedLabel() {
    final wd = _shortWeekdays[_selected.weekday - 1];
    final mo = _shortMonths[_selected.month - 1];
    return '$wd, $mo ${_selected.day}, ${_selected.year}';
  }

  @override
  Widget build(BuildContext context) {
    final today = adminToday();
    final canSelectToday = _isAllowed(today);
    final daysInMonth = DateTime.utc(
      _displayedMonth.year,
      _displayedMonth.month + 1,
      0,
    ).day;
    final leadingBlanks = _displayedMonth.weekday % 7; // Sun = 0 .. Sat = 6

    return Dialog(
      backgroundColor: ModernAdminPalette.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 20, 14, 16),
                child: Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: ModernAdminPalette.indigoSoft,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: ModernAdminPalette.indigoBorder,
                        ),
                      ),
                      child: const Icon(
                        Icons.calendar_month_rounded,
                        color: ModernAdminPalette.indigo,
                        size: 21,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Select date',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.4,
                              color: ModernAdminPalette.inkMuted,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _selectedLabel(),
                            style: const TextStyle(
                              fontSize: 18.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                              color: ModernAdminPalette.ink,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.pop(context),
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
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Month navigation toolbar
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: ModernAdminPalette.canvas,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: ModernAdminPalette.border),
                      ),
                      child: Row(
                        children: [
                          IconButton(
                            tooltip: 'Previous month',
                            visualDensity: VisualDensity.compact,
                            onPressed: !_pickingYear && _canPrevMonth
                                ? () => _stepMonth(-1)
                                : null,
                            icon: Icon(
                              Icons.chevron_left_rounded,
                              size: 20,
                              color: !_pickingYear && _canPrevMonth
                                  ? ModernAdminPalette.inkSecondary
                                  : ModernAdminPalette.inkFaint,
                            ),
                          ),
                          Expanded(
                            child: Center(
                              child: InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: () => setState(
                                  () => _pickingYear = !_pickingYear,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        '${_months[_displayedMonth.month - 1]} ${_displayedMonth.year}',
                                        style: const TextStyle(
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w800,
                                          color: ModernAdminPalette.ink,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      Icon(
                                        _pickingYear
                                            ? Icons.keyboard_arrow_up_rounded
                                            : Icons.keyboard_arrow_down_rounded,
                                        size: 18,
                                        color: ModernAdminPalette.indigo,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Next month',
                            visualDensity: VisualDensity.compact,
                            onPressed: !_pickingYear && _canNextMonth
                                ? () => _stepMonth(1)
                                : null,
                            icon: Icon(
                              Icons.chevron_right_rounded,
                              size: 20,
                              color: !_pickingYear && _canNextMonth
                                  ? ModernAdminPalette.inkSecondary
                                  : ModernAdminPalette.inkFaint,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    if (_pickingYear)
                      _buildYearGrid()
                    else ...[
                      // Weekday headers
                      Row(
                        children: [
                          for (final label in _gridWeekdays)
                            Expanded(
                              child: Center(
                                child: Text(
                                  label,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.5,
                                    color: ModernAdminPalette.inkMuted,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),

                      // Days grid (matching admin_availability rounded 10px tiles)
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final cellWidth = constraints.maxWidth / 7;
                          final cells = <Widget>[
                            for (var i = 0; i < leadingBlanks; i++)
                              SizedBox(width: cellWidth, height: 42),
                            for (var day = 1; day <= daysInMonth; day++)
                              _buildDayCell(
                                DateTime.utc(
                                  _displayedMonth.year,
                                  _displayedMonth.month,
                                  day,
                                ),
                                today: today,
                                width: cellWidth,
                              ),
                          ];
                          return Wrap(children: cells);
                        },
                      ),
                    ],
                  ],
                ),
              ),

              // Footer bar
              const Divider(height: 1, color: ModernAdminPalette.border),
              Container(
                color: ModernAdminPalette.canvas,
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 14,
                ),
                child: Row(
                  children: [
                    if (canSelectToday)
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          foregroundColor: ModernAdminPalette.indigo,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(9),
                          ),
                        ),
                        onPressed: () => setState(() {
                          _selected = today;
                          _displayedMonth = DateTime.utc(
                            today.year,
                            today.month,
                            1,
                          );
                          _pickingYear = false;
                        }),
                        icon: const Icon(Icons.today_rounded, size: 16),
                        label: const Text(
                          'Today',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    const Spacer(),
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: ModernAdminPalette.inkSecondary,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 11,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: () => Navigator.pop(context),
                      child: const Text(
                        'Cancel',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: ModernAdminPalette.indigo,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 22,
                          vertical: 12,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: () => Navigator.pop(context, _selected),
                      child: const Text(
                        'OK',
                        style: TextStyle(fontWeight: FontWeight.w700),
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

  Widget _buildYearGrid() {
    final startYear = (_first.year).clamp(1900, 2200);
    final endYear = (_last.year).clamp(startYear, 2200);
    final years = [for (var y = endYear; y >= startYear; y--) y];

    return SizedBox(
      height: 252,
      child: GridView.builder(
        itemCount: years.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 4,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 2.0,
        ),
        itemBuilder: (_, index) {
          final year = years[index];
          final isSelected = year == _displayedMonth.year;
          return InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () {
              var month = _displayedMonth.month;
              var candidate = DateTime.utc(year, month, 1);
              if (candidate.isAfter(_last)) {
                month = _last.month;
              } else if (DateTime.utc(year, month + 1, 0).isBefore(_first)) {
                month = _first.month;
              }
              setState(() {
                _displayedMonth = DateTime.utc(year, month, 1);
                _pickingYear = false;
              });
            },
            child: Container(
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: isSelected
                    ? ModernAdminPalette.indigo
                    : ModernAdminPalette.subtle,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isSelected
                      ? ModernAdminPalette.indigo
                      : ModernAdminPalette.border,
                ),
              ),
              child: Text(
                '$year',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: isSelected
                      ? Colors.white
                      : ModernAdminPalette.inkSecondary,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildDayCell(
    DateTime date, {
    required DateTime today,
    required double width,
  }) {
    final allowed = _isAllowed(date);
    final isSelected = date == _selected;
    final isToday = date == today;

    final bg = isSelected
        ? ModernAdminPalette.indigo
        : isToday && allowed
        ? ModernAdminPalette.indigoSoft
        : Colors.transparent;
    final fg = isSelected
        ? Colors.white
        : !allowed
        ? ModernAdminPalette.inkFaint
        : isToday
        ? ModernAdminPalette.indigoDark
        : ModernAdminPalette.ink;
    final border = isSelected
        ? ModernAdminPalette.indigo
        : isToday && allowed
        ? ModernAdminPalette.indigoBorder
        : Colors.transparent;

    return SizedBox(
      width: width,
      height: 42,
      child: Padding(
        padding: const EdgeInsets.all(2.5),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: allowed ? () => setState(() => _selected = date) : null,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: border),
            ),
            child: Text(
              '${date.day}',
              style: TextStyle(
                fontSize: 13,
                fontWeight: isSelected || isToday
                    ? FontWeight.w700
                    : FontWeight.w500,
                color: fg,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<TimeOfDay?> pickAdminTime(
  BuildContext context,
  TimeOfDay initialTime, {
  String title = 'Select time',
}) => showDialog<TimeOfDay>(
  context: context,
  builder: (_) => _AdminTimePickerDialog(
    initialTime: initialTime,
    title: title,
  ),
);

class _AdminTimePickerDialog extends StatefulWidget {
  const _AdminTimePickerDialog({
    required this.initialTime,
    required this.title,
  });

  final TimeOfDay initialTime;
  final String title;

  @override
  State<_AdminTimePickerDialog> createState() => _AdminTimePickerDialogState();
}

class _AdminTimePickerDialogState extends State<_AdminTimePickerDialog> {
  late int _hour12 = widget.initialTime.hourOfPeriod == 0
      ? 12
      : widget.initialTime.hourOfPeriod;
  late int _minute = widget.initialTime.minute;
  late bool _isPm = widget.initialTime.period == DayPeriod.pm;
  late final _hourController = TextEditingController(text: '$_hour12');
  late final _minuteController = TextEditingController(
    text: _minute.toString().padLeft(2, '0'),
  );
  String? _error;

  @override
  void dispose() {
    _hourController.dispose();
    _minuteController.dispose();
    super.dispose();
  }

  void _stepHour(int delta) {
    final current = int.tryParse(_hourController.text.trim()) ?? _hour12;
    var next = current + delta;
    if (next > 12) next = 1;
    if (next < 1) next = 12;
    setState(() {
      _hour12 = next;
      _hourController.text = '$next';
      _error = null;
    });
  }

  void _stepMinute(int delta) {
    final current = int.tryParse(_minuteController.text.trim()) ?? _minute;
    var next = (current + delta) % 60;
    if (next < 0) next += 60;
    setState(() {
      _minute = next;
      _minuteController.text = next.toString().padLeft(2, '0');
      _error = null;
    });
  }

  void _confirm() {
    final h = int.tryParse(_hourController.text.trim());
    final m = int.tryParse(_minuteController.text.trim());
    if (h == null || h < 1 || h > 12) {
      setState(() => _error = 'Enter an hour between 1 and 12.');
      return;
    }
    if (m == null || m < 0 || m > 59) {
      setState(() => _error = 'Enter minutes between 00 and 59.');
      return;
    }
    final hour24 = _isPm ? (h == 12 ? 12 : h + 12) : (h == 12 ? 0 : h);
    Navigator.pop(context, TimeOfDay(hour: hour24, minute: m));
  }

  Widget _numberBox({
    required String label,
    required TextEditingController controller,
    required VoidCallback onIncrement,
    required VoidCallback onDecrement,
  }) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        tooltip: 'Increase $label',
        visualDensity: VisualDensity.compact,
        onPressed: onIncrement,
        icon: const Icon(
          Icons.keyboard_arrow_up_rounded,
          color: ModernAdminPalette.inkMuted,
          size: 22,
        ),
      ),
      SizedBox(
        width: 86,
        child: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          textAlign: TextAlign.center,
          maxLength: 2,
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          onSubmitted: (_) => _confirm(),
          style: const TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w800,
            color: ModernAdminPalette.ink,
          ),
          decoration: InputDecoration(
            counterText: '',
            filled: true,
            fillColor: ModernAdminPalette.subtle,
            contentPadding: const EdgeInsets.symmetric(vertical: 14),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: ModernAdminPalette.border),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: ModernAdminPalette.border),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(
                color: ModernAdminPalette.indigo,
                width: 1.8,
              ),
            ),
          ),
        ),
      ),
      IconButton(
        tooltip: 'Decrease $label',
        visualDensity: VisualDensity.compact,
        onPressed: onDecrement,
        icon: const Icon(
          Icons.keyboard_arrow_down_rounded,
          color: ModernAdminPalette.inkMuted,
          size: 22,
        ),
      ),
      Text(
        label,
        style: const TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: ModernAdminPalette.inkMuted,
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: ModernAdminPalette.surface,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 380),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 14, 14),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.indigoSoft,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: ModernAdminPalette.indigoBorder),
                  ),
                  child: const Icon(
                    Icons.schedule_rounded,
                    color: ModernAdminPalette.indigo,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.title,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: ModernAdminPalette.ink,
                        ),
                      ),
                      const Text(
                        'Malaysia time',
                        style: TextStyle(
                          fontSize: 12,
                          color: ModernAdminPalette.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.pop(context),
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
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    _numberBox(
                      label: 'Hour',
                      controller: _hourController,
                      onIncrement: () => _stepHour(1),
                      onDecrement: () => _stepHour(-1),
                    ),
                    const Padding(
                      padding: EdgeInsets.fromLTRB(10, 0, 10, 20),
                      child: Text(
                        ':',
                        style: TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          color: ModernAdminPalette.inkSecondary,
                        ),
                      ),
                    ),
                    _numberBox(
                      label: 'Minute',
                      controller: _minuteController,
                      onIncrement: () => _stepMinute(5),
                      onDecrement: () => _stepMinute(-5),
                    ),
                    const SizedBox(width: 14),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 18),
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: ModernAdminPalette.subtle,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: ModernAdminPalette.border),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final (label, pm) in const [
                              ('AM', false),
                              ('PM', true),
                            ])
                              InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: () => setState(() => _isPm = pm),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 130),
                                  width: 52,
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 10,
                                  ),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: _isPm == pm
                                        ? ModernAdminPalette.indigo
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    label,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: _isPm == pm
                                          ? Colors.white
                                          : ModernAdminPalette.inkMuted,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                if (_error case final msg?) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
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
                          vertical: 12,
                        ),
                      ),
                      onPressed: () => Navigator.pop(context),
                      child: const Text(
                        'Cancel',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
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
                      onPressed: _confirm,
                      child: const Text(
                        'OK',
                        style: TextStyle(fontWeight: FontWeight.w700),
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
  );
}
