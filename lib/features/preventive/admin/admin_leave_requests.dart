import 'package:flutter/material.dart';

import '../../workforce/leave_document_button.dart';
import '../../workforce/worker_leave_repository.dart';
import 'admin_data.dart';
import 'admin_location_picker.dart' show ModernAdminPalette;
import 'admin_widgets.dart';

class AdminLeaveRequests extends StatefulWidget {
  const AdminLeaveRequests({super.key, required this.data});
  final AdminData data;

  @override
  State<AdminLeaveRequests> createState() => _AdminLeaveRequestsState();
}

class _AdminLeaveRequestsState extends State<AdminLeaveRequests> {
  late final _repository = WorkerLeaveRepository(widget.data.client);
  String? _filter = 'pending';
  int _page = 0;
  final _searchController = TextEditingController();
  String _appliedSearch = '';
  late var _listing = _load();
  Map<String, AdminRow> _workers = {};

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<List<WorkerLeave>> _load() async {
    final search = _appliedSearch.trim();
    List<String>? filteredWorkerIds;
    if (search.isNotEmpty) {
      if (_workers.isEmpty) {
        _workers = await widget.data.workerDirectory();
      }
      filteredWorkerIds = widget.data.matchingWorkerIds(_workers, search);
      if (filteredWorkerIds.isEmpty) {
        return const [];
      }
    }
    final rows = await _repository.list(
      workerIds: filteredWorkerIds,
      status: _filter,
      page: _page,
    );
    if (rows.isNotEmpty && _workers.isEmpty) {
      _workers = await widget.data.workerDirectory();
    }
    return rows;
  }

  void _applySearch() {
    final next = _searchController.text.trim();
    if (next == _appliedSearch && _page == 0) return;
    _appliedSearch = next;
    _page = 0;
    _reload();
  }

  void _clearSearch() {
    _searchController.clear();
    if (_appliedSearch.isEmpty) {
      setState(() {});
      return;
    }
    _appliedSearch = '';
    _page = 0;
    _reload();
  }

  void _reload() {
    final next = _load();
    setState(() {
      _listing = next;
    });
  }

  String _coverage(LeaveCoverage result) => [
    '${result.reassigned} reassigned',
    if (result.uncovered > 0) '${result.uncovered} need coverage',
    if (result.active > 0) '${result.active} already in progress',
  ].join(' · ');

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

  void _details(WorkerLeave leave) {
    showDialog<void>(
      context: context,
      builder: (_) => _LeaveDetailsDialog(
        leave: leave,
        worker: workerLabel(_workers[leave.workerId]),
        statusText: leave.statusOn(adminToday()),
        coverageText: leave.status == 'approved'
            ? _coverage(leave.count)
            : null,
        repository: _repository,
      ),
    );
  }

