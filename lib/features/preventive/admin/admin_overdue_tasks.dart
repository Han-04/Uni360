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
  bool _showingHistory = false;
  final _searchController = TextEditingController();
  String _appliedSearch = '';
  Map<String, AdminRow> _workers = {};
  List<AdminRow>? _orders;
  bool _loading = true;
  String? _error;
  int _requestId = 0;

  @override
  void initState() {
    super.initState();
    _fetchPage(0, fromInit: true);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _fetchPage(
    int targetPage, {
    bool scrollToTop = false,
    bool fromInit = false,
  }) async {
    final requestId = ++_requestId;
    if (!fromInit) {
      setState(() {
        page = targetPage;
        _loading = true;
        _error = null;
      });
    }
    if (scrollToTop) {
      final scrollable = Scrollable.maybeOf(context);
      if (scrollable != null && scrollable.position.hasPixels) {
        scrollable.position.jumpTo(0);
      }
    }
    try {
      final search = _appliedSearch.trim();
      List<String>? filteredWorkerIds;
      if (search.isNotEmpty) {
        if (_workers.isEmpty) {
          _workers = await widget.data.workerDirectory();
        }
        filteredWorkerIds = widget.data.matchingWorkerIds(_workers, search);
        if (filteredWorkerIds.isEmpty) {
          if (!mounted || requestId != _requestId) return;
          setState(() {
            _orders = const [];
            _loading = false;
          });
          return;
        }
      }
      final rows = await widget.data.overdueOrders(
        targetPage,
        workerIds: filteredWorkerIds,
        notifiedOnly: _showingHistory,
      );
      if (rows.isNotEmpty && _workers.isEmpty) {
        _workers = await widget.data.workerDirectory();
      }
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _orders = rows;
        _loading = false;
      });
    } catch (failure) {
      debugPrint('Overdue tasks load failed (page $targetPage): $failure');
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _error = adminError(failure);
        _loading = false;
      });
    }
  }

  void _applySearch() {
    final next = _searchController.text.trim();
    if (next == _appliedSearch && page == 0) return;
    _appliedSearch = next;
    _fetchPage(0);
  }

  void _clearSearch() {
    _searchController.clear();
    if (_appliedSearch.isEmpty) {
      setState(() {});
      return;
    }
    _appliedSearch = '';
    _fetchPage(0);
  }

  void _setHistoryMode(bool value) {
    if (_showingHistory == value) return;
    _showingHistory = value;
    _orders = null;
    _fetchPage(0, scrollToTop: true);
  }

  void reload() => _fetchPage(page);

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
    final isNotified =
        _showingHistory || row['notified_at'] != null;

    if (isNotified) {
      await showDialog<void>(
        context: context,
        builder: (_) => _NotifyWorkerDialog(
          taskTitle: taskTitle,
          workerLabel: workerDisplay,
          location: location,
          scheduled: scheduled,
          readOnly: true,
          initialTitle: row['notification_title']?.toString(),
          initialMessage: row['notification_message']?.toString(),
          sentAt: row['notified_at'] != null
              ? malaysiaStamp(row['notified_at'])
              : null,
        ),
      );
      return;
    }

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
      adminMessage(context, 'Notification sent to $workerDisplay.');
      _fetchPage(page);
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
    final hasWorker = row['worker_id'] != null;
    final workerName = (worker?['full_name'] ?? workerLabel(worker)).toString();
    final empId = (worker?['employee_id'] ?? '').toString();
    final notified = _showingHistory || row['notified_at'] != null;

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
        if (_showingHistory)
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
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _setHistoryMode(false),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          size: 15,
                          color: ModernAdminPalette.indigo,
                        ),
                        SizedBox(width: 6),
                        Text(
                          'Overdue tasks',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: ModernAdminPalette.indigo,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 17,
                  color: ModernAdminPalette.inkFaint,
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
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
                    color: _showingHistory
                        ? ModernAdminPalette.indigoSoft
                        : ModernAdminPalette.roseSoft,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: _showingHistory
                          ? ModernAdminPalette.indigoBorder
                          : ModernAdminPalette.roseBorder,
                    ),
                  ),
                  child: Icon(
                    _showingHistory
                        ? Icons.history_rounded
                        : Icons.warning_amber_rounded,
                    color: _showingHistory
                        ? ModernAdminPalette.indigo
                        : ModernAdminPalette.rose,
                    size: 25,
                  ),
                ),
                const SizedBox(width: 14),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _showingHistory ? 'Overdue history' : 'Overdue tasks',
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.6,
                        color: ModernAdminPalette.ink,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _showingHistory
                          ? 'Overdue tasks whose assigned workers have already been notified.'
                          : 'Assigned work left unfinished after its scheduled day in Malaysia.',
                      style: const TextStyle(
                        fontSize: 14,
                        color: ModernAdminPalette.inkMuted,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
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
                if (_showingHistory)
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
                      'Back to overdue',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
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
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Search Toolbar
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 15,
                ),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      _showingHistory
                          ? 'Notified overdue work orders'
                          : 'Overdue work orders',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: ModernAdminPalette.ink,
                      ),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 320),
                          child: TextField(
                            controller: _searchController,
                            onChanged: (_) => setState(() {}),
                            onSubmitted: (_) => _applySearch(),
                            style: const TextStyle(
                              fontSize: 13.5,
                              color: ModernAdminPalette.ink,
                            ),
                            decoration: InputDecoration(
                              hintText: 'Search employee name or ID...',
                              hintStyle: const TextStyle(
                                fontSize: 13.5,
                                color: ModernAdminPalette.inkFaint,
                              ),
                              prefixIcon: const Icon(
                                Icons.search_rounded,
                                size: 19,
                                color: ModernAdminPalette.inkMuted,
                              ),
                              suffixIcon: _searchController.text.isNotEmpty
                                  ? IconButton(
                                      tooltip: 'Clear search',
                                      onPressed: _clearSearch,
                                      icon: const Icon(
                                        Icons.close_rounded,
                                        size: 17,
                                        color: ModernAdminPalette.inkMuted,
                                      ),
                                    )
                                  : null,
                              filled: true,
                              fillColor: ModernAdminPalette.canvas,
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 11,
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
                              horizontal: 15,
                              vertical: 12,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(11),
                            ),
                          ),
                          onPressed: _applySearch,
                          icon: const Icon(Icons.search_rounded, size: 17),
                          label: const Text(
                            'Search',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: ModernAdminPalette.border),
              if (_loading)
                const LinearProgressIndicator(
                  minHeight: 3,
                  color: ModernAdminPalette.indigo,
                  backgroundColor: ModernAdminPalette.indigoSoft,
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _error!,
                        style: const TextStyle(
                          color: ModernAdminPalette.roseDark,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: reload,
                        icon: const Icon(Icons.refresh_rounded, size: 17),
                        label: const Text('Retry'),
                      ),
                    ],
                  ),
                )
              else if (_orders == null)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 48),
                  child: Center(
                    child: Text(
                      'Loading overdue work orders...',
                      style: TextStyle(
                        fontSize: 13.5,
                        color: ModernAdminPalette.inkMuted,
                      ),
                    ),
                  ),
                )
              else ...[
                Builder(
                  builder: (context) {
                    final orders = _orders!;
                    final visibleRows = orders.take(25).toList();
                    final hasNext = orders.length > 25;
                    final searching = _appliedSearch.isNotEmpty;

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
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
                                      color: searching
                                          ? ModernAdminPalette.subtle
                                          : ModernAdminPalette.emeraldSoft,
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(
                                        color: searching
                                            ? ModernAdminPalette.border
                                            : ModernAdminPalette.emeraldBorder,
                                      ),
                                    ),
                                    child: Icon(
                                      searching
                                          ? Icons.search_off_rounded
                                          : Icons.task_alt_rounded,
                                      size: 28,
                                      color: searching
                                          ? ModernAdminPalette.inkFaint
                                          : ModernAdminPalette.emerald,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    searching
                                        ? _showingHistory
                                              ? 'No matching notified tasks'
                                              : 'No matching overdue tasks'
                                        : _showingHistory
                                        ? 'No notified tasks yet'
                                        : 'No overdue tasks',
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: ModernAdminPalette.ink,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    searching
                                        ? 'No ${_showingHistory ? 'notified' : 'overdue'} tasks matched employee "$_appliedSearch".'
                                        : _showingHistory
                                        ? 'Overdue tasks you notify will appear here for reference.'
                                        : 'Every scheduled preventive task is either completed, notified, or still within its schedule.',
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
                          Opacity(
                            opacity: _loading ? 0.55 : 1,
                            child: _buildTable(visibleRows, _workers),
                          ),

                        if (page > 0 || hasNext) ...[
                          const Divider(
                            height: 1,
                            color: ModernAdminPalette.border,
                          ),
                          Container(
                            color: ModernAdminPalette.canvas,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 12,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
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
                                          color:
                                              ModernAdminPalette.inkSecondary,
                                        ),
                                      ),
                                    ),
                                    if (_loading) ...[
                                      const SizedBox(width: 10),
                                      const SizedBox(
                                        width: 15,
                                        height: 15,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: ModernAdminPalette.indigo,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                Row(
                                  children: [
                                    OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor:
                                            ModernAdminPalette.inkSecondary,
                                        backgroundColor:
                                            ModernAdminPalette.surface,
                                        side: const BorderSide(
                                          color: ModernAdminPalette.border,
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 10,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(9),
                                        ),
                                      ),
                                      onPressed: !_loading && page > 0
                                          ? () => _fetchPage(
                                              page - 1,
                                              scrollToTop: true,
                                            )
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
                                        backgroundColor:
                                            ModernAdminPalette.surface,
                                        side: const BorderSide(
                                          color: ModernAdminPalette.border,
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 10,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(9),
                                        ),
                                      ),
                                      iconAlignment: IconAlignment.end,
                                      onPressed: !_loading && hasNext
                                          ? () => _fetchPage(
                                              page + 1,
                                              scrollToTop: true,
                                            )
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
                  },
                ),
              ],
            ],
          ),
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
    this.onSend,
    this.readOnly = false,
    this.initialTitle,
    this.initialMessage,
    this.sentAt,
  });

  final String taskTitle;
  final String workerLabel;
  final String location;
  final String scheduled;
  final Future<void> Function(String title, String message)? onSend;
  final bool readOnly;
  final String? initialTitle;
  final String? initialMessage;
  final String? sentAt;

  @override
  State<_NotifyWorkerDialog> createState() => _NotifyWorkerDialogState();
}

