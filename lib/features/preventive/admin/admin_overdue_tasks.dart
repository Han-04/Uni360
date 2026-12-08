import 'package:flutter/material.dart';

import 'admin_data.dart';
import 'admin_location_picker.dart' show ModernAdminPalette;
import 'admin_widgets.dart';

class AdminOverdueTasks extends StatefulWidget {
  const AdminOverdueTasks({super.key, required this.data});

  final AdminData data;

  @override
  State<AdminOverdueTasks> createState() => _AdminOverdueTasksState();
}

class _AdminOverdueTasksState extends State<AdminOverdueTasks> {
  int page = 0;
  late var listing = load();
  final _notifiedIds = <String>{};

  Future<(List<AdminRow>, Map<String, AdminRow>)> load() async {
    final rows = await widget.data.overdueOrders(page);
    final workers = rows.isEmpty
        ? const <String, AdminRow>{}
        : await widget.data.workerDirectory();
    return (rows, workers);
  }

  void reload() => setState(() => listing = load());

  String _initials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return '${parts.first[0]}${parts[1][0]}'.toUpperCase();
  }

  Future<void> _notifyWorker(AdminRow row, AdminRow? worker) async {
    final orderId = row['id'] as String;
    final taskTitle = (row['title'] ?? 'Overdue task').toString();
    final workerDisplay = workerLabel(worker);
    final location = orderLocation(row);
    final scheduled = malaysiaStamp(row['scheduled_for']);

    final sent = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _NotifyWorkerDialog(
        taskTitle: taskTitle,
        workerLabel: workerDisplay,
        location: location,
        scheduled: scheduled,
        onSend: (title, message) => widget.data.notifyOverdueWorker(
          orderId,
          title: title,
          message: message,
        ),
      ),
    );
    if (sent == true && mounted) {
      setState(() => _notifiedIds.add(orderId));
      adminMessage(context, 'Notification sent to $workerDisplay.');
    }
  }

  Widget _buildTable(List<AdminRow> visibleRows, Map<String, AdminRow> workers) {
    const scheduledWidth = 152.0;
    const statusWidth = 114.0;
    const actionsWidth = 136.0;
    const minTaskWidth = 160.0;
    const minWorkerWidth = 190.0;
    const minLocationWidth = 210.0;
    const horizontalPadding = 32.0;
    const minTableWidth =
        horizontalPadding +
        minTaskWidth +
        minWorkerWidth +
        minLocationWidth +
        scheduledWidth +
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
                    Expanded(flex: 2, child: _OverdueHeader('TASK')),
                    Expanded(flex: 3, child: _OverdueHeader('WORKER')),
                    Expanded(flex: 3, child: _OverdueHeader('LOCATION')),
                    SizedBox(
                      width: scheduledWidth,
                      child: _OverdueHeader('SCHEDULED'),
                    ),
                    SizedBox(
                      width: statusWidth,
                      child: _OverdueHeader('STATUS'),
                    ),
                    SizedBox(
                      width: actionsWidth,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: _OverdueHeader('ACTIONS'),
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: ModernAdminPalette.border),
              for (var i = 0; i < visibleRows.length; i++) ...[
                if (i > 0)
                  const Divider(height: 1, color: ModernAdminPalette.border),
                _buildRow(
                  visibleRows[i],
                  workers[visibleRows[i]['worker_id']],
                  scheduledWidth: scheduledWidth,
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

  Widget _buildRow(
    AdminRow row,
    AdminRow? worker, {
    required double scheduledWidth,
    required double statusWidth,
    required double actionsWidth,
  }) {
    final orderId = row['id'] as String;
    final hasWorker = row['worker_id'] != null;
    final workerName = (worker?['full_name'] ?? workerLabel(worker)).toString();
    final empId = (worker?['employee_id'] ?? '').toString();
    final notified = _notifiedIds.contains(orderId);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Task
          Expanded(
            flex: 2,
            child: Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Text(
                (row['title'] ?? '').toString(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: ModernAdminPalette.ink,
                ),
              ),
            ),
          ),
          // Worker
          Expanded(
            flex: 3,
            child: Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: ModernAdminPalette.indigoSoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      _initials(workerName),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: ModernAdminPalette.indigoDark,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          workerName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: ModernAdminPalette.ink,
                          ),
                        ),
                        if (empId.isNotEmpty)
                          Text(
                            empId,
                            style: const TextStyle(
                              fontSize: 11.5,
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
          // Location
          Expanded(
            flex: 3,
            child: Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Text(
                orderLocation(row),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  color: ModernAdminPalette.inkSecondary,
                ),
              ),
            ),
          ),
          // Scheduled
          SizedBox(
            width: scheduledWidth,
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.subtle,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    malaysiaStamp(row['scheduled_for']),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: ModernAdminPalette.inkSecondary,
                    ),
                  ),
                ),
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
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.roseSoft,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: ModernAdminPalette.roseBorder),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.circle,
                        size: 7,
                        color: ModernAdminPalette.rose,
                      ),
                      SizedBox(width: 6),
                      Text(
                        'Overdue',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: ModernAdminPalette.roseDark,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          // Notify Action Button (matched to Account Management sizing)
          SizedBox(
            width: actionsWidth,
            child: Align(
              alignment: Alignment.centerRight,
              child: FilledButton.tonalIcon(
                style: FilledButton.styleFrom(
                  backgroundColor: notified
                      ? ModernAdminPalette.emeraldSoft
                      : ModernAdminPalette.indigoSoft,
                  foregroundColor: notified
                      ? ModernAdminPalette.emeraldDark
                      : ModernAdminPalette.indigoDark,
                  side: notified
                      ? const BorderSide(
                          color: ModernAdminPalette.emeraldBorder,
                        )
                      : null,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 15,
                    vertical: 11,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: hasWorker ? () => _notifyWorker(row, worker) : null,
                icon: Icon(
                  notified
                      ? Icons.mark_chat_read_outlined
                      : Icons.notifications_active_outlined,
                  size: 17,
                ),
                label: Text(
                  notified ? 'Notified' : 'Notify',
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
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
        // Modern Hero Header
        Wrap(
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
                    color: ModernAdminPalette.roseSoft,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: ModernAdminPalette.roseBorder),
                  ),
                  child: const Icon(
                    Icons.warning_amber_rounded,
                    color: ModernAdminPalette.rose,
                    size: 25,
                  ),
                ),
                const SizedBox(width: 14),
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Overdue tasks',
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.6,
                        color: ModernAdminPalette.ink,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Assigned work left unfinished after its scheduled day in Malaysia.',
                      style: TextStyle(
                        fontSize: 14,
                        color: ModernAdminPalette.inkMuted,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            FilledButton.tonalIcon(
              style: FilledButton.styleFrom(
                backgroundColor: ModernAdminPalette.indigoSoft,
                foregroundColor: ModernAdminPalette.indigoDark,
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 14,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: reload,
              icon: const Icon(Icons.refresh_rounded, size: 19),
              label: const Text(
                'Refresh',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),

        // Main Elevated Overdue Card
        Container(
          decoration: BoxDecoration(
            color: ModernAdminPalette.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: ModernAdminPalette.border),
            boxShadow: ModernAdminPalette.cardShadow,
          ),
          clipBehavior: Clip.antiAlias,
          child: AdminLoad(listing, (result) {
            final (orders, workers) = result;
            final visibleRows = orders.take(25).toList();
            final hasNext = orders.length > 25;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 15,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Overdue work orders',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: ModernAdminPalette.ink,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: visibleRows.isEmpty
                              ? ModernAdminPalette.emeraldSoft
                              : ModernAdminPalette.roseSoft,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: visibleRows.isEmpty
                                ? ModernAdminPalette.emeraldBorder
                                : ModernAdminPalette.roseBorder,
                          ),
                        ),
                        child: Text(
                          visibleRows.isEmpty
                              ? 'All on track'
                              : '${visibleRows.length}${hasNext ? '+' : ''} overdue',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: visibleRows.isEmpty
                                ? ModernAdminPalette.emeraldDark
                                : ModernAdminPalette.roseDark,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: ModernAdminPalette.border),

                if (visibleRows.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 52,
                    ),
                    child: Center(
                      child: Column(
                        children: [
                          Container(
                            width: 56,
                            height: 56,
                            decoration: BoxDecoration(
                              color: ModernAdminPalette.emeraldSoft,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: ModernAdminPalette.emeraldBorder,
                              ),
                            ),
                            child: const Icon(
                              Icons.task_alt_rounded,
                              size: 28,
                              color: ModernAdminPalette.emerald,
                            ),
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'No overdue tasks',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: ModernAdminPalette.ink,
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Every scheduled preventive task is either completed or still within its schedule.',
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
                  _buildTable(visibleRows, workers),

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
            );
          }, retry: reload),
        ),
      ],
    ),
  );
}

class _OverdueHeader extends StatelessWidget {
  const _OverdueHeader(this.text);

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

class _NotifyWorkerDialog extends StatefulWidget {
  const _NotifyWorkerDialog({
    required this.taskTitle,
    required this.workerLabel,
    required this.location,
    required this.scheduled,
    required this.onSend,
  });

  final String taskTitle;
  final String workerLabel;
  final String location;
  final String scheduled;
  final Future<void> Function(String title, String message) onSend;

  @override
  State<_NotifyWorkerDialog> createState() => _NotifyWorkerDialogState();
}

class _NotifyWorkerDialogState extends State<_NotifyWorkerDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleController;
  final _messageController = TextEditingController();
  bool _busy = false;
  String? _error;

  static const _quickTemplates = [
    'Please complete this overdue task today and submit your checklist evidence.',
    'Please update your supervisor on the current progress of this overdue task.',
    'Reminder: this task is overdue. Prioritize completion during your current shift.',
  ];

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(
      text: 'Overdue task reminder · ${widget.taskTitle}',
    );
  }

  @override
  void dispose() {
    _titleController.dispose();
    _messageController.dispose();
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
      await widget.onSend(
        _titleController.text.trim(),
        _messageController.text.trim(),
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
  Widget build(BuildContext context) => Dialog(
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
                    child: const Icon(
                      Icons.notifications_active_outlined,
                      color: ModernAdminPalette.indigo,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 14),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Notify worker',
                          style: TextStyle(
                            fontSize: 19.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                            color: ModernAdminPalette.ink,
                          ),
                        ),
                        SizedBox(height: 3),
                        Text(
                          'Send an overdue task reminder directly to the worker’s Uni360 inbox.',
                          style: TextStyle(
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
              const SizedBox(height: 16),

              // Recipient & Overdue Task Summary Card
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: ModernAdminPalette.canvas,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: ModernAdminPalette.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            widget.workerLabel,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: ModernAdminPalette.ink,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: ModernAdminPalette.roseSoft,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: ModernAdminPalette.roseBorder,
                            ),
                          ),
                          child: Text(
                            'Overdue · ${widget.scheduled}',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: ModernAdminPalette.roseDark,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${widget.taskTitle} · ${widget.location}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: ModernAdminPalette.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Title Field
              TextFormField(
                controller: _titleController,
                enabled: !_busy,
                maxLength: 160,
                decoration: _fieldDecoration(
                  'Notification title',
                  hint: 'e.g. Overdue task reminder',
                  icon: Icons.title_rounded,
                ).copyWith(counterText: ''),
                validator: (value) => (value ?? '').trim().isEmpty
                    ? 'Notification title is required.'
                    : null,
              ),
              const SizedBox(height: 14),

              // Message Field
              TextFormField(
                controller: _messageController,
                enabled: !_busy,
                minLines: 4,
                maxLines: 6,
                maxLength: 2000,
                decoration: _fieldDecoration(
                  'Message to worker',
                  hint:
                      'Type instructions, deadline, or follow-up details for the worker…',
                ).copyWith(counterText: ''),
                validator: (value) => (value ?? '').trim().isEmpty
                    ? 'Please enter a notification message.'
                    : null,
              ),
              const SizedBox(height: 12),

              // Quick message starters
              const Text(
                'QUICK MESSAGES',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                  color: ModernAdminPalette.inkMuted,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (label, text) in [
                    ('Complete today', _quickTemplates[0]),
                    ('Update supervisor', _quickTemplates[1]),
                    ('Prioritize shift', _quickTemplates[2]),
                  ])
                    InkWell(
                      borderRadius: BorderRadius.circular(9),
                      onTap: _busy
                          ? null
                          : () => setState(() {
                              _messageController.text = text;
                            }),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: ModernAdminPalette.indigoSoft,
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(
                            color: ModernAdminPalette.indigoBorder,
                          ),
                        ),
                        child: Text(
                          label,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: ModernAdminPalette.indigoDark,
                          ),
                        ),
                      ),
                    ),
                ],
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
                        : const Icon(Icons.send_rounded, size: 17),
                    label: Text(
                      _busy ? 'Sending…' : 'Send notification',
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