  Future<void> _review(WorkerLeave leave, bool approve) async {
    final result = await showDialog<LeaveCoverage>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _LeaveReviewDialog(
        leave: leave,
        worker: workerLabel(_workers[leave.workerId]),
        approve: approve,
        repository: _repository,
      ),
    );
    if (result != null && mounted) {
      _page = 0;
      _reload();
      adminMessage(
        context,
        approve
            ? 'Leave approved. ${_coverage(result)}.'
            : 'Leave rejected.',
      );
    }
  }

  Widget _statusPill(WorkerLeave leave) {
    final label = leave.statusOn(adminToday());
    final (bg, border, dot, fg) = switch (leave.status) {
      'approved' => (
        ModernAdminPalette.emeraldSoft,
        ModernAdminPalette.emeraldBorder,
        ModernAdminPalette.emerald,
        ModernAdminPalette.emeraldDark,
      ),
      'rejected' => (
        ModernAdminPalette.roseSoft,
        ModernAdminPalette.roseBorder,
        ModernAdminPalette.rose,
        ModernAdminPalette.roseDark,
      ),
      _ => (
        ModernAdminPalette.amberSoft,
        ModernAdminPalette.amberBorder,
        ModernAdminPalette.amber,
        ModernAdminPalette.amberDark,
      ),
    };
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
          Flexible(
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
          ),
        ],
      ),
    );
  }

  Widget _buildTable(List<WorkerLeave> visibleRows) {
    final hasPending = visibleRows.any((l) => l.status == 'pending');
    const typeWidth = 136.0;
    const datesWidth = 152.0;
    const statusWidth = 166.0;
    const coverageWidth = 158.0;
    final actionsWidth = hasPending ? 356.0 : 116.0;
    const minWorkerWidth = 184.0;
    const horizontalPadding = 32.0;
    final minTableWidth =
        horizontalPadding +
        minWorkerWidth +
        typeWidth +
        datesWidth +
        statusWidth +
        coverageWidth +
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
                child: Row(
                  children: [
                    const Expanded(child: _LeaveHeader('WORKER')),
                    const SizedBox(
                      width: typeWidth,
                      child: _LeaveHeader('TYPE'),
                    ),
                    const SizedBox(
                      width: datesWidth,
                      child: _LeaveHeader('LEAVE DATES'),
                    ),
                    const SizedBox(
                      width: statusWidth,
                      child: _LeaveHeader('STATUS'),
                    ),
                    const SizedBox(
                      width: coverageWidth,
                      child: _LeaveHeader('COVERAGE AT REVIEW'),
                    ),
                    SizedBox(
                      width: actionsWidth,
                      child: const Align(
                        alignment: Alignment.centerRight,
                        child: _LeaveHeader('ACTIONS'),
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
                  typeWidth: typeWidth,
                  datesWidth: datesWidth,
                  statusWidth: statusWidth,
                  coverageWidth: coverageWidth,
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
    WorkerLeave leave, {
    required double typeWidth,
    required double datesWidth,
    required double statusWidth,
    required double coverageWidth,
    required double actionsWidth,
  }) {
    final worker = _workers[leave.workerId];
    final workerName = (worker?['full_name'] ?? workerLabel(worker)).toString();
    final empId = (worker?['employee_id'] ?? '').toString();
    final isPending = leave.status == 'pending';
    final isApproved = leave.status == 'approved';
    final hasUncovered = isApproved && leave.count.uncovered > 0;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Worker
          Expanded(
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
          // Type
          SizedBox(
            width: typeWidth,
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
                    color: ModernAdminPalette.subtle,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: ModernAdminPalette.border),
                  ),
                  child: Text(
                    leave.title,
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
          // Leave dates
          SizedBox(
            width: datesWidth,
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.indigoSoft,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    leave.period,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: ModernAdminPalette.indigoDark,
                    ),
                  ),
                ),
              ),
            ),
          ),
          // Status
          SizedBox(
            width: statusWidth,
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: _statusPill(leave),
              ),
            ),
          ),
          // Coverage at review
          SizedBox(
            width: coverageWidth,
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: isApproved
                  ? Text(
                      _coverage(leave.count),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: hasUncovered
                            ? ModernAdminPalette.amberDark
                            : ModernAdminPalette.inkSecondary,
                      ),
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
          // Actions (matched to Account Management button sizing)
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
                      horizontal: 15,
                      vertical: 11,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: () => _details(leave),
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
                if (isPending) ...[
                  const SizedBox(width: 8),
                  FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      backgroundColor: ModernAdminPalette.emeraldSoft,
                      foregroundColor: ModernAdminPalette.emeraldDark,
                      side: const BorderSide(
                        color: ModernAdminPalette.emeraldBorder,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 15,
                        vertical: 11,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: () => _review(leave, true),
                    icon: const Icon(Icons.check_rounded, size: 17),
                    label: const Text(
                      'Approve',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: ModernAdminPalette.roseDark,
                      backgroundColor: ModernAdminPalette.roseSoft,
                      side: const BorderSide(
                        color: ModernAdminPalette.roseBorder,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 15,
                        vertical: 11,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: () => _review(leave, false),
                    icon: const Icon(Icons.close_rounded, size: 17),
                    label: const Text(
                      'Reject',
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
                    color: ModernAdminPalette.indigoSoft,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: ModernAdminPalette.indigoBorder),
                  ),
                  child: const Icon(
                    Icons.event_busy_outlined,
                    color: ModernAdminPalette.indigo,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 14),
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Leave requests',
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.6,
                        color: ModernAdminPalette.ink,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Review worker leave applications and monitor automatic task coverage.',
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
              onPressed: _reload,
              icon: const Icon(Icons.refresh_rounded, size: 19),
              label: const Text(
                'Refresh',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),

        // Main Elevated Leave Requests Card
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
              // Filter Toolbar
              Padding(
                padding: const EdgeInsets.all(18),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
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
                            ('', 'All requests'),
                            ('pending', 'Pending'),
                            ('approved', 'Approved'),
                            ('rejected', 'Rejected'),
                          ])
                            InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () {
                                final next = value.isEmpty ? null : value;
                                if (next == _filter) return;
                                _filter = next;
                                _page = 0;
                                _reload();
                              },
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 140),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 13,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: (_filter ?? '') == value
                                      ? ModernAdminPalette.surface
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(8),
                                  boxShadow: (_filter ?? '') == value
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
                                      color: (_filter ?? '') == value
                                          ? ModernAdminPalette.indigoDark
                                          : ModernAdminPalette.inkMuted,
                                    ),
                                  ),
                                ),
                              ),
                          ],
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

              AdminLoad(_listing, (rows) {
                final visibleRows = rows.take(25).toList();
                final hasNext = rows.length > 25;

                if (visibleRows.isEmpty) {
                  final searching = _appliedSearch.isNotEmpty;
                  return Padding(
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
                              color: ModernAdminPalette.subtle,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Icon(
                              searching
                                  ? Icons.search_off_rounded
                                  : Icons.event_available_rounded,
                              size: 28,
                              color: ModernAdminPalette.inkFaint,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            searching
                                ? 'No matching leave requests'
                                : (_filter == null
                                      ? 'No leave requests'
                                      : 'No $_filter leave requests'),
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: ModernAdminPalette.ink,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            searching
                                ? 'No leave requests matched employee "$_appliedSearch".'
                                : 'Worker leave submissions matching this filter will appear here.',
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
                    _buildTable(visibleRows),
                    if (_page > 0 || hasNext) ...[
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
                                'Page ${_page + 1}',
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
                                  onPressed: _page > 0
                                      ? () {
                                          _page -= 1;
                                          _reload();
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
                                          _page += 1;
                                          _reload();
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
              }, retry: _reload),
            ],
          ),
        ),
      ],
    ),
  );
}