class _NotifyWorkerDialogState extends State<_NotifyWorkerDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleController;
  late final TextEditingController _messageController;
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
      text:
          widget.initialTitle ??
          'Overdue task reminder · ${widget.taskTitle}',
    );
    _messageController = TextEditingController(
      text: widget.initialMessage ?? '',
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
    if (widget.readOnly || widget.onSend == null) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSend!(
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
                      color: widget.readOnly
                          ? ModernAdminPalette.emeraldSoft
                          : ModernAdminPalette.indigoSoft,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(
                        color: widget.readOnly
                            ? ModernAdminPalette.emeraldBorder
                            : ModernAdminPalette.indigoBorder,
                      ),
                    ),
                    child: Icon(
                      widget.readOnly
                          ? Icons.mark_chat_read_outlined
                          : Icons.notifications_active_outlined,
                      color: widget.readOnly
                          ? ModernAdminPalette.emeraldDark
                          : ModernAdminPalette.indigo,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.readOnly
                              ? 'Notification sent'
                              : 'Notify worker',
                          style: const TextStyle(
                            fontSize: 19.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                            color: ModernAdminPalette.ink,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          widget.readOnly
                              ? (widget.sentAt != null
                                    ? 'Sent on ${widget.sentAt} (Malaysia time).'
                                    : 'Overdue task reminder already sent to the worker.')
                              : 'Send an overdue task reminder directly to the worker’s Uni360 inbox.',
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
                readOnly: widget.readOnly,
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
                readOnly: widget.readOnly,
                minLines: 4,
                maxLines: 6,
                maxLength: 2000,
                decoration: _fieldDecoration(
                  'Message to worker',
                  hint: widget.readOnly
                      ? null
                      : 'Type instructions, deadline, or follow-up details for the worker…',
                ).copyWith(counterText: ''),
                validator: (value) => (value ?? '').trim().isEmpty
                    ? 'Please enter a notification message.'
                    : null,
              ),
              if (!widget.readOnly) ...[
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
                children: widget.readOnly
                    ? [
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: ModernAdminPalette.indigo,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 26,
                              vertical: 14,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(11),
                            ),
                          ),
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text(
                            'OK',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ]
                    : [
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
