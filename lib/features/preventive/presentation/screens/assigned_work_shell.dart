import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';

import '../../../../core/widgets/curved_back_button.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/neomorphic_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/common.dart';
import '../../../../shared/account/account_controller.dart';
import '../../../../shared/account/presentation/account_profile_screen.dart';
import '../../../corrective/corrective_repository.dart';
import '../../data/assigned_work_repository.dart';
import '../../data/preventive_alert_repository.dart';
import '../../../workforce/worker_profile_repository.dart';
import '../widgets/assigned_work_status_badge.dart';
import 'assigned_work_details.dart';
import 'notification_details.dart';
import 'work_calendar.dart';

class AssignedWorkShell extends StatefulWidget {
  const AssignedWorkShell({
    super.key,
    required this.accounts,
    required this.darkAppearance,
    required this.workerId,
    required this.load,
    this.actions,
    this.loadPatrolRoster,
    this.corrective,
    this.alerts,
    this.workforceDetails,
    this.loadWorkerProfile,
    this.workerStatus,
  });

  final AccountController accounts;
  final ValueNotifier<bool> darkAppearance;
  final String workerId;
  final AssignedWorkLoader load;
  final AssignedWorkActions? actions;
  final PatrolRosterLoader? loadPatrolRoster;
  final CorrectiveRepository? corrective;
  final PreventiveAlertRepository? alerts;
  final Widget? workforceDetails, workerStatus;
  final WorkerProfileLoader? loadWorkerProfile;

  @override
  State<AssignedWorkShell> createState() => _AssignedWorkShellState();
}