class _LeaveHeader extends StatelessWidget {
  const _LeaveHeader(this.text);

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

class _LeaveDetailsDialog extends StatelessWidget {
  const _LeaveDetailsDialog({
    required this.leave,
    required this.worker,
    required this.statusText,
    required this.coverageText,
    required this.repository,
  });

  final WorkerLeave leave;
  final String worker;
  final String statusText;
  final String? coverageText;
  final WorkerLeaveRepository repository;

  @override
  Widget build(BuildContext context) {
    final (bg, border, fg) = switch (leave.status) {
      'approved' => (
        ModernAdminPalette.emeraldSoft,
        ModernAdminPalette.emeraldBorder,
        ModernAdminPalette.emeraldDark,
      ),
      'rejected' => (
        ModernAdminPalette.roseSoft,
        ModernAdminPalette.roseBorder,
        ModernAdminPalette.roseDark,
      ),
      _ => (
        ModernAdminPalette.amberSoft,
        ModernAdminPalette.amberBorder,
        ModernAdminPalette.amberDark,
      ),
    };

    return Dialog(
      backgroundColor: ModernAdminPalette.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500),
        child: SingleChildScrollView(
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
                      color: ModernAdminPalette.indigoSoft,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(
                        color: ModernAdminPalette.indigoBorder,
                      ),
                    ),
                    child: const Icon(
                      Icons.event_note_outlined,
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
                          leave.title,
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                            color: ModernAdminPalette.ink,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: bg,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: border),
                              ),
                              child: Text(
                                statusText,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: fg,
                                ),
                              ),
                            ),
                            Text(
                              leave.period,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: ModernAdminPalette.inkMuted,
                              ),
                            ),
                          ],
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
                    const Text(
                      'WORKER',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                        color: ModernAdminPalette.inkMuted,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      worker,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: ModernAdminPalette.ink,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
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
                    const Text(
                      'REASON',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                        color: ModernAdminPalette.inkMuted,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      leave.reason,
                      style: const TextStyle(
                        fontSize: 13.5,
                        color: ModernAdminPalette.inkSecondary,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 8),
                    LeaveDocumentButton(leave: leave, repository: repository),
                  ],
                ),
              ),
              if (leave.note case final note?) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.subtle,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: ModernAdminPalette.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'REVIEW NOTE',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                          color: ModernAdminPalette.inkMuted,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        note,
                        style: const TextStyle(
                          fontSize: 13.5,
                          color: ModernAdminPalette.inkSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (coverageText case final text?) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.emeraldSoft,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: ModernAdminPalette.emeraldBorder),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.swap_horiz_rounded,
                        size: 18,
                        color: ModernAdminPalette.emeraldDark,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Coverage · $text',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: ModernAdminPalette.emeraldDark,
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
                    onPressed: () => Navigator.pop(context),
                    child: const Text(
                      'Close',
                      style: TextStyle(fontWeight: FontWeight.w700),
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

class _LeaveReviewDialog extends StatefulWidget {
  const _LeaveReviewDialog({
    required this.leave,
    required this.worker,
    required this.approve,
    required this.repository,
  });

  final WorkerLeave leave;
  final String worker;
  final bool approve;
  final WorkerLeaveRepository repository;

  @override
  State<_LeaveReviewDialog> createState() => _LeaveReviewDialogState();
}

class _LeaveReviewDialogState extends State<_LeaveReviewDialog> {
  final _formKey = GlobalKey<FormState>();
  final _noteController = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final raw = _noteController.text.trim();
      final coverage = await widget.repository.review(
        widget.leave.id,
        approve: widget.approve,
        note: raw.isEmpty ? null : raw,
      );
      if (mounted) Navigator.pop(context, coverage);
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
    final approve = widget.approve;
    return Dialog(
      backgroundColor: ModernAdminPalette.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: approve
                            ? ModernAdminPalette.emeraldSoft
                            : ModernAdminPalette.roseSoft,
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(
                          color: approve
                              ? ModernAdminPalette.emeraldBorder
                              : ModernAdminPalette.roseBorder,
                        ),
                      ),
                      child: Icon(
                        approve
                            ? Icons.check_circle_outline_rounded
                            : Icons.cancel_outlined,
                        color: approve
                            ? ModernAdminPalette.emeraldDark
                            : ModernAdminPalette.rose,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            approve ? 'Approve leave' : 'Reject leave',
                            style: const TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                              color: ModernAdminPalette.ink,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            approve
                                ? 'Approve leave and trigger automatic task coverage'
                                : 'Decline this request and notify the worker',
                            style: const TextStyle(
                              fontSize: 13,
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
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.subtle,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: ModernAdminPalette.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.worker,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: ModernAdminPalette.ink,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${widget.leave.title} · ${widget.leave.period}',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: ModernAdminPalette.indigoDark,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        widget.leave.reason,
                        style: const TextStyle(
                          fontSize: 13,
                          color: ModernAdminPalette.inkSecondary,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 6),
                      LeaveDocumentButton(
                        leave: widget.leave,
                        repository: widget.repository,
                      ),
                    ],
                  ),
                ),
                if (approve) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: ModernAdminPalette.indigoSoft,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(
                        color: ModernAdminPalette.indigoBorder,
                      ),
                    ),
                    child: const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.info_outline_rounded,
                          size: 18,
                          color: ModernAdminPalette.indigo,
                        ),
                        SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            'Eligible workers will cover unstarted preventive tasks at the scheduled times. Any tasks without a replacement will be flagged in Scheduled tasks.',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: ModernAdminPalette.indigoDark,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                TextFormField(
                  controller: _noteController,
                  enabled: !_busy,
                  minLines: 3,
                  maxLines: 5,
                  maxLength: 1000,
                  decoration: InputDecoration(
                    labelText: approve
                        ? 'Note (optional)'
                        : 'Reason for rejection',
                    hintText: approve
                        ? 'Optional note for the worker…'
                        : 'Explain why this leave request cannot be approved…',
                    labelStyle: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: ModernAdminPalette.inkMuted,
                    ),
                    hintStyle: const TextStyle(
                      fontSize: 13.5,
                      color: ModernAdminPalette.inkFaint,
                    ),
                    filled: true,
                    fillColor: ModernAdminPalette.subtle,
                    counterText: '',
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
                  validator: approve
                      ? null
                      : (value) => (value ?? '').trim().isEmpty
                            ? 'Please provide a reason for rejection.'
                            : null,
                ),
                if (_error case final msg?) ...[
                  const SizedBox(height: 12),
                  Container(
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
                        backgroundColor: approve
                            ? ModernAdminPalette.emerald
                            : ModernAdminPalette.rose,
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
                              approve
                                  ? Icons.check_rounded
                                  : Icons.close_rounded,
                              size: 18,
                            ),
                      label: Text(
                        _busy
                            ? (approve ? 'Approving…' : 'Rejecting…')
                            : (approve ? 'Approve leave' : 'Reject leave'),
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
