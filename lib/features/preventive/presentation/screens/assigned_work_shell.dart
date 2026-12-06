import 'dart:async';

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

  Widget _notifications(BuildContext context, NeomorphicPalette palette) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return RefreshIndicator(
      color: palette.link,
      onRefresh: _reloadAlerts,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (_alertsLoading || _alertsError || _alerts.isNotEmpty)
            SliverPadding(
              padding: EdgeInsets.fromLTRB(18, 14, 18, 14 + bottom),
              sliver: SliverList.list(
                children: [
                  if (_alertsLoading)
                    LinearProgressIndicator(
                      color: palette.link,
                      semanticsLabel: 'Loading notifications',
                    ),
                  if (_alertsError)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: NeomorphicPanel(
                        palette: palette,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.info_outline,
                              size: 20,
                              color: palette.link,
                            ),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Text(
                                'Could not refresh notifications. Pull down to try again.',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (_alerts.isNotEmpty) ...[
                    const Padding(
                      padding: EdgeInsets.only(bottom: 10),
                      child: Text(
                        'Previously',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    for (final alert in _alerts)
                      _notificationCard(alert, palette),
                  ],
                ],
              ),
            )
          else
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(18, 14, 18, 14 + bottom),
                child: Center(
                  child: NeomorphicPanel(
                    palette: palette,
                    prominent: true,
                    padding: EdgeInsets.zero,
                    child: EmptyState(
                      title: 'No notifications yet',
                      message: 'Your notifications will appear here as soon as you receive them.',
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

  Widget _notificationCard(PreventiveAlert alert, NeomorphicPalette palette) {
    final sender = alert.senderName ?? 'Uni360';
    final date = malaysiaTime(alert.createdAt);
    final textStyle = TextStyle(
      fontWeight: alert.read ? FontWeight.w400 : FontWeight.w700,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: NeomorphicPanel(
        palette: palette,
        onTap: () => _openNotification(alert),
        padding: const EdgeInsets.all(14),
        child: Semantics(
          label: alert.read ? null : 'Unread notification',
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              NotificationAvatar(notification: alert, palette: palette),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            sender,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textStyle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          dateLabel(date),
                          style: textStyle.copyWith(
                            color: palette.muted,
                            fontSize: 11,
                          ),
                        ),
                        if (!alert.read) ...[
                          const SizedBox(width: 6),
                          Icon(Icons.circle, size: 8, color: palette.link),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(alert.title, style: textStyle),
                    Text(
                      alert.message,
                      style: textStyle.copyWith(color: palette.muted),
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
          backgroundColor: Colors.transparent,
          foregroundColor: palette.ink,
          centerTitle: _tab == 2,
          leading: _tab == 2
              ? CurvedBackButton(
                  onPressed: () => _selectTab(_beforeNotifications),
                )
              : CurvedBackButton.forRoute(context),
          title: Text(
            ['Uni360', 'My work orders', 'Notifications', 'My profile'][_tab],
          ),
          actions: [
            NeomorphicAppearanceButton(
              darkAppearance: widget.darkAppearance,
              palette: palette,
            ),
            if (_tab < 2)
              IconButton(
                tooltip: 'Refresh assigned tasks',
                onPressed: _reload,
                icon: const Icon(Icons.refresh),
              ),
            if (_tab == 2 && widget.alerts != null)
              IconButton(
                tooltip: 'Refresh notifications',
                onPressed: _reloadAlerts,
                icon: const Icon(Icons.refresh),
              ),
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
    final unread = _alerts.any((alert) => !alert.read);
    return SafeArea(
      key: const ValueKey('worker-footer'),
      top: false,
      minimum: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: DecoratedBox(
        decoration: palette.raised(36),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(36),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            height: 72,
            child: Row(
              children: [
                _footerTab(0, 'Home', Icons.home_outlined, palette: palette),
                _footerTab(
                  1,
                  'My tasks',
                  Icons.assignment_outlined,
                  palette: palette,
                ),
                _footerTab(
                  2,
                  'Notifications',
                  Icons.notifications_outlined,
                  unread: unread,
                  palette: palette,
                ),
                _footerTab(
                  3,
                  'Profile',
                  Icons.person_outline,
                  palette: palette,
                ),
              ],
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
    bool unread = false,
    required NeomorphicPalette palette,
  }) {
    final selected = _tab == index;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 200);
    final color = selected ? Colors.white : palette.ink;
    void onTap() => _selectTab(index);
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: unread ? '$label, unread notifications' : label,
        onTap: onTap,
        child: ExcludeSemantics(
          child: InkWell(
            onTap: onTap,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: AnimatedContainer(
                  duration: duration,
                  constraints: const BoxConstraints(
                    minWidth: 60,
                    minHeight: 55,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 6,
                  ),
                  decoration: ShapeDecoration(
                    gradient: selected ? NeomorphicPalette.blueGradient : null,
                    shape: StadiumBorder(
                      side: BorderSide(
                        color: selected
                            ? const Color(0x688195BB)
                            : Colors.transparent,
                      ),
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Badge(
                        isLabelVisible: unread,
                        child: Icon(icon, size: 22, color: color),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: color,
                          fontSize: 11,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _homeSummary(
    BuildContext context,
    List<AssignedWork> orders,
    NeomorphicPalette palette,
  ) {
    final profile = widget.accounts.account;
    final completed = orders
        .where((order) => order.status == AssignedWorkStatus.completed)
        .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (profile != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 4, 2, 0),
            child: Row(
              children: [
                AccountAvatar(
                  controller: widget.accounts,
                  profile: profile,
                  dimension: 44,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Hi, ${profile.name.trim().split(RegExp(r'\s+')).first}',
                        style: Theme.of(context).textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        dateLabel(malaysiaToday()),
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: palette.muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 18),
        NeomorphicPanel(
          palette: palette,
          prominent: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  NeomorphicIconTile(Icons.event_available_outlined),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Today’s progress',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                '$completed of ${orders.length} assignments completed',
                style: TextStyle(color: palette.muted),
              ),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: orders.isEmpty ? 0 : completed / orders.length,
                  minHeight: 7,
                  backgroundColor: palette.dark
                      ? const Color(0xFF455C88)
                      : const Color(0xFFCBD9F5),
                  color: palette.link,
                  semanticsLabel: 'Today’s task progress',
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _scheduleControls(BuildContext context, NeomorphicPalette palette) =>
      NeomorphicPanel(
        palette: palette,
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: DecoratedBox(
                    decoration: palette.raised(14),
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: palette.link,
                        side: BorderSide.none,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      onPressed: () => _chooseDate(context, palette),
                      icon: const Icon(Icons.calendar_today_outlined, size: 17),
                      label: Text(
                        _selected == null ? 'All dates' : dateLabel(_selected!),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _dateFilter(
                  'Today',
                  palette,
                  selected: _selected == malaysiaToday(),
                  onTap: () => _selectDate(malaysiaToday()),
                ),
                const SizedBox(width: 6),
                Tooltip(
                  message: 'Show all dates',
                  child: _dateFilter(
                    'All',
                    palette,
                    selected: _selected == null,
                    onTap: () => _selectDate(null),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                IconButton(
                  tooltip: 'Previous day',
                  color: palette.link,
                  onPressed: () => _moveDate(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(child: _dateStrip(context, palette)),
                IconButton(
                  tooltip: 'Next day',
                  color: palette.link,
                  onPressed: () => _moveDate(1),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
          ],
        ),
      );

  Widget _dateFilter(
    String label,
    NeomorphicPalette palette, {
    required bool selected,
    required VoidCallback onTap,
  }) => ChoiceChip(
    label: Text(label),
    selected: selected,
    onSelected: (_) => onTap(),
    showCheckmark: false,
    shape: const StadiumBorder(),
    side: selected
        ? BorderSide.none
        : BorderSide(color: palette.muted.withValues(alpha: .42)),
    color: WidgetStatePropertyAll(
      selected
          ? WorkerColors.blue
          : palette.dark
          ? const Color(0xFF2A3D61)
          : const Color(0xFFE6EEFC),
    ),
    labelStyle: TextStyle(color: selected ? Colors.white : palette.ink),
  );

  Widget _dateStrip(BuildContext context, NeomorphicPalette palette) {
    final center = _selected ?? malaysiaToday();
    final localizations = MaterialLocalizations.of(context);
    return Row(
      children: [
        for (var offset = -2; offset <= 2; offset++)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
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
    final selected = _selected != null && sameDay(date, _selected!);
    final radius = BorderRadius.circular(16);
    return Semantics(
      selected: selected,
      child: Tooltip(
        message: localizations.formatFullDate(date),
        child: DecoratedBox(
          decoration: selected
              ? BoxDecoration(
                  borderRadius: radius,
                  gradient: NeomorphicPalette.blueGradient,
                )
              : palette.raised(16),
          child: TextButton(
            onPressed: () => _selectDate(date),
            style: TextButton.styleFrom(
              foregroundColor: selected ? Colors.white : palette.ink,
              padding: const EdgeInsets.symmetric(vertical: 10),
              minimumSize: const Size(0, 56),
              shape: RoundedRectangleBorder(borderRadius: radius),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${date.day}',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  const [
                    'Mon',
                    'Tue',
                    'Wed',
                    'Thu',
                    'Fri',
                    'Sat',
                    'Sun',
                  ][date.weekday - 1],
                  style: const TextStyle(fontSize: 11),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _taskCard(AssignedWork order, NeomorphicPalette palette) {
    final status = order.displayStatus;
    final content = Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (order.locations.isNotEmpty)
                Text(
                  order.locations.join(' · '),
                  style: TextStyle(color: palette.muted, fontSize: 12),
                ),
              Text(
                order.title,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              Text(
                assignedWorkTime(order),
                style: TextStyle(color: palette.muted, fontSize: 12),
              ),
              const SizedBox(height: 6),
              AssignedWorkStatusBadge(status: status),
            ],
          ),
        ),
        Icon(Icons.chevron_right, color: palette.link, size: 18),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: NeomorphicPanel(
        palette: palette,
        onTap: () => _open(order),
        child: content,
      ),
    );
  }

  Iterable<Widget> _timeline(
    List<AssignedWork> orders,
    NeomorphicPalette palette,
  ) sync* {
    DateTime? previous;
    for (final order in orders) {
      if (_selected == null &&
          (previous == null || !sameDay(previous, order.starts))) {
        yield Padding(
          padding: const EdgeInsets.fromLTRB(0, 8, 0, 10),
          child: Text(
            dateLabel(order.starts),
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        );
      }
      previous = order.starts;
      yield Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 50,
            child: Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Text(
                timeLabel(order.starts),
                style: TextStyle(color: palette.muted, fontSize: 12),
              ),
            ),
          ),
          Expanded(child: _taskCard(order, palette)),
        ],
      );
    }
  }

  Widget _tasks(NeomorphicPalette palette, {required bool home}) =>
      FutureBuilder<List<AssignedWork>>(
        future: _orders,
        builder: (context, snapshot) {
          final orders = [...?snapshot.data]
            ..sort((a, b) => a.starts.compareTo(b.starts));
          return RefreshIndicator(
            onRefresh: _reload,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                18,
                7,
                18,
                16 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                if (home) ...[
                  if (snapshot.connectionState == ConnectionState.done &&
                      !snapshot.hasError)
                    _homeSummary(context, orders, palette),
                  SectionHeading(
                    'Today’s assignments',
                    action: TextButton(
                      onPressed: () => _selectTab(1),
                      style: TextButton.styleFrom(
                        foregroundColor: palette.link,
                      ),
                      child: const Text('View all tasks'),
                    ),
                  ),
                ] else ...[
                  _weeklyPatrolRoster(palette),
                  _scheduleControls(context, palette),
                  SectionHeading(
                    _selected == null ? 'Schedule' : dateLabel(_selected!),
                  ),
                  Text(
                    'Malaysia time',
                    style: TextStyle(color: palette.muted, fontSize: 12),
                  ),
                  const SizedBox(height: 12),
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
                  for (final order in orders) _taskCard(order, palette)
                else
                  ..._timeline(orders, palette),
              ],
            ),
          );
        },
      );
}