class _AssignedWorkShellState extends State<AssignedWorkShell>
    with WidgetsBindingObserver {
  int _tab = 0;
  int _beforeNotifications = 0;
  DateTime? _selected;
  late Future<List<AssignedWork>> _orders;
  Future<List<PatrolRosterDay>>? _patrolRoster;
  List<PreventiveAlert> _alerts = [];
  bool _alertsLoading = false, _alertsError = false;
  bool _unreadAlertsOnly = false;
  bool _markingAllRead = false;
  int _alertRequest = 0;
  Timer? _alertTimer;
  Timer? _dayRefresh;
  DateTime _today = malaysiaToday();
  DateTime? get _date => _tab == 0 ? malaysiaToday() : _selected;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _orders = widget.load(widget.workerId, _date);
    _dayRefresh = Timer.periodic(const Duration(minutes: 1), (_) {
      final today = malaysiaToday();
      if (today == _today) return;
      _today = today;
      if (_tab == 0) {
        unawaited(_reload());
      } else {
        setState(() {});
      }
    });
    if (widget.alerts != null) {
      _reloadAlerts();
      _alertTimer = Timer.periodic(
        const Duration(seconds: 30),
        (_) => _reloadAlerts(),
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _alertTimer?.cancel();
    _dayRefresh?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        widget.accounts.account?.id == widget.workerId) {
      if (_tab < 2) _reload();
      _reloadAlerts();
    }
  }

  Future<void> _reload() async {
    final request = widget.load(widget.workerId, _date);
    setState(() {
      _orders = request;
      if (_tab == 1) _patrolRoster = widget.loadPatrolRoster?.call();
    });
    try {
      await request;
    } catch (_) {
      // The task list renders the error and offers a retry.
    }
  }

  Widget _weeklyPatrolRoster(NeomorphicPalette palette) {
    if (_patrolRoster == null) return const SizedBox.shrink();
    return FutureBuilder<List<PatrolRosterDay>>(
      future: _patrolRoster,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: Text(
              'Could not load the security roster. Pull down to retry.',
            ),
          );
        }
        final days = snapshot.data;
        if (days == null || days.isEmpty) return const SizedBox.shrink();
        final localizations = MaterialLocalizations.of(context);
        String clock(DateTime point) => localizations.formatTimeOfDay(
          TimeOfDay.fromDateTime(malaysiaTime(point)),
        );
        return Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: NeomorphicPanel(
            palette: palette,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionHeading('Weekly security roster'),
                Text('Malaysia time', style: TextStyle(color: palette.muted)),
                for (final day in days)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(localizations.formatMediumDate(day.date)),
                        ),
                        Expanded(
                          child:
                              day.status == 'On duty' &&
                                  day.starts != null &&
                                  day.ends != null
                              ? Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${clock(day.starts!)} – ${clock(day.ends!)}',
                                    ),
                                    if (day.breakStarts case final start?)
                                      Text(
                                        'Break ${clock(start)} – ${clock(start.add(const Duration(hours: 1)))}',
                                        style: TextStyle(color: palette.muted),
                                      ),
                                  ],
                                )
                              : Text(day.status),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _selectTab(int index) {
    if (index == 2 && _tab != 2) _beforeNotifications = _tab;
    setState(() => _tab = index);
    if (index < 2) _reload();
    if (index == 2) _reloadAlerts();
  }

  Future<void> _reloadAlerts() async {
    final repository = widget.alerts;
    if (repository == null || widget.accounts.account?.id != widget.workerId) {
      return;
    }
    final current = ++_alertRequest;
    if (_alerts.isEmpty) setState(() => _alertsLoading = true);
    try {
      final rows = await repository.load(widget.workerId);
      if (mounted && current == _alertRequest) {
        setState(() {
          _alerts = rows;
          _alertsError = false;
          _alertsLoading = false;
        });
      }
    } on Exception {
      if (mounted && current == _alertRequest) {
        setState(() {
          _alertsError = true;
          _alertsLoading = false;
        });
      }
    }
  }

  Future<void> _read(PreventiveAlert alert) async {
    try {
      await widget.alerts!.markRead(widget.workerId, alert.id);
      if (mounted) await _reloadAlerts();
    } on Exception {
      if (mounted) {
        showMessage(
          context,
          'Could not mark this notification as read. Try again.',
        );
      }
    }
  }

  Future<void> _openNotification(PreventiveAlert alert) async {
    widget.accounts.touch();
    final route = Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => NotificationDetails(
          notification: alert,
          darkAppearance: widget.darkAppearance,
        ),
      ),
    );
    if (!alert.read) unawaited(_read(alert));
    await route;
  }

  Future<void> _markAllAlertsRead() async {
    final repository = widget.alerts;
    if (repository == null || _markingAllRead) return;
    final unread = _alerts.where((a) => !a.read).toList();
    if (unread.isEmpty) return;
    setState(() => _markingAllRead = true);
    try {
      await Future.wait([
        for (final alert in unread) repository.markRead(widget.workerId, alert.id),
      ]);
      if (mounted) await _reloadAlerts();
    } on Exception {
      if (mounted) {
        showMessage(
          context,
          'Could not mark all notifications as read. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _markingAllRead = false);
    }
  }

  ({IconData icon, Color color, Color bg, String tag}) _alertStyle(
    PreventiveAlert alert,
    bool dark,
  ) {
    final lower = '${alert.title} ${alert.message}'.toLowerCase();
    if (lower.contains('overdue') || lower.contains('reminder')) {
      return (
        icon: Icons.warning_amber_rounded,
        color: dark ? const Color(0xFFFCA5A5) : const Color(0xFFDC2626),
        bg: dark ? const Color(0x33EF4444) : const Color(0xFFFEF2F2),
        tag: 'Overdue',
      );
    }
    if (lower.contains('approved')) {
      return (
        icon: Icons.check_circle_outline_rounded,
        color: dark ? const Color(0xFF6EE7B7) : const Color(0xFF059669),
        bg: dark ? const Color(0x3310B981) : const Color(0xFFECFDF5),
        tag: 'Approved',
      );
    }
    if (lower.contains('returned') || lower.contains('changes')) {
      return (
        icon: Icons.undo_rounded,
        color: dark ? const Color(0xFFFCD34D) : const Color(0xFFD97706),
        bg: dark ? const Color(0x33F59E0B) : const Color(0xFFFFFBEB),
        tag: 'Action needed',
      );
    }
    if (lower.contains('rejected')) {
      return (
        icon: Icons.cancel_outlined,
        color: dark ? const Color(0xFFFCA5A5) : const Color(0xFFDC2626),
        bg: dark ? const Color(0x33EF4444) : const Color(0xFFFEF2F2),
        tag: 'Declined',
      );
    }
    if (lower.contains('leave')) {
      return (
        icon: Icons.event_note_outlined,
        color: dark ? const Color(0xFFA5B4FC) : const Color(0xFF4F46E5),
        bg: dark ? const Color(0x334F46E5) : const Color(0xFFEEF2FF),
        tag: 'Leave',
      );
    }
    return (
      icon: Icons.assignment_outlined,
      color: dark ? const Color(0xFF93C5FD) : const Color(0xFF2563EB),
      bg: dark ? const Color(0x333B82F6) : const Color(0xFFEFF6FF),
      tag: 'Task',
    );
  }

  Widget _notifications(BuildContext context, NeomorphicPalette palette) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final unreadCount = _alerts.where((a) => !a.read).length;
    final visible = _unreadAlertsOnly
        ? _alerts.where((a) => !a.read).toList()
        : _alerts;
    final today = malaysiaToday();
    final todayAlerts = <PreventiveAlert>[];
    final earlierAlerts = <PreventiveAlert>[];
    for (final alert in visible) {
      final t = malaysiaTime(alert.createdAt);
      if (t.year == today.year &&
          t.month == today.month &&
          t.day == today.day) {
        todayAlerts.add(alert);
      } else {
        earlierAlerts.add(alert);
      }
    }

    return RefreshIndicator(
      color: palette.link,
      onRefresh: _reloadAlerts,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (_alertsLoading || _alertsError || _alerts.isNotEmpty)
            SliverPadding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 96 + bottom),
              sliver: SliverList.list(
                children: [
                  if (_alertsLoading)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(
                          color: palette.link,
                          semanticsLabel: 'Loading notifications',
                        ),
                      ),
                    ),
                  if (_alertsError)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: palette.dark
                              ? const Color(0xFF2A1D24)
                              : const Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: palette.dark
                                ? const Color(0x55EF4444)
                                : const Color(0xFFFECACA),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.info_outline_rounded,
                              size: 20,
                              color: Color(0xFFEF4444),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Could not refresh notifications. Pull down to try again.',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: palette.dark
                                      ? const Color(0xFFFCA5A5)
                                      : const Color(0xFFB91C1C),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (_alerts.isNotEmpty) ...[
                    // Filter bar + Mark all read
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          NeomorphicPanel(
                            palette: palette,
                            padding: const EdgeInsets.all(4),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _alertFilterPill(
                                  label: 'All (${_alerts.length})',
                                  selected: !_unreadAlertsOnly,
                                  palette: palette,
                                  onTap: () =>
                                      setState(() => _unreadAlertsOnly = false),
                                ),
                                _alertFilterPill(
                                  label: 'Unread ($unreadCount)',
                                  selected: _unreadAlertsOnly,
                                  palette: palette,
                                  onTap: () =>
                                      setState(() => _unreadAlertsOnly = true),
                                ),
                              ],
                            ),
                          ),
                          if (unreadCount > 0)
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                foregroundColor: palette.link,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 8,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              onPressed: _markingAllRead
                                  ? null
                                  : _markAllAlertsRead,
                              icon: Icon(
                                _markingAllRead
                                    ? Icons.hourglass_top_rounded
                                    : Icons.done_all_rounded,
                                size: 17,
                              ),
                              label: const Text(
                                'Mark read',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (visible.isEmpty)
                      NeomorphicPanel(
                        palette: palette,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 34,
                        ),
                        child: Column(
                          children: [
                            Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: palette.dark
                                    ? const Color(0x3310B981)
                                    : const Color(0xFFECFDF5),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Icon(
                                Icons.mark_email_read_outlined,
                                color: palette.dark
                                    ? const Color(0xFF6EE7B7)
                                    : const Color(0xFF059669),
                                size: 24,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'All caught up',
                              style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w800,
                                color: palette.ink,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'You have no unread notifications.',
                              style: TextStyle(
                                fontSize: 13,
                                color: palette.muted,
                              ),
                            ),
                          ],
                        ),
                      )
                    else ...[
                      if (todayAlerts.isNotEmpty) ...[
                        _alertSectionHeader(
                          'Today',
                          todayAlerts.length,
                          palette,
                        ),
                        for (final alert in todayAlerts)
                          _notificationCard(alert, palette),
                      ],
                      if (earlierAlerts.isNotEmpty) ...[
                        if (todayAlerts.isNotEmpty) const SizedBox(height: 6),
                        _alertSectionHeader(
                          todayAlerts.isEmpty ? 'Notifications' : 'Earlier',
                          earlierAlerts.length,
                          palette,
                        ),
                        for (final alert in earlierAlerts)
                          _notificationCard(alert, palette),
                      ],
                    ],
                  ],
                ],
              ),
            )
          else
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(18, 14, 18, 96 + bottom),
                child: Center(
                  child: NeomorphicPanel(
                    palette: palette,
                    prominent: true,
                    padding: EdgeInsets.zero,
                    child: EmptyState(
                      title: 'No notifications yet',
                      message:
                          'Your notifications will appear here as soon as you receive them.',
                      messageColor: palette.muted,
                      illustration: const Image(
                        image: AssetImage(
                          'assets/notifications/empty-mailbox.png',
                        ),
                        width: 104,
                        height: 120,
                        excludeFromSemantics: true,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _alertFilterPill({
    required String label,
    required bool selected,
    required NeomorphicPalette palette,
    required VoidCallback onTap,
  }) => InkWell(
    borderRadius: BorderRadius.circular(18),
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
      decoration: BoxDecoration(
        color: selected
            ? (palette.dark ? const Color(0xFF2563EB) : const Color(0xFF1D4ED8))
            : Colors.transparent,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: selected ? Colors.white : palette.muted,
        ),
      ),
    ),
  );

  Widget _alertSectionHeader(
    String title,
    int count,
    NeomorphicPalette palette,
  ) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 2, 4, 10),
    child: Row(
      children: [
        Text(
          title.toUpperCase(),
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.8,
            color: palette.muted,
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: palette.dark
                ? Colors.white.withValues(alpha: 0.08)
                : Colors.white.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: palette.dark
                  ? Colors.white.withValues(alpha: 0.12)
                  : const Color(0xFFDCE6F7),
            ),
          ),
          child: Text(
            '$count',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: palette.muted,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _notificationCard(PreventiveAlert alert, NeomorphicPalette palette) {
    final sender = alert.senderName ?? 'Uni360';
    final date = malaysiaTime(alert.createdAt);
    final style = _alertStyle(alert, palette.dark);
    final unread = !alert.read;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        label: unread ? 'Unread notification' : null,
        child: NeomorphicPanel(
          palette: palette,
          prominent: unread,
          padding: EdgeInsets.zero,
          onTap: () => _openNotification(alert),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Subtle left unread accent bar
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    width: unread ? 4 : 0,
                    color: style.color,
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Top Meta Row: Category Icon + Tag + Timestamp + Unread Dot
                          Row(
                            children: [
                              Container(
                                width: 28,
                                height: 28,
                                decoration: BoxDecoration(
                                  color: style.bg,
                                  borderRadius: BorderRadius.circular(9),
                                ),
                                child: Icon(
                                  style.icon,
                                  size: 16,
                                  color: style.color,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: style.bg,
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  style.tag,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: style.color,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '${dateLabel(date)} · ${timeLabel(date)}',
                                  textAlign: TextAlign.end,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: unread
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                    color: palette.muted,
                                  ),
                                ),
                              ),
                              if (unread) ...[
                                const SizedBox(width: 6),
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    color: style.color,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 10),

                          // Title
                          Text(
                            alert.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: unread
                                  ? FontWeight.w800
                                  : FontWeight.w600,
                              letterSpacing: -0.2,
                              color: palette.ink,
                            ),
                          ),
                          const SizedBox(height: 4),

                          // Message Preview
                          Text(
                            alert.message,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              height: 1.4,
                              fontWeight: FontWeight.w400,
                              color: palette.muted,
                            ),
                          ),
                          const SizedBox(height: 11),

                          // Footer: Sender Avatar + Name + Chevron
                          Row(
                            children: [
                              NotificationAvatar(
                                notification: alert,
                                palette: palette,
                                radius: 11,
                              ),
                              const SizedBox(width: 7),
                              Expanded(
                                child: Text(
                                  sender,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: palette.muted,
                                  ),
                                ),
                              ),
                              Icon(
                                Icons.chevron_right_rounded,
                                size: 18,
                                color: palette.muted.withValues(alpha: 0.75),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _selectDate(DateTime? date) {
    _selected = date;
    _reload();
  }

  void _moveDate(int days) {
    final date = _selected ?? malaysiaToday();
    _selectDate(DateTime(date.year, date.month, date.day + days));
  }

  Future<void> _chooseDate(
    BuildContext context,
    NeomorphicPalette palette,
  ) async {
    final calendarOrders = _selected == null
        ? _orders
        : widget.load(widget.workerId, null);
    final date = await showDialog<DateTime>(
      context: context,
      builder: (_) => WorkCalendar(
        selected: _selected,
        orders: calendarOrders,
        palette: palette,
      ),
    );
    if (mounted && date != null) _selectDate(date);
  }

  Future<void> _open(AssignedWork order) async {
    widget.accounts.touch();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AssignedWorkDetails(
          initial: order,
          workerId: widget.workerId,
          darkAppearance: widget.darkAppearance,
          actions: widget.actions,
          corrective: widget.corrective,
          accounts: widget.accounts,
          patrolRoutes: switch (widget.actions) {
            final AssignedWorkRepository repo => repo.patrolRoutes,
            _ => null,
          },
        ),
      ),
    );
    if (mounted && widget.actions != null) _reload();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: widget.darkAppearance,
    builder: (context, dark, _) {
      final palette = NeomorphicPalette(dark);
      final theme = buildWorkerTheme(Theme.of(context));
      return Theme(
        data: palette.applyTo(theme),
        child: _workspace(context, palette),
      );
    },
  );

  Widget _workspace(BuildContext context, NeomorphicPalette palette) =>
      Scaffold(
        extendBody: true,
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          toolbarHeight: 60,
          scrolledUnderElevation: 0,
          elevation: 0,
          backgroundColor: Colors.transparent,
          foregroundColor: palette.ink,
          centerTitle: _tab == 2,
          flexibleSpace: NeomorphicGlassHeaderBackground(palette: palette),
          leading: switch (_tab == 2
              ? CurvedBackButton(
                  onPressed: () => _selectTab(_beforeNotifications),
                )
              : CurvedBackButton.forRoute(context)) {
            final button? => Padding(
              padding: const EdgeInsets.only(left: 12),
              child: NeomorphicGlassIconSlot(palette: palette, child: button),
            ),
            null => null,
          },
          title: _tab == 0
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        gradient: NeomorphicPalette.blueGradient,
                        borderRadius: BorderRadius.circular(10),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x401D4ED8),
                            blurRadius: 8,
                            offset: Offset(0, 3),
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.shield_outlined,
                        size: 17,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 9),
                    Text(
                      'Uni360',
                      style: TextStyle(
                        color: palette.ink,
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ],
                )
              : Text(
                  ['Uni360', 'My work orders', 'Notifications', 'My profile'][
                      _tab],
                  style: TextStyle(
                    color: palette.ink,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                  ),
                ),
          actions: [
            NeomorphicAppearanceButton(
              darkAppearance: widget.darkAppearance,
              palette: palette,
            ),
            if (_tab < 2) ...[
              const SizedBox(width: 8),
              NeomorphicGlassIconSlot(
                palette: palette,
                child: IconButton(
                  padding: EdgeInsets.zero,
                  tooltip: 'Refresh assigned tasks',
                  onPressed: _reload,
                  icon: Icon(
                    Icons.refresh_rounded,
                    size: 19,
                    color: palette.ink,
                  ),
                ),
              ),
            ],
            if (_tab == 2 && widget.alerts != null) ...[
              const SizedBox(width: 8),
              NeomorphicGlassIconSlot(
                palette: palette,
                child: IconButton(
                  padding: EdgeInsets.zero,
                  tooltip: 'Refresh notifications',
                  onPressed: _reloadAlerts,
                  icon: Icon(
                    Icons.refresh_rounded,
                    size: 19,
                    color: palette.ink,
                  ),
                ),
              ),
            ],
            const SizedBox(width: 14),
          ],
        ),
        body: Stack(
          fit: StackFit.expand,
          children: [
            NeomorphicBackdrop(palette: palette),
            SafeArea(
              bottom: false,
              child: Builder(
                builder: (context) => switch (_tab) {
                  2 => _notifications(context, palette),
                  3 => AccountProfileScreen(
                    controller: widget.accounts,
                    darkAppearance: widget.darkAppearance,
                    workforceDetails: widget.workforceDetails,
                    loadWorkerProfile: widget.loadWorkerProfile,
                    workerStatus: widget.workerStatus,
                  ),
                  _ => _tasks(palette, home: _tab == 0),
                },
              ),
            ),
          ],
        ),
        bottomNavigationBar: _footer(palette),
      );

  Widget _footer(NeomorphicPalette palette) {
    final dark = palette.dark;
    final unreadCount = _alerts.where((alert) => !alert.read).length;
    final unread = unreadCount > 0;
    const radius = BorderRadius.all(Radius.circular(32));

    return SafeArea(
      key: const ValueKey('worker-footer'),
      top: false,
      minimum: const EdgeInsets.fromLTRB(14, 0, 14, 10),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: [
            BoxShadow(
              color: dark
                  ? const Color(0x99060B18)
                  : const Color(0x3D4C6FA8),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
            BoxShadow(
              color: dark
                  ? const Color(0x2260A5FA)
                  : Colors.white.withValues(alpha: 0.75),
              blurRadius: 10,
              offset: const Offset(0, -2),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
            child: Container(
              height: 68,
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                borderRadius: radius,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: dark
                      ? [
                          const Color(0xFF233557).withValues(alpha: 0.74),
                          const Color(0xFF131F36).withValues(alpha: 0.64),
                        ]
                      : [
                          Colors.white.withValues(alpha: 0.74),
                          const Color(0xFFE4EDFC).withValues(alpha: 0.56),
                        ],
                ),
                border: Border.all(
                  color: dark
                      ? Colors.white.withValues(alpha: 0.18)
                      : Colors.white.withValues(alpha: 0.9),
                  width: 1.3,
                ),
              ),
              child: Material(
                color: Colors.transparent,
                child: Row(
                  children: [
                    _footerTab(
                      0,
                      'Home',
                      Icons.home_outlined,
                      activeIcon: Icons.home_rounded,
                      palette: palette,
                    ),
                    _footerTab(
                      1,
                      'My tasks',
                      Icons.assignment_outlined,
                      activeIcon: Icons.assignment_rounded,
                      palette: palette,
                    ),
                    _footerTab(
                      2,
                      'Notifications',
                      Icons.notifications_outlined,
                      activeIcon: Icons.notifications_rounded,
                      unread: unread,
                      unreadCount: unreadCount,
                      palette: palette,
                    ),
                    _footerTab(
                      3,
                      'Profile',
                      Icons.person_outline_rounded,
                      activeIcon: Icons.person_rounded,
                      palette: palette,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _footerTab(
    int index,
    String label,
    IconData icon, {
    required IconData activeIcon,
    bool unread = false,
    int unreadCount = 0,
    required NeomorphicPalette palette,
  }) {
    final selected = _tab == index;
    final dark = palette.dark;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 200);
    final color = selected
        ? Colors.white
        : (dark
              ? const Color(0xFFD5E1FA).withValues(alpha: 0.85)
              : const Color(0xFF334A74));
    void onTap() => _selectTab(index);
    const pillRadius = BorderRadius.all(Radius.circular(24));

    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: unread ? '$label, unread notifications' : label,
        onTap: onTap,
        child: ExcludeSemantics(
          child: Material(
            color: Colors.transparent,
            borderRadius: pillRadius,
            child: InkWell(
              borderRadius: pillRadius,
              onTap: onTap,
              child: AnimatedContainer(
                duration: duration,
                curve: Curves.easeOutCubic,
                margin: const EdgeInsets.symmetric(horizontal: 2),
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                decoration: BoxDecoration(
                  borderRadius: pillRadius,
                  gradient: selected ? NeomorphicPalette.blueGradient : null,
                  border: Border.all(
                    color: selected
                        ? Colors.white.withValues(alpha: 0.34)
                        : Colors.transparent,
                    width: 1,
                  ),
                  boxShadow: selected
                      ? const [
                          BoxShadow(
                            color: Color(0x4D1D4ED8),
                            blurRadius: 12,
                            offset: Offset(0, 4),
                          ),
                        ]
                      : const [],
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Badge(
                      isLabelVisible: unread,
                      backgroundColor: const Color(0xFFEF4444),
                      label: unreadCount > 0
                          ? Text(
                              unreadCount > 9 ? '9+' : '$unreadCount',
                              style: const TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            )
                          : null,
                      child: Icon(
                        selected ? activeIcon : icon,
                        size: 21,
                        color: color,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: color,
                        fontSize: 10.5,
                        letterSpacing: -0.1,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _greetingForMalaysiaNow() {
    final hour = malaysiaTime(DateTime.now()).hour;
    if (hour < 12) return 'Good morning';
    if (hour < 18) return 'Good afternoon';
    return 'Good evening';
  }

  Color _statusAccent(AssignedWorkStatus status, bool dark) => switch (status) {
    AssignedWorkStatus.completed =>
      dark ? const Color(0xFF34D399) : const Color(0xFF10B981),
    AssignedWorkStatus.overdue =>
      dark ? const Color(0xFFF87171) : const Color(0xFFEF4444),
    AssignedWorkStatus.submitted =>
      dark ? const Color(0xFFFBBF24) : const Color(0xFFF59E0B),
    AssignedWorkStatus.inProgress =>
      dark ? const Color(0xFF818CF8) : const Color(0xFF4F46E5),
    AssignedWorkStatus.assigned =>
      dark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB),
  };

  Widget _homeSummary(
    BuildContext context,
    List<AssignedWork> orders,
    NeomorphicPalette palette,
  ) {
    final profile = widget.accounts.account;
    final dark = palette.dark;
    final innerBg = dark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.white.withValues(alpha: 0.56);
    final innerBorder = dark
        ? Colors.white.withValues(alpha: 0.1)
        : Colors.white.withValues(alpha: 0.85);
    final completed = orders
        .where((order) => order.status == AssignedWorkStatus.completed)
        .length;
    final overdue = orders
        .where((order) => order.displayStatus == AssignedWorkStatus.overdue)
        .length;
    final awaiting = orders
        .where((order) => order.status == AssignedWorkStatus.submitted)
        .length;
    final active = orders
        .where(
          (order) =>
              order.displayStatus == AssignedWorkStatus.assigned ||
              order.displayStatus == AssignedWorkStatus.inProgress,
        )
        .length;
    final ratio = orders.isEmpty ? 0.0 : completed / orders.length;
    final percent = (ratio * 100).round();
    final progressColor = ratio >= 1 && orders.isNotEmpty
        ? (dark ? const Color(0xFF34D399) : const Color(0xFF10B981))
        : palette.link;
    final today = malaysiaToday();
    const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

    Widget statTile({
      required String label,
      required int count,
      required IconData icon,
      required Color color,
    }) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: innerBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: innerBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: dark ? 0.2 : 0.14),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Icon(icon, size: 14, color: color),
              ),
              const Spacer(),
              Text(
                '$count',
                style: TextStyle(
                  color: palette.ink,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: palette.muted,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (profile != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 4, 2, 0),
            child: Row(
              children: [
                GestureDetector(
                  onTap: () => _selectTab(3),
                  child: Container(
                    padding: const EdgeInsets.all(2.5),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: palette.link.withValues(alpha: 0.4),
                        width: 1.8,
                      ),
                    ),
                    child: AccountAvatar(
                      controller: widget.accounts,
                      profile: profile,
                      dimension: 46,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _greetingForMalaysiaNow(),
                        style: TextStyle(
                          color: palette.muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        'Hi, ${profile.name.trim().split(RegExp(r'\s+')).first}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: innerBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: innerBorder),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.calendar_today_rounded,
                        size: 13.5,
                        color: palette.link,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '${weekdays[today.weekday - 1]} · ${dateLabel(today)}',
                        style: TextStyle(
                          color: palette.ink,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 16),

        // Today's progress hero card (keeps frosted NeomorphicPanel design)
        NeomorphicPanel(
          palette: palette,
          prominent: true,
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const NeomorphicIconTile(Icons.event_available_outlined),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Today’s progress',
                          style: TextStyle(
                            color: palette.ink,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.2,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '$completed of ${orders.length} assignments completed',
                          style: TextStyle(
                            color: palette.muted,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: progressColor.withValues(alpha: dark ? 0.22 : 0.13),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: progressColor.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Text(
                      '$percent%',
                      style: TextStyle(
                        color: progressColor,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: ratio,
                  minHeight: 8,
                  backgroundColor: dark
                      ? Colors.white.withValues(alpha: 0.12)
                      : const Color(0xFFCBD9F5),
                  color: progressColor,
                  semanticsLabel: 'Today’s task progress',
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: statTile(
                      label: 'To do',
                      count: active,
                      icon: Icons.pending_actions_rounded,
                      color: dark
                          ? const Color(0xFF60A5FA)
                          : const Color(0xFF2563EB),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: overdue > 0
                        ? statTile(
                            label: 'Overdue',
                            count: overdue,
                            icon: Icons.warning_amber_rounded,
                            color: dark
                                ? const Color(0xFFF87171)
                                : const Color(0xFFEF4444),
                          )
                        : statTile(
                            label: 'Awaiting',
                            count: awaiting,
                            icon: Icons.hourglass_top_rounded,
                            color: dark
                                ? const Color(0xFFFBBF24)
                                : const Color(0xFFD97706),
                          ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: statTile(
                      label: 'Completed',
                      count: completed,
                      icon: Icons.check_circle_outline_rounded,
                      color: dark
                          ? const Color(0xFF34D399)
                          : const Color(0xFF059669),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _scheduleControls(BuildContext context, NeomorphicPalette palette) {
    final dark = palette.dark;
    final innerBg = dark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.white.withValues(alpha: 0.58);
    final innerBorder = dark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.white.withValues(alpha: 0.88);
    final dividerColor = palette.muted.withValues(alpha: dark ? 0.2 : 0.16);
    final isToday = _selected != null && sameDay(_selected!, malaysiaToday());
    final isAll = _selected == null;

    Widget navButton({
      required String tooltip,
      required IconData icon,
      required VoidCallback onPressed,
    }) => Tooltip(
      message: tooltip,
      child: Material(
        color: innerBg,
        shape: CircleBorder(side: BorderSide(color: innerBorder)),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: SizedBox(
            width: 32,
            height: 32,
            child: Icon(icon, size: 19, color: palette.link),
          ),
        ),
      ),
    );

    return NeomorphicPanel(
      palette: palette,
      prominent: true,
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          Row(
            children: [
              // Calendar picker pill
              Expanded(
                child: Material(
                  color: innerBg,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => _chooseDate(context, palette),
                    child: Container(
                      height: 40,
                      padding: const EdgeInsets.symmetric(horizontal: 11),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: innerBorder),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.calendar_month_rounded,
                            size: 17,
                            color: palette.link,
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              _selected == null
                                  ? 'All dates'
                                  : dateLabel(_selected!),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.ink,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 18,
                            color: palette.muted,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),

              // Compact frosted Today / All segmented toggle
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: innerBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: innerBorder),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _dateFilter(
                      'Today',
                      palette,
                      selected: isToday,
                      onTap: () => _selectDate(malaysiaToday()),
                    ),
                    Tooltip(
                      message: 'Show all dates',
                      child: _dateFilter(
                        'All',
                        palette,
                        selected: isAll,
                        onTap: () => _selectDate(null),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Divider(height: 1, color: dividerColor),
          ),
          Row(
            children: [
              navButton(
                tooltip: 'Previous day',
                icon: Icons.chevron_left_rounded,
                onPressed: () => _moveDate(-1),
              ),
              const SizedBox(width: 6),
              Expanded(child: _dateStrip(context, palette)),
              const SizedBox(width: 6),
              navButton(
                tooltip: 'Next day',
                icon: Icons.chevron_right_rounded,
                onPressed: () => _moveDate(1),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _dateFilter(
    String label,
    NeomorphicPalette palette, {
    required bool selected,
    required VoidCallback onTap,
  }) => Semantics(
    button: true,
    selected: selected,
    child: Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(11),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(
            gradient: selected ? NeomorphicPalette.blueGradient : null,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? Colors.white : palette.muted,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    ),
  );

  Widget _dateStrip(BuildContext context, NeomorphicPalette palette) {
    final center = _selected ?? malaysiaToday();
    final localizations = MaterialLocalizations.of(context);
    return Row(
      children: [
        for (var offset = -2; offset <= 2; offset++)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2.5),
              child: _dateChip(
                localizations,
                DateTime(center.year, center.month, center.day + offset),
                palette,
              ),
            ),
          ),
      ],
    );
  }

  Widget _dateChip(
    MaterialLocalizations localizations,
    DateTime date,
    NeomorphicPalette palette,
  ) {
    final dark = palette.dark;
    final selected = _selected != null && sameDay(date, _selected!);
    final isToday = sameDay(date, malaysiaToday());
    final radius = BorderRadius.circular(14);
    final innerBg = dark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.white.withValues(alpha: 0.56);
    final innerBorder = isToday
        ? palette.link.withValues(alpha: 0.45)
        : (dark
              ? Colors.white.withValues(alpha: 0.1)
              : Colors.white.withValues(alpha: 0.85));

    return Semantics(
      selected: selected,
      child: Tooltip(
        message: localizations.formatFullDate(date),
        child: DecoratedBox(
          decoration: selected
              ? BoxDecoration(
                  borderRadius: radius,
                  gradient: NeomorphicPalette.blueGradient,
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x401D4ED8),
                      blurRadius: 10,
                      offset: Offset(0, 4),
                    ),
                  ],
                )
              : BoxDecoration(
                  color: innerBg,
                  borderRadius: radius,
                  border: Border.all(color: innerBorder),
                ),
          child: Material(
            color: Colors.transparent,
            borderRadius: radius,
            child: InkWell(
              borderRadius: radius,
              onTap: () => _selectDate(date),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      const [
                        'MON',
                        'TUE',
                        'WED',
                        'THU',
                        'FRI',
                        'SAT',
                        'SUN',
                      ][date.weekday - 1],
                      style: TextStyle(
                        color: selected
                            ? Colors.white.withValues(alpha: 0.85)
                            : palette.muted,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.3,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${date.day}',
                      style: TextStyle(
                        color: selected ? Colors.white : palette.ink,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        height: 1.05,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      width: 5,
                      height: 5,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: isToday
                            ? (selected ? Colors.white : palette.link)
                            : Colors.transparent,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _taskCard(
    AssignedWork order,
    NeomorphicPalette palette, {
    bool isUpNext = false,
  }) {
    final dark = palette.dark;
    final status = order.displayStatus;
    final accent = _statusAccent(status, dark);
    final innerBg = dark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.white.withValues(alpha: 0.56);
    final innerBorder = dark
        ? Colors.white.withValues(alpha: 0.1)
        : Colors.white.withValues(alpha: 0.85);

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: NeomorphicPanel(
        palette: palette,
        padding: EdgeInsets.zero,
        onTap: () => _open(order),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(width: 4, color: accent),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Top meta row: status pill (+ optional Up next) + time pill
                        SizedBox(
                          width: double.infinity,
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  AssignedWorkStatusBadge(status: status),
                                  if (isUpNext) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: palette.link.withValues(
                                          alpha: dark ? 0.22 : 0.12,
                                        ),
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                      ),
                                      child: Text(
                                        'Up next',
                                        style: TextStyle(
                                          color: palette.link,
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: innerBg,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(color: innerBorder),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.schedule_rounded,
                                      size: 13,
                                      color: palette.link,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      assignedWorkTime(order),
                                      style: TextStyle(
                                        color: palette.ink,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),

                        // Title + location + trailing frosted chevron
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    order.title,
                                    style: TextStyle(
                                      color: palette.ink,
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.2,
                                    ),
                                  ),
                                  if (order.locations.isNotEmpty) ...[
                                    const SizedBox(height: 5),
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            top: 1.5,
                                          ),
                                          child: Icon(
                                            Icons.location_on_outlined,
                                            size: 14,
                                            color: palette.link,
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        Expanded(
                                          child: Text(
                                            order.locations.join(' · '),
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: palette.muted,
                                              fontSize: 12.5,
                                              height: 1.35,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: innerBg,
                                shape: BoxShape.circle,
                                border: Border.all(color: innerBorder),
                              ),
                              child: Icon(
                                Icons.chevron_right_rounded,
                                color: palette.link,
                                size: 19,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Iterable<Widget> _timeline(
    List<AssignedWork> orders,
    NeomorphicPalette palette,
  ) sync* {
    final dark = palette.dark;
    final pillBg = dark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.white.withValues(alpha: 0.65);
    final pillBorder = dark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.white.withValues(alpha: 0.9);
    final lineColor = palette.muted.withValues(alpha: dark ? 0.22 : 0.18);

    DateTime? previous;
    for (var i = 0; i < orders.length; i++) {
      final order = orders[i];
      if (_selected == null &&
          (previous == null || !sameDay(previous, order.starts))) {
        var dayCount = 0;
        for (var j = i; j < orders.length; j++) {
          if (sameDay(orders[j].starts, order.starts)) {
            dayCount++;
          } else {
            break;
          }
        }
        yield Padding(
          padding: EdgeInsets.fromLTRB(2, previous == null ? 2 : 10, 2, 10),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: pillBg,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: pillBorder),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.calendar_today_rounded,
                      size: 12.5,
                      color: palette.link,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      dateLabel(order.starts),
                      style: TextStyle(
                        color: palette.ink,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(child: Divider(height: 1, color: lineColor)),
              const SizedBox(width: 10),
              Text(
                '$dayCount ${dayCount == 1 ? 'task' : 'tasks'}',
                style: TextStyle(
                  color: palette.muted,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        );
      }
      previous = order.starts;
      yield _taskCard(order, palette);
    }
  }

  Widget _tasks(NeomorphicPalette palette, {required bool home}) =>
      FutureBuilder<List<AssignedWork>>(
        future: _orders,
        builder: (context, snapshot) {
          final orders = [...?snapshot.data]
            ..sort((a, b) => a.starts.compareTo(b.starts));
          final upNextId = home
              ? orders
                    .where(
                      (o) =>
                          o.displayStatus == AssignedWorkStatus.inProgress ||
                          o.displayStatus == AssignedWorkStatus.overdue ||
                          o.displayStatus == AssignedWorkStatus.assigned,
                    )
                    .map((o) => o.id)
                    .firstOrNull
              : null;
          return RefreshIndicator(
            onRefresh: _reload,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                18,
                8,
                18,
                100 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                if (home) ...[
                  if (snapshot.connectionState == ConnectionState.done &&
                      !snapshot.hasError)
                    _homeSummary(context, orders, palette),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(2, 20, 2, 12),
                    child: Row(
                      children: [
                        Icon(
                          Icons.assignment_outlined,
                          size: 18,
                          color: palette.link,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  'Today’s assignments',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: palette.ink,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                              ),
                              if (snapshot.connectionState ==
                                      ConnectionState.done &&
                                  !snapshot.hasError) ...[
                                const SizedBox(width: 7),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: palette.link.withValues(
                                      alpha: palette.dark ? 0.22 : 0.12,
                                    ),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    '${orders.length}',
                                    style: TextStyle(
                                      color: palette.link,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () => _selectTab(1),
                          iconAlignment: IconAlignment.end,
                          style: TextButton.styleFrom(
                            foregroundColor: palette.link,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            visualDensity: VisualDensity.compact,
                            textStyle: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          icon: const Icon(
                            Icons.arrow_forward_rounded,
                            size: 15,
                          ),
                          label: const Text('View all tasks'),
                        ),
                      ],
                    ),
                  ),
                ] else ...[
                  _weeklyPatrolRoster(palette),
                  _scheduleControls(context, palette),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(2, 18, 2, 12),
                    child: Row(
                      children: [
                        Icon(
                          Icons.event_note_rounded,
                          size: 18,
                          color: palette.link,
                        ),
                        const SizedBox(width: 7),
                        Flexible(
                          child: Text(
                            _selected == null
                                ? 'Schedule'
                                : dateLabel(_selected!),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.ink,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.2,
                            ),
                          ),
                        ),
                        if (snapshot.connectionState == ConnectionState.done &&
                            !snapshot.hasError) ...[
                          const SizedBox(width: 7),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2.5,
                            ),
                            decoration: BoxDecoration(
                              color: palette.link.withValues(
                                alpha: palette.dark ? 0.22 : 0.12,
                              ),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '${orders.length}',
                              style: TextStyle(
                                color: palette.link,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                        const Spacer(),
                        Icon(
                          Icons.schedule_rounded,
                          size: 14,
                          color: palette.muted,
                        ),
                        const SizedBox(width: 4),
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
                  ),
                ],
                if (snapshot.connectionState != ConnectionState.done)
                  const LinearProgressIndicator(
                    semanticsLabel: 'Loading assigned tasks',
                  )
                else if (snapshot.hasError)
                  EmptyState(
                    title: 'Could not load assigned tasks',
                    message: 'Refresh to try again.',
                    messageColor: palette.muted,
                  )
                else if (orders.isEmpty)
                  EmptyState(
                    title: 'No assigned tasks',
                    messageColor: palette.muted,
                    illustration: const Image(
                      image: AssetImage('assets/tasks/empty-tasks.png'),
                      width: 126,
                      height: 112,
                      fit: BoxFit.contain,
                      excludeFromSemantics: true,
                    ),
                    message: _date == null
                        ? 'Approved work orders will appear here.'
                        : 'There are no approved assignments for this date.',
                  )
                else if (home)
                  for (final order in orders)
                    _taskCard(
                      order,
                      palette,
                      isUpNext: order.id == upNextId,
                    )
                else
                  ..._timeline(orders, palette),
              ],
            ),
          );
        },
      );
}
