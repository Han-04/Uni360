import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/theme/neomorphic_theme.dart';
import '../../core/utils/formatters.dart';
import '../preventive/data/assigned_work_repository.dart'
    show malaysiaTime, malaysiaToday;
import '../preventive/data/campus_position.dart';
import 'worker_attendance_month.dart';

class WorkerAttendanceEntry extends StatelessWidget {
  const WorkerAttendanceEntry({
    super.key,
    required this.client,
    required this.workerId,
    required this.darkAppearance,
  });

  final SupabaseClient client;
  final String workerId;
  final ValueNotifier<bool> darkAppearance;

  @override
  Widget build(BuildContext context) {
    final palette = NeomorphicPalette(
      Theme.of(context).brightness == Brightness.dark,
    );
    return ListTile(
      leading: Icon(Icons.punch_clock_outlined, color: palette.link),
      title: const Text('Attendance'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => WorkerAttendanceScreen(
            client: client,
            workerId: workerId,
            darkAppearance: darkAppearance,
          ),
        ),
      ),
    );
  }
}

class WorkerAttendanceScreen extends StatefulWidget {
  const WorkerAttendanceScreen({
    super.key,
    required this.client,
    required this.workerId,
    this.darkAppearance,
    this.readPosition = readCampusPosition,
  });

  final SupabaseClient client;
  final String workerId;
  final ValueNotifier<bool>? darkAppearance;
  final Future<CampusPosition> Function() readPosition;

  @override
  State<WorkerAttendanceScreen> createState() => _WorkerAttendanceScreenState();
}

typedef _Row = Map<String, dynamic>;

class _WorkerAttendanceScreenState extends State<WorkerAttendanceScreen> {
  late DateTime _month = malaysiaToday().copyWith(day: 1);
  late Future<(_Row, int?)> _registration = _loadRegistration();
  Future<_Row>? _history;
  bool _busy = false;

  Future<T> _rpc<T>(String name, {Map<String, dynamic>? params}) async {
    if (widget.client.auth.currentUser?.id != widget.workerId) {
      throw const FormatException('Sign in again to view your attendance.');
    }
    return widget.client.rpc<T>(name, params: params);
  }

  Future<(_Row, int?)> _loadRegistration() async {
    final clock = await _rpc<_Row>('staff_clock');
    final scores = await _rpc<List<dynamic>>('staff_performance');
    return (clock, scores.isEmpty ? null : scores.first['score'] as int?);
  }

  Future<_Row> _loadHistory() => _rpc<_Row>(
    'staff_attendance_overview',
    params: {'month_start': _month.toIso8601String().split('T').first},
  );

