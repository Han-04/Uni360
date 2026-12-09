import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/theme/neomorphic_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/worker_calendar_dialog.dart';
import '../preventive/data/assigned_work_repository.dart' show malaysiaToday;
import 'leave_document_button.dart';
import 'worker_leave_repository.dart';

String _leaveDuration(DateTime first, DateTime last) {
  final startDay = DateTime.utc(first.year, first.month, first.day);
  final endDay = DateTime.utc(last.year, last.month, last.day);
  final days = endDay.difference(startDay).inDays + 1;
  return '$days ${days == 1 ? "day" : "days"}';
}

IconData _leaveTypeIcon(String key) => switch (key) {
  'annual' => Icons.beach_access_rounded,
  'medical' => Icons.medical_services_outlined,
  'emergency' => Icons.warning_amber_rounded,
  _ => Icons.event_note_rounded,
};

class WorkerLeaveEntry extends StatelessWidget {
  const WorkerLeaveEntry({
    super.key,
    required this.workerId,
    required this.repository,
    this.attendance,
    this.darkAppearance,
  });
  final String workerId;
  final WorkerLeaveRepository? repository;
  final Widget? attendance;
  final ValueNotifier<bool>? darkAppearance;

  Future<void> _apply(
    BuildContext context,
    WorkerLeaveRepository repository,
  ) async {
    final submitted =
        await Navigator.of(
          context,
        ).push<({String type, String period, String duration})>(
          MaterialPageRoute(
            builder: (_) => _LeaveForm(
              repository: repository,
              darkAppearance: darkAppearance,
            ),
          ),
        );
    if (submitted != null && context.mounted) {
      await _showSubmittedDialog(context, submitted);
    }
  }

