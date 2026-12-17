import 'package:flutter/material.dart';

import '../../../core/widgets/curved_back_button.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/account/presentation/profile_avatar.dart';
import 'admin_data.dart';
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
  DateTime? lastDate,
}) => showDatePicker(
  context: context,
  initialDate: date,
  firstDate: DateTime(1900),
  lastDate: lastDate ?? DateTime(2200),
  builder: (context, child) => Theme(
    data: Theme.of(context).copyWith(
      datePickerTheme: DatePickerTheme.of(context)
          .copyWith(cancelButtonStyle: AdminCommandButton.pickerStyle),
    ),
    child: child!,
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