  Future<void> _clock(
    BuildContext context,
    NeomorphicPalette palette, {
    required bool clockOut,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    String? failure;
    DateTime? registeredAt;
    try {
      final position = await widget.readPosition();
      if (!mounted) return;
      final saved = await _rpc<_Row>(
        'staff_campus_clock',
        params: {'action': clockOut ? 'out' : 'in', ...position.toParams()},
      );
      final timeField = clockOut ? 'clock_out' : 'clock_in';
      registeredAt = DateTime.tryParse(saved[timeField]?.toString() ?? '');
      if (!mounted) return;
      setState(() {
        _registration = _loadRegistration();
        _history = null;
      });
      if (registeredAt == null) {
        failure = 'The recorded attendance time could not be confirmed.';
      }
    } catch (error) {
      if (mounted) setState(() => _history = null);
      failure = switch (error) {
        FormatException(:final message) => message,
        PostgrestException(code: '23514' || '42501', :final message) => message,
        _ => 'Attendance could not be saved. Try again.',
      };
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    final message = failure;
    if ((message == null && registeredAt == null) || !context.mounted) return;
    final success = message == null;
    final stamp = registeredAt;
    final color = success ? const Color(0xFF087F70) : const Color(0xFFB43132);
    await showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        constraints: const BoxConstraints(maxWidth: 360),
        child: NeomorphicPanel(
          palette: palette,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: CircleAvatar(
                  radius: 31,
                  backgroundColor: color,
                  foregroundColor: Colors.white,
                  child: Icon(
                    success ? Icons.check_rounded : Icons.close_rounded,
                    size: 38,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                success
                    ? (clockOut
                          ? 'Clocked out successfully'
                          : 'Registered successfully')
                    : clockOut
                    ? 'Could not clock out'
                    : 'Could not clock in',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              if (message != null) Text(message, textAlign: TextAlign.center),
              if (success && stamp != null) ...[
                Text('Date · ${dateLabel(malaysiaTime(stamp))}'),
                Text('Time · ${attendanceTime(context, stamp)}'),
              ],
              const SizedBox(height: 16),
              NeomorphicPrimaryButton(
                onPressed: () => Navigator.pop(context),
                label: 'OK',
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => NeomorphicPage(
    title: 'Attendance',
    darkAppearance: widget.darkAppearance,
    builder: (context, palette) => DefaultTabController(
      length: 2,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 4),
            child: NeomorphicPanel(
              palette: palette,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: TabBar(
                labelColor: palette.link,
                unselectedLabelColor: palette.muted,
                indicatorColor: palette.link,
                tabs: const [
                  Tab(text: 'Registration'),
                  Tab(text: 'Overall'),
                ],
              ),
            ),
          ),
          Expanded(
            child: TabBarView(
              children: [
                _registrationView(context, palette),
                Builder(builder: (context) => _historyView(context, palette)),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  String? _time(BuildContext context, Object? value) {
    final time = DateTime.tryParse(value?.toString() ?? '');
    return time == null ? null : attendanceTime(context, time);
  }

  Widget _registrationView(
    BuildContext pageContext,
    NeomorphicPalette palette,
  ) => FutureBuilder(
    future: _registration,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      final data = snapshot.data;
      if (data == null) {
        return _retry(palette, 'Attendance could not be loaded.', () {
          setState(() => _registration = _loadRegistration());
        });
      }
      final (clock, score) = data;
      final clockIn = _time(context, clock['clock_in']);
      final clockOut = _time(context, clock['clock_out']);
      final heading = Theme.of(context).textTheme.titleMedium;
      return ListView(
        padding: const EdgeInsets.all(18),
        children: [
          NeomorphicPanel(
            palette: palette,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Today’s attendance', style: heading),
                Text(
                  '${dateLabel(malaysiaToday())} · Malaysia time',
                  style: TextStyle(color: palette.muted),
                ),
                const SizedBox(height: 12),
                Text(
                  clockIn == null
                      ? 'Waiting for clock-in'
                      : 'Clocked in at $clockIn',
                ),
                if (clockOut != null) Text('Clocked out at $clockOut'),
                if (clockIn == null) ...[
                  const SizedBox(height: 12),
                  Text(
                    supportsCampusCapture
                        ? 'Clock in from inside TAR UMT Kuala Lumpur campus.'
                        : 'Open Uni360 on Android or iOS to clock in.',
                  ),
                  const SizedBox(height: 8),
                  NeomorphicPrimaryButton(
                    label: _busy ? 'Checking location…' : 'Clock in',
                    icon: Icons.login_rounded,
                    onPressed: supportsCampusCapture && !_busy
                        ? () => _clock(pageContext, palette, clockOut: false)
                        : null,
                  ),
                ] else if (clockOut == null) ...[
                  const SizedBox(height: 12),
                  if (!supportsCampusCapture) ...[
                    const Text('Open Uni360 on Android or iOS to clock out.'),
                    const SizedBox(height: 8),
                  ],
                  NeomorphicPrimaryButton(
                    label: _busy ? 'Checking location…' : 'Clock out',
                    icon: Icons.logout_rounded,
                    onPressed: supportsCampusCapture && !_busy
                        ? () => _clock(pageContext, palette, clockOut: true)
                        : null,
                  ),
                ],
                if (_busy) const LinearProgressIndicator(),
              ],
            ),
          ),
          if (score != null) ...[
            const SizedBox(height: 14),
            NeomorphicPanel(
              palette: palette,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Monthly performance score', style: heading),
                  const SizedBox(height: 6),
                  Text('$score / 100'),
                  const SizedBox(height: 6),
                  const Text(
                    '−5 per overdue task or absence. −2 per clock-in up to one hour late or recorded attitude penalty.',
                  ),
                ],
              ),
            ),
          ],
        ],
      );
    },
  );

  Widget _historyView(BuildContext context, NeomorphicPalette palette) =>
      FutureBuilder(
        future: _history ??= _loadHistory(),
        builder: (context, snapshot) {
          final waiting = snapshot.connectionState != ConnectionState.done;
          final data = waiting ? null : snapshot.data;
          return ListView(
            padding: const EdgeInsets.all(18),
            children: [
              _monthCard(context, palette, data),
              if (waiting) ...[
                const SizedBox(height: 12),
                const Center(child: CircularProgressIndicator()),
              ] else if (data == null)
                _retry(
                  palette,
                  'Attendance history could not be loaded.',
                  () => setState(() => _history = _loadHistory()),
                ),
            ],
          );
        },
      );

  Widget _monthCard(
    BuildContext context,
    NeomorphicPalette palette,
    _Row? data,
  ) {
    final today = malaysiaToday();
    final isCurrentMonth =
        today.year == _month.year && today.month == _month.month;
    final attended = data?['attended_days'] as int?;
    final scheduled = data?['scheduled_days'] as int?;
    final days = (data?['days'] as List?)?.cast<_Row>();
    return NeomorphicPanel(
      palette: palette,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(
        children: [
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            minVerticalPadding: 12,
            title: Text(
              MaterialLocalizations.of(context).formatMonthYear(_month),
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            subtitle: scheduled == null
                ? null
                : Text(
                    scheduled == 0
                        ? 'No scheduled days counted'
                        : '$attended of $scheduled scheduled days',
                    style: TextStyle(color: palette.muted),
                  ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AttendanceRateRing(
                  attended: attended,
                  scheduled: scheduled,
                  palette: palette,
                ),
                if (days != null)
                  Icon(Icons.chevron_right, color: palette.link),
              ],
            ),
            onTap: days == null
                ? null
                : () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => WorkerAttendanceMonth(
                        month: _month,
                        attended: attended,
                        scheduled: scheduled,
                        days: days,
                        darkAppearance: widget.darkAppearance,
                      ),
                    ),
                  ),
          ),
          Row(
            children: [
              IconButton(
                tooltip: 'Previous month',
                onPressed: () => _changeMonth(-1),
                icon: const Icon(Icons.chevron_left),
              ),
              IconButton(
                tooltip: 'Next month',
                onPressed: isCurrentMonth ? null : () => _changeMonth(1),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _changeMonth(int offset) => setState(() {
    _month = DateTime(_month.year, _month.month + offset);
    _history = _loadHistory();
  });

  Widget _retry(
    NeomorphicPalette palette,
    String message,
    VoidCallback retry,
  ) => Padding(
    padding: const EdgeInsets.all(18),
    child: NeomorphicPanel(
      palette: palette,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message),
          TextButton(onPressed: retry, child: const Text('Retry')),
        ],
      ),
    ),
  );
}