  Future<void> _showSubmittedDialog(
    BuildContext context,
    ({String type, String period, String duration}) submitted,
  ) async {
    final dark =
        darkAppearance?.value ??
        Theme.of(context).brightness == Brightness.dark;
    final palette = NeomorphicPalette(dark);
    final innerBg = dark
        ? Colors.white.withValues(alpha: 0.07)
        : Colors.white.withValues(alpha: 0.62);
    final innerBorder = dark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.white.withValues(alpha: 0.9);
    const emerald = Color(0xFF10B981);

    Widget summaryRow(String label, String value) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: palette.muted,
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(
              color: palette.ink,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );

    await showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: dark ? 0.62 : 0.36),
      builder: (dialogContext) => Dialog(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: NeomorphicPanel(
            palette: palette,
            prominent: true,
            padding: const EdgeInsets.fromLTRB(22, 18, 22, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.topRight,
                  child: Material(
                    color: innerBg,
                    shape: CircleBorder(side: BorderSide(color: innerBorder)),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => Navigator.pop(dialogContext),
                      child: Padding(
                        padding: const EdgeInsets.all(7),
                        child: Icon(
                          Icons.close_rounded,
                          size: 18,
                          color: palette.muted,
                        ),
                      ),
                    ),
                  ),
                ),

                // Layered glowing emerald checkmark badge
                Center(
                  child: Container(
                    width: 68,
                    height: 68,
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: emerald.withValues(alpha: dark ? 0.2 : 0.13),
                      border: Border.all(
                        color: emerald.withValues(alpha: dark ? 0.38 : 0.26),
                        width: 1.5,
                      ),
                    ),
                    child: Container(
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFF34D399), Color(0xFF059669)],
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Color(0x4D10B981),
                            blurRadius: 12,
                            offset: Offset(0, 4),
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.check_rounded,
                        size: 30,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                Text(
                  'Leave request submitted',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: palette.ink,
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Your leave request has been sent to your administrator for review.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: palette.muted,
                    fontSize: 13,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 16),

                // Submitted details summary card
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: innerBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: innerBorder),
                  ),
                  child: Column(
                    children: [
                      summaryRow('Leave type', submitted.type),
                      const SizedBox(height: 8),
                      summaryRow('Period', submitted.period),
                      const SizedBox(height: 8),
                      summaryRow('Duration', submitted.duration),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                NeomorphicPrimaryButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  label: 'Done',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = NeomorphicPalette(
      Theme.of(context).brightness == Brightness.dark,
    );
    final dark = palette.dark;
    final innerBg = dark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.white.withValues(alpha: 0.56);
    final innerBorder = dark
        ? Colors.white.withValues(alpha: 0.1)
        : Colors.white.withValues(alpha: 0.85);
    final dividerColor = palette.muted.withValues(alpha: dark ? 0.18 : 0.14);
    final amber = dark ? const Color(0xFFFCD34D) : const Color(0xFFD97706);

    Widget menuRow({
      required IconData icon,
      required String title,
      required String subtitle,
      required Color accent,
      required VoidCallback onTap,
    }) => InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: dark ? 0.2 : 0.12),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(icon, size: 19, color: accent),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: palette.ink,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(color: palette.muted, fontSize: 12),
                  ),
                ],
              ),
            ),
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: innerBg,
                shape: BoxShape.circle,
                border: Border.all(color: innerBorder),
              ),
              child: Icon(Icons.chevron_right_rounded, size: 18, color: accent),
            ),
          ],
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: NeomorphicPanel(
        palette: palette,
        padding: const EdgeInsets.fromLTRB(12, 14, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
              child: Text(
                'ATTENDANCE & LEAVE',
                style: TextStyle(
                  color: palette.muted,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.7,
                ),
              ),
            ),
            ?attendance,
            if (repository case final leave?) ...[
              if (attendance != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Divider(height: 1, color: dividerColor),
                ),
              menuRow(
                icon: Icons.event_busy_outlined,
                title: 'Apply for leave',
                subtitle: 'Submit a new leave request',
                accent: amber,
                onTap: () => _apply(context, leave),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Divider(height: 1, color: dividerColor),
              ),
              menuRow(
                icon: Icons.history_rounded,
                title: 'Leave history',
                subtitle: 'Track approval status & notes',
                accent: palette.link,
                onTap: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => _LeaveHistory(
                      workerId: workerId,
                      repository: leave,
                      darkAppearance: darkAppearance,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LeaveHistory extends StatefulWidget {
  const _LeaveHistory({
    required this.workerId,
    required this.repository,
    required this.darkAppearance,
  });
  final String workerId;
  final WorkerLeaveRepository repository;
  final ValueNotifier<bool>? darkAppearance;

  @override
  State<_LeaveHistory> createState() => _LeaveHistoryState();
}

class _LeaveHistoryState extends State<_LeaveHistory> {
  int page = 0;
  String _filter = 'all';
  late Future<List<WorkerLeave>> _requests = _load();

  Future<List<WorkerLeave>> _load() =>
      widget.repository.list(workerId: widget.workerId, page: page);

  Future<void> _refresh() async {
    final request = _load();
    setState(() {
      _requests = request;
    });
    try {
      await request;
    } on Exception {
      /* Rendered by the request list. */
    }
  }

  @override
  Widget build(BuildContext context) => NeomorphicPage(
    title: 'Leave history',
    darkAppearance: widget.darkAppearance,
    actions: [
      IconButton(
        onPressed: _refresh,
        icon: const Icon(Icons.refresh_rounded),
        tooltip: 'Refresh leave requests',
      ),
    ],
    builder: (context, palette) {
      final dark = palette.dark;
      final pillBg = dark
          ? Colors.white.withValues(alpha: 0.08)
          : Colors.white.withValues(alpha: 0.65);
      final innerBorder = dark
          ? Colors.white.withValues(alpha: 0.1)
          : Colors.white.withValues(alpha: 0.85);
      final softSurface = dark
          ? Colors.white.withValues(alpha: 0.06)
          : Colors.white.withValues(alpha: 0.56);
      final accent = dark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB);
      final accentSoft = dark
          ? const Color(0x2B3B82F6)
          : const Color(0xFFEFF6FF);
      final accentBorder = dark
          ? const Color(0x4D60A5FA)
          : const Color(0xFFBFDBFE);

      Widget filterPill({
        required String key,
        required String label,
        required int count,
      }) {
        final selected = _filter == key;
        return Material(
          color: selected ? accent : pillBg,
          borderRadius: BorderRadius.circular(999),
          child: InkWell(
            onTap: () => setState(() => _filter = key),
            borderRadius: BorderRadius.circular(999),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: selected ? accent : innerBorder,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      color: selected ? Colors.white : palette.ink,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1.5,
                    ),
                    decoration: BoxDecoration(
                      color: selected
                          ? Colors.white.withValues(alpha: 0.22)
                          : softSurface,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '$count',
                      style: TextStyle(
                        color: selected ? Colors.white : palette.muted,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }

      return FutureBuilder(
        future: _requests,
        builder: (context, snapshot) {
          final rows = snapshot.data ?? const <WorkerLeave>[];
          final visiblePage = rows.take(25).toList();
          final pendingCount = visiblePage
              .where((r) => r.status != 'approved' && r.status != 'rejected')
              .length;
          final approvedCount = visiblePage
              .where((r) => r.status == 'approved')
              .length;
          final rejectedCount = visiblePage
              .where((r) => r.status == 'rejected')
              .length;
          final filtered = switch (_filter) {
            'pending' => visiblePage
                .where((r) => r.status != 'approved' && r.status != 'rejected')
                .toList(),
            'approved' => visiblePage
                .where((r) => r.status == 'approved')
                .toList(),
            'rejected' => visiblePage
                .where((r) => r.status == 'rejected')
                .toList(),
            _ => visiblePage,
          };

          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              children: [
                if (snapshot.connectionState != ConnectionState.done)
                  NeomorphicPanel(
                    palette: palette,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 28,
                    ),
                    child: Column(
                      children: [
                        SizedBox(
                          width: 28,
                          height: 28,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.8,
                            color: accent,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Loading leave requests…',
                          style: TextStyle(
                            color: palette.muted,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  )
                else if (snapshot.hasError)
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: dark
                          ? const Color(0x33EF4444)
                          : const Color(0xFFFEF2F2),
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: const Color(0xFFEF4444).withValues(alpha: 0.35),
                      ),
                    ),
                    child: Column(
                      children: [
                        const Icon(
                          Icons.error_outline_rounded,
                          size: 30,
                          color: Color(0xFFEF4444),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Could not load leave requests. Refresh to try again.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: dark
                                ? const Color(0xFFFCA5A5)
                                : const Color(0xFFB91C1C),
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 12),
                        FilledButton.tonalIcon(
                          onPressed: _refresh,
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: const Text('Try again'),
                        ),
                      ],
                    ),
                  )
                else if (rows.isEmpty)
                  NeomorphicPanel(
                    palette: palette,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 34,
                    ),
                    child: Column(
                      children: [
                        Container(
                          width: 60,
                          height: 60,
                          decoration: BoxDecoration(
                            color: accentSoft,
                            shape: BoxShape.circle,
                            border: Border.all(color: accentBorder),
                          ),
                          child: Icon(
                            Icons.event_note_outlined,
                            size: 28,
                            color: accent,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          'You have no leave requests.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: palette.ink,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Submitted requests, approval statuses, and reviewer notes will appear here.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: palette.muted,
                            fontSize: 13,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  )
                else ...[
                  // Filter bar
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Row(
                      children: [
                        filterPill(
                          key: 'all',
                          label: 'All',
                          count: visiblePage.length,
                        ),
                        const SizedBox(width: 8),
                        filterPill(
                          key: 'pending',
                          label: 'Pending',
                          count: pendingCount,
                        ),
                        const SizedBox(width: 8),
                        filterPill(
                          key: 'approved',
                          label: 'Approved',
                          count: approvedCount,
                        ),
                        const SizedBox(width: 8),
                        filterPill(
                          key: 'rejected',
                          label: 'Rejected',
                          count: rejectedCount,
                        ),
                      ],
                    ),
                  ),
                  if (filtered.isEmpty)
                    NeomorphicPanel(
                      palette: palette,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 28,
                      ),
                      child: Column(
                        children: [
                          Icon(
                            Icons.filter_list_off_rounded,
                            size: 30,
                            color: palette.muted,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'No $_filter leave requests on this page.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: palette.ink,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextButton(
                            onPressed: () => setState(() => _filter = 'all'),
                            child: const Text('Show all requests'),
                          ),
                        ],
                      ),
                    )
                  else
                    for (final leave in filtered)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _LeaveHistoryCard(
                          leave: leave,
                          repository: widget.repository,
                          palette: palette,
                          innerBorder: innerBorder,
                          softSurface: softSurface,
                          accent: accent,
                          accentSoft: accentSoft,
                          accentBorder: accentBorder,
                        ),
                      ),
                ],
                if (page > 0 || rows.length > 25) ...[
                  const SizedBox(height: 4),
                  NeomorphicPanel(
                    palette: palette,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        TextButton.icon(
                          onPressed: page > 0
                              ? () {
                                  page--;
                                  _filter = 'all';
                                  _refresh();
                                }
                              : null,
                          icon: const Icon(Icons.chevron_left_rounded, size: 18),
                          label: const Text('Previous'),
                        ),
                        Expanded(
                          child: Text(
                            'Page ${page + 1}',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: palette.muted,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: rows.length > 25
                              ? () {
                                  page++;
                                  _filter = 'all';
                                  _refresh();
                                }
                              : null,
                          iconAlignment: IconAlignment.end,
                          icon: const Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                          ),
                          label: const Text('Next'),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      );
    },
  );
}

class _LeaveHistoryCard extends StatelessWidget {
  const _LeaveHistoryCard({
    required this.leave,
    required this.repository,
    required this.palette,
    required this.innerBorder,
    required this.softSurface,
    required this.accent,
    required this.accentSoft,
    required this.accentBorder,
  });

  final WorkerLeave leave;
  final WorkerLeaveRepository repository;
  final NeomorphicPalette palette;
  final Color innerBorder;
  final Color softSurface;
  final Color accent;
  final Color accentSoft;
  final Color accentBorder;

  @override
  Widget build(BuildContext context) {
    final dark = palette.dark;
    final statusAccent = switch (leave.status) {
      'approved' => const Color(0xFF10B981),
      'rejected' => const Color(0xFFEF4444),
      _ => const Color(0xFFF59E0B),
    };
    final noteBg = switch (leave.status) {
      'approved' => dark ? const Color(0x2410B981) : const Color(0xFFECFDF5),
      'rejected' => dark ? const Color(0x24EF4444) : const Color(0xFFFEF2F2),
      _ => softSurface,
    };
    final noteBorder = switch (leave.status) {
      'approved' => const Color(0xFF10B981).withValues(alpha: 0.3),
      'rejected' => const Color(0xFFEF4444).withValues(alpha: 0.3),
      _ => innerBorder,
    };
    final dateRange = leave.first == leave.last
        ? dateLabel(leave.first)
        : '${dateLabel(leave.first)} – ${dateLabel(leave.last)}';

    return NeomorphicPanel(
      palette: palette,
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 4, color: statusAccent),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 15, 16, 15),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Header: icon + title + status badge
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: statusAccent.withValues(
                                alpha: dark ? 0.18 : 0.12,
                              ),
                              borderRadius: BorderRadius.circular(11),
                            ),
                            child: Icon(
                              _leaveTypeIcon(leave.kind),
                              size: 19,
                              color: statusAccent,
                            ),
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  leave.title,
                                  style: TextStyle(
                                    color: palette.ink,
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Requested ${dateLabel(leave.requestedAt)}',
                                  style: TextStyle(
                                    color: palette.muted,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          _LeaveStatus(leave: leave, dark: dark),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // Date range + duration pill
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: softSurface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: innerBorder),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.date_range_rounded,
                              size: 16,
                              color: accent,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                dateRange,
                                style: TextStyle(
                                  color: palette.ink,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 3.5,
                              ),
                              decoration: BoxDecoration(
                                color: accentSoft,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: accentBorder),
                              ),
                              child: Text(
                                _leaveDuration(leave.first, leave.last),
                                style: TextStyle(
                                  color: accent,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Reason
                      Text(
                        'REASON',
                        style: TextStyle(
                          color: palette.muted,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        leave.reason,
                        style: TextStyle(
                          color: palette.ink.withValues(alpha: 0.9),
                          fontSize: 13.5,
                          height: 1.45,
                        ),
                      ),

                      if (leave.documentPath != null &&
                          leave.documentName != null) ...[
                        const SizedBox(height: 12),
                        LeaveDocumentButton(
                          leave: leave,
                          repository: repository,
                        ),
                      ],

                      if (leave.note case final note?) ...[
                        const SizedBox(height: 12),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: noteBg,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: noteBorder),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.rate_review_outlined,
                                size: 16,
                                color: statusAccent,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Review note · $note',
                                  style: TextStyle(
                                    color: palette.ink,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    height: 1.4,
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
            ],
          ),
        ),
      ),
    );
  }
}

class _LeaveStatus extends StatelessWidget {
  const _LeaveStatus({required this.leave, required this.dark});

  final WorkerLeave leave;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final (background, foreground, dotColor) = switch (leave.status) {
      'approved' => (
        dark ? const Color(0x3310B981) : const Color(0xFFECFDF5),
        dark ? const Color(0xFF6EE7B7) : const Color(0xFF047857),
        const Color(0xFF10B981),
      ),
      'rejected' => (
        dark ? const Color(0x33EF4444) : const Color(0xFFFEF2F2),
        dark ? const Color(0xFFFCA5A5) : const Color(0xFFB91C1C),
        const Color(0xFFEF4444),
      ),
      _ => (
        dark ? const Color(0x33F59E0B) : const Color(0xFFFFFBEB),
        dark ? const Color(0xFFFCD34D) : const Color(0xFFB45309),
        const Color(0xFFF59E0B),
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: dotColor.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            leave.statusOn(malaysiaToday()),
            style: TextStyle(
              color: foreground,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _LeaveForm extends StatefulWidget {
  const _LeaveForm({required this.repository, required this.darkAppearance});
  final WorkerLeaveRepository repository;
  final ValueNotifier<bool>? darkAppearance;

  @override
  State<_LeaveForm> createState() => _LeaveFormState();
}

class _LeaveFormState extends State<_LeaveForm> {
  final _form = GlobalKey<FormState>();
  final _reason = TextEditingController();
  String? _kind, _error;
  DateTime? _first, _last;
  LeaveDocument? _document;
  bool _picking = false;
  bool _saving = false;

  String? get _selectedDuration {
    final first = _first;
    final last = _last;
    if (first == null || last == null) return null;
    return _leaveDuration(first, last);
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _pick(
    BuildContext context,
    NeomorphicPalette palette, {
    required bool start,
  }) async {
    final now = malaysiaToday();
    final minimum = start ? now : _first ?? now;
    final maximum = start
        ? DateTime(now.year + 1, now.month, now.day)
        : minimum.add(const Duration(days: 365));
    final current = (start ? _first : _last) ?? minimum;
    final selectedDate = current.isBefore(minimum) || current.isAfter(maximum)
        ? minimum
        : current;
    final startColor = palette.dark
        ? const Color(0xFF34D399)
        : const Color(0xFF059669);
    final markers = <DateTime, ({Color color, String label})>{
      if (!start && _first != null)
        DateUtils.dateOnly(_first!): (color: startColor, label: 'Start date'),
      if (start && _last != null)
        DateUtils.dateOnly(_last!): (color: palette.link, label: 'End date'),
    };

    final date = await showDialog<DateTime>(
      context: context,
      builder: (_) => WorkerCalendarDialog(
        title: start ? 'Select start date' : 'Select end date',
        today: now,
        selected: selectedDate,
        firstDate: minimum,
        lastDate: maximum,
        palette: palette,
        markers: markers,
        footer: Wrap(
          alignment: WrapAlignment.center,
          spacing: 14,
          runSpacing: 6,
          children: [
            if (!start && _first != null)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.circle, size: 8, color: startColor),
                  const SizedBox(width: 6),
                  Text(
                    'Start · ${dateLabel(_first!)}',
                    style: TextStyle(
                      color: palette.ink,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            if (start && _last != null)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.circle, size: 8, color: palette.link),
                  const SizedBox(width: 6),
                  Text(
                    'End · ${dateLabel(_last!)}',
                    style: TextStyle(
                      color: palette.ink,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.schedule_rounded, size: 13, color: palette.muted),
                const SizedBox(width: 5),
                Text(
                  'Malaysia time',
                  style: TextStyle(
                    color: palette.muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    if (date == null || !mounted) return;
    setState(() {
      if (start) {
        _first = date;
        if (_last == null ||
            _last!.isBefore(date) ||
            _last!.difference(date).inDays > 365) {
          _last = date;
        }
      } else {
        _last = date;
      }
    });
  }

  Future<void> _submit() async {
    if (_saving || _picking || !_form.currentState!.validate()) return;
    final first = _first;
    final last = _last;
    if (first == null || last == null) {
      setState(() => _error = 'Choose a start and end date.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repository.submit(
        _kind!,
        first,
        last,
        _reason.text.trim(),
        document: _document,
      );
      if (mounted) {
        final period = first == last
            ? dateLabel(first)
            : '${dateLabel(first)} – ${dateLabel(last)}';
        Navigator.pop(context, (
          type: leaveTypes[_kind!] ?? 'Leave',
          period: period,
          duration: _leaveDuration(first, last),
        ));
      }
    } on PostgrestException catch (error) {
      if (mounted) {
        setState(
          () => _error = error.code == '23514'
              ? error.message
              : 'Could not submit your request. Try again.',
        );
      }
    } on Exception {
      if (mounted) {
        setState(() => _error = 'Could not submit your request. Try again.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickDocument() async {
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'PDF or photo',
            extensions: ['pdf', 'jpg', 'jpeg', 'png', 'webp'],
            mimeTypes: [
              'application/pdf',
              'image/jpeg',
              'image/png',
              'image/webp',
            ],
            uniformTypeIdentifiers: [
              'com.adobe.pdf',
              'public.jpeg',
              'public.png',
              'org.webmproject.webp',
            ],
          ),
        ],
      );
      if (file == null || !mounted) return;
      if (await file.length() > LeaveDocument.maxBytes) {
        throw const FormatException('Choose one PDF or photo up to 10 MB.');
      }
      final document = LeaveDocument(file.name, await file.readAsBytes());
      if (mounted) setState(() => _document = document);
    } on FormatException {
      if (mounted) {
        setState(
          () => _error = 'Choose one PDF, JPG, PNG or WebP file up to 10 MB.',
        );
      }
    } on Exception {
      if (mounted) {
        setState(() => _error = 'Could not open the file. Try again.');
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  String _formatBytes(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    final kb = (bytes / 1024).ceil();
    return '$kb KB';
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: NeomorphicPage(
      title: 'Apply for leave',
      darkAppearance: widget.darkAppearance,
      builder: (context, palette) {
        final dark = palette.dark;
        final dropdownBg = dark ? const Color(0xFF172235) : Colors.white;
        final cardBorder = dark
            ? Colors.white.withValues(alpha: 0.14)
            : const Color(0xFFD5E1F6);
        final softSurface = dark
            ? Colors.white.withValues(alpha: 0.06)
            : Colors.white.withValues(alpha: 0.62);
        final accent = dark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB);
        final accentSoft = dark
            ? const Color(0x2B3B82F6)
            : const Color(0xFFEFF6FF);
        final accentBorder = dark
            ? const Color(0x4D60A5FA)
            : const Color(0xFFBFDBFE);

        InputDecoration fieldDecoration({
          required String hintText,
          Widget? prefixIcon,
        }) => InputDecoration(
          hintText: hintText,
          hintStyle: TextStyle(color: palette.muted, fontSize: 14),
          prefixIcon: prefixIcon,
          filled: true,
          fillColor: softSurface,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 14,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: cardBorder),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: cardBorder),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: accent, width: 1.5),
          ),
          errorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFFEF4444)),
          ),
          focusedErrorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFFEF4444), width: 1.5),
          ),
        );

        Widget sectionLabel(String text, {Widget? trailing}) => Row(
          children: [
            Text(
              text,
              style: TextStyle(
                color: palette.muted,
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.6,
              ),
            ),
            const Spacer(),
            ?trailing,
          ],
        );

        return Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            children: [
              // Review notice banner
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: accentSoft,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: accentBorder),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline_rounded, size: 18, color: accent),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Your administrator will review this request. Dates use Malaysia time.',
                        style: TextStyle(
                          color: palette.ink,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Leave details card (frosted NeomorphicPanel)
              NeomorphicPanel(
                palette: palette,
                prominent: true,
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: accentSoft,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            Icons.event_busy_rounded,
                            size: 20,
                            color: accent,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Leave details',
                                style: TextStyle(
                                  color: palette.ink,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Choose leave type, dates, and reason',
                                style: TextStyle(
                                  color: palette.muted,
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),

                    sectionLabel('LEAVE TYPE'),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: _kind,
                      dropdownColor: dropdownBg,
                      borderRadius: BorderRadius.circular(16),
                      icon: Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: palette.muted,
                      ),
                      hint: Text(
                        'Select leave type',
                        style: TextStyle(
                          color: dark
                              ? const Color(0xFF94A3B8)
                              : palette.muted,
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      style: TextStyle(
                        color: palette.ink,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                      ),
                      decoration: fieldDecoration(
                        hintText: '',
                      ).copyWith(hintText: null),
                      isExpanded: true,
                      items: [
                        for (final type in leaveTypes.entries)
                          DropdownMenuItem(
                            value: type.key,
                            child: Row(
                              children: [
                                Icon(
                                  _leaveTypeIcon(type.key),
                                  size: 18,
                                  color: accent,
                                ),
                                const SizedBox(width: 10),
                                Flexible(
                                  child: Text(
                                    type.value,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: palette.ink,
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                      validator: (value) =>
                          value == null ? 'Choose a leave type.' : null,
                      onChanged: _saving
                          ? null
                          : (value) => setState(() => _kind = value),
                    ),
                    const SizedBox(height: 18),

                    sectionLabel(
                      'LEAVE PERIOD',
                      trailing: _selectedDuration == null
                          ? null
                          : Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: accentSoft,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: accentBorder),
                              ),
                              child: Text(
                                _selectedDuration!,
                                style: TextStyle(
                                  color: accent,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: _DatePickerTile(
                            palette: palette,
                            softSurface: softSurface,
                            cardBorder: cardBorder,
                            accent: accent,
                            accentSoft: accentSoft,
                            accentBorder: accentBorder,
                            placeholder: 'Start date',
                            selectedPrefix: 'Starts ·',
                            date: _first,
                            enabled: !_saving,
                            disabledHint: 'Tap to choose',
                            onTap: () => _pick(context, palette, start: true),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _DatePickerTile(
                            palette: palette,
                            softSurface: softSurface,
                            cardBorder: cardBorder,
                            accent: accent,
                            accentSoft: accentSoft,
                            accentBorder: accentBorder,
                            placeholder: 'End date',
                            selectedPrefix: 'Ends ·',
                            date: _last,
                            enabled: !_saving && _first != null,
                            disabledHint: 'Pick start first',
                            onTap: () => _pick(context, palette, start: false),
                          ),
                        ),
                      ],
                    ),
                    if (_selectedDuration case final duration?) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: accentSoft,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: accentBorder),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.schedule_rounded,
                              size: 16,
                              color: accent,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'You are applying for $duration of leave.',
                                style: TextStyle(
                                  color: accent,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 18),

                    sectionLabel('REASON'),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: _reason,
                      enabled: !_saving,
                      maxLines: 4,
                      maxLength: 1000,
                      style: TextStyle(
                        color: palette.ink,
                        fontSize: 14.5,
                        height: 1.4,
                      ),
                      decoration: fieldDecoration(
                        hintText:
                            'Briefly explain the reason for your leave…',
                      ).copyWith(
                        counterStyle: TextStyle(
                          color: palette.muted,
                          fontSize: 11.5,
                        ),
                      ),
                      validator: (value) => (value?.trim().isEmpty ?? true)
                          ? 'Enter a reason for your leave.'
                          : null,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Supporting document card (frosted NeomorphicPanel)
              NeomorphicPanel(
                palette: palette,
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: accentSoft,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            Icons.attach_file_rounded,
                            size: 20,
                            color: accent,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Supporting document (optional)',
                                style: TextStyle(
                                  color: palette.ink,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'One PDF or photo, up to 10 MB.',
                                style: TextStyle(
                                  color: palette.muted,
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (_document case final doc?) ...[
                      Container(
                        padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
                        decoration: BoxDecoration(
                          color: softSurface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: accentBorder),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: accentSoft,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                doc.extension == 'pdf'
                                    ? Icons.picture_as_pdf_rounded
                                    : Icons.image_outlined,
                                size: 20,
                                color: accent,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    doc.name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: palette.ink,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${doc.extension.toUpperCase()} · ${_formatBytes(doc.bytes.length)}',
                                    style: TextStyle(
                                      color: palette.muted,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Remove supporting document',
                              onPressed: _saving || _picking
                                  ? null
                                  : () => setState(() => _document = null),
                              icon: Icon(
                                Icons.close_rounded,
                                size: 19,
                                color: palette.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 44,
                        child: OutlinedButton.icon(
                          onPressed: _saving || _picking ? null : _pickDocument,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: accent,
                            side: BorderSide(color: accentBorder),
                            backgroundColor: accentSoft.withValues(alpha: 0.55),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            textStyle: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                          label: const Text('Replace supporting document'),
                        ),
                      ),
                    ] else
                      Material(
                        color: softSurface,
                        borderRadius: BorderRadius.circular(16),
                        child: InkWell(
                          onTap: _saving || _picking ? null : _pickDocument,
                          borderRadius: BorderRadius.circular(16),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 18,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: accentBorder,
                                width: 1.2,
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 42,
                                  height: 42,
                                  decoration: BoxDecoration(
                                    color: accentSoft,
                                    shape: BoxShape.circle,
                                  ),
                                  child: _picking
                                      ? Padding(
                                          padding: const EdgeInsets.all(11),
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2.2,
                                            color: accent,
                                          ),
                                        )
                                      : Icon(
                                          Icons.upload_file_rounded,
                                          size: 21,
                                          color: accent,
                                        ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Attach supporting document',
                                        style: TextStyle(
                                          color: accent,
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'MC, clinic slip, or letter (PDF, JPG, PNG)',
                                        style: TextStyle(
                                          color: palette.muted,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  color: accent,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),

              if (_error case final error?) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: dark
                        ? const Color(0x33EF4444)
                        : const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: const Color(0xFFEF4444).withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.error_outline_rounded,
                        size: 19,
                        color: Color(0xFFEF4444),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          error,
                          style: TextStyle(
                            color: dark
                                ? const Color(0xFFFCA5A5)
                                : const Color(0xFFB91C1C),
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 18),

              // Keep existing Submit Request button design
              NeomorphicPrimaryButton(
                onPressed: _saving || _picking ? null : _submit,
                icon: Icons.send_outlined,
                label: _saving ? 'Submitting…' : 'Submit request',
              ),
            ],
          ),
        );
      },
    ),
  );
}

class _DatePickerTile extends StatelessWidget {
  const _DatePickerTile({
    required this.palette,
    required this.softSurface,
    required this.cardBorder,
    required this.accent,
    required this.accentSoft,
    required this.accentBorder,
    required this.placeholder,
    required this.selectedPrefix,
    required this.date,
    required this.enabled,
    required this.disabledHint,
    required this.onTap,
  });

  final NeomorphicPalette palette;
  final Color softSurface;
  final Color cardBorder;
  final Color accent;
  final Color accentSoft;
  final Color accentBorder;
  final String placeholder;
  final String selectedPrefix;
  final DateTime? date;
  final bool enabled;
  final String disabledHint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final selected = date != null;
    final bg = selected ? accentSoft.withValues(alpha: 0.55) : softSurface;
    final border = selected ? accentBorder : cardBorder;
    return Opacity(
      opacity: enabled ? 1 : 0.52,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: border, width: selected ? 1.3 : 1),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.calendar_today_rounded,
                      size: 14,
                      color: selected || enabled ? accent : palette.muted,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        selected ? selectedPrefix : placeholder,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: selected
                              ? accent
                              : (enabled ? palette.ink : palette.muted),
                          fontSize: selected ? 11.5 : 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  selected
                      ? dateLabel(date!)
                      : (enabled ? 'Tap to select' : disabledHint),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: selected ? palette.ink : palette.muted,
                    fontSize: selected ? 14 : 12,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
