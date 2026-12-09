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
    final dark = palette.dark;
    final innerBg = dark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.white.withValues(alpha: 0.56);
    final innerBorder = dark
        ? Colors.white.withValues(alpha: 0.1)
        : Colors.white.withValues(alpha: 0.85);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => WorkerAttendanceScreen(
            client: client,
            workerId: workerId,
            darkAppearance: darkAppearance,
          ),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: palette.link.withValues(alpha: dark ? 0.2 : 0.12),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(
                Icons.punch_clock_outlined,
                size: 19,
                color: palette.link,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Attendance',
                    style: TextStyle(
                      color: palette.ink,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Daily clock-in, score & logs',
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
              child: Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: palette.link,
              ),
            ),
          ],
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
  late Future<(_Row, int?, List<_Row>)> _registration = _loadRegistration();
  Future<_Row>? _history;
  bool _busy = false;
  bool _showAllDeductions = false;

  Future<T> _rpc<T>(String name, {Map<String, dynamic>? params}) async {
    if (widget.client.auth.currentUser?.id != widget.workerId) {
      throw const FormatException('Sign in again to view your attendance.');
    }
    return widget.client.rpc<T>(name, params: params);
  }

  Future<(_Row, int?, List<_Row>)> _loadRegistration() async {
    final clock = await _rpc<_Row>('staff_clock');
    final scores = await _rpc<List<dynamic>>('staff_performance');
    if (scores.isEmpty) return (clock, null, const <_Row>[]);
    final first = scores.first as _Row;
    final rawDeductions = first['deductions'];
    final deductions = rawDeductions is List
        ? rawDeductions.whereType<Map>().map((e) => _Row.from(e)).toList()
        : const <_Row>[];
    return (clock, first['score'] as int?, deductions);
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
    final dark = palette.dark;
    final cardBg = dark ? const Color(0xFF172235) : Colors.white;
    final border = dark
        ? Colors.white.withValues(alpha: 0.1)
        : const Color(0xFFE2E8F0);
    final subtle = dark
        ? Colors.white.withValues(alpha: 0.05)
        : const Color(0xFFF8FAFC);
    final accent = success ? const Color(0xFF10B981) : const Color(0xFFEF4444);
    final accentSoft = success
        ? (dark ? const Color(0x3310B981) : const Color(0xFFECFDF5))
        : (dark ? const Color(0x33EF4444) : const Color(0xFFFEF2F2));

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: cardBg,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: accentSoft,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: accent.withValues(alpha: 0.35),
                        width: 2,
                      ),
                    ),
                    child: Icon(
                      success ? Icons.check_rounded : Icons.close_rounded,
                      size: 34,
                      color: accent,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  success
                      ? (clockOut
                            ? 'Clocked out successfully'
                            : 'Registered successfully')
                      : clockOut
                      ? 'Could not clock out'
                      : 'Could not clock in',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                    color: palette.ink,
                  ),
                ),
                const SizedBox(height: 8),
                if (message != null)
                  Text(
                    message,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: palette.muted,
                      height: 1.45,
                    ),
                  ),
                if (success && stamp != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: subtle,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: border),
                    ),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Date',
                              style: TextStyle(
                                fontSize: 13,
                                color: palette.muted,
                              ),
                            ),
                            Text(
                              dateLabel(malaysiaTime(stamp)),
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: palette.ink,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Time',
                              style: TextStyle(
                                fontSize: 13,
                                color: palette.muted,
                              ),
                            ),
                            Text(
                              attendanceTime(dialogContext, stamp),
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: palette.ink,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                NeomorphicPrimaryButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  label: 'OK',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => NeomorphicPage(
    title: 'Attendance',
    darkAppearance: widget.darkAppearance,
    builder: (context, palette) {
      final dark = palette.dark;

      return DefaultTabController(
        length: 2,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 6),
              child: NeomorphicPanel(
                palette: palette,
                padding: const EdgeInsets.all(4),
                child: TabBar(
                  dividerColor: Colors.transparent,
                  indicatorSize: TabBarIndicatorSize.tab,
                  indicator: BoxDecoration(
                    color: dark
                        ? const Color(0xFF2563EB)
                        : const Color(0xFF1D4ED8),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  labelColor: Colors.white,
                  unselectedLabelColor: palette.muted,
                  labelStyle: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                  unselectedLabelStyle: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                  tabs: const [
                    Tab(height: 40, text: 'Registration'),
                    Tab(height: 40, text: 'Overall'),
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
      );
    },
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
      final (clock, score, deductions) = data;
      final clockIn = _time(context, clock['clock_in']);
      final clockOut = _time(context, clock['clock_out']);
      final dark = palette.dark;
      final innerBorder = dark
          ? Colors.white.withValues(alpha: 0.1)
          : Colors.white.withValues(alpha: 0.85);
      final subtleBg = dark
          ? Colors.white.withValues(alpha: 0.06)
          : Colors.white.withValues(alpha: 0.56);

      final isDone = clockOut != null;
      final isClockedIn = clockIn != null && !isDone;
      final (statusText, statusColor, statusBg) = isDone
          ? (
              'Shift completed',
              dark ? const Color(0xFF93C5FD) : const Color(0xFF1D4ED8),
              dark ? const Color(0x333B82F6) : const Color(0xFFEFF6FF),
            )
          : isClockedIn
          ? (
              'On duty',
              dark ? const Color(0xFF6EE7B7) : const Color(0xFF059669),
              dark ? const Color(0x3310B981) : const Color(0xFFECFDF5),
            )
          : (
              'Waiting',
              dark ? const Color(0xFFFCD34D) : const Color(0xFFD97706),
              dark ? const Color(0x33F59E0B) : const Color(0xFFFFFBEB),
            );

      return RefreshIndicator(
        color: palette.link,
        onRefresh: () async {
          final next = _loadRegistration();
          setState(() => _registration = next);
          try {
            await next;
          } catch (_) {}
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
          children: [
            // Today's Attendance Card (keeps NeomorphicPanel card background)
            NeomorphicPanel(
              palette: palette,
              prominent: true,
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: statusBg,
                          borderRadius: BorderRadius.circular(13),
                        ),
                        child: Icon(
                          Icons.fingerprint_rounded,
                          color: statusColor,
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Today’s attendance',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.3,
                                color: palette.ink,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${dateLabel(malaysiaToday())} · Malaysia time',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: palette.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: statusBg,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.circle, size: 7, color: statusColor),
                            const SizedBox(width: 5),
                            Text(
                              statusText,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: statusColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),

                  // Clock-in / Clock-out Dual Time Tiles
                  Row(
                    children: [
                      Expanded(
                        child: _clockTimeTile(
                          label: 'CLOCK IN',
                          value: clockIn ?? '— : —',
                          recorded: clockIn != null,
                          icon: Icons.login_rounded,
                          accent: dark
                              ? const Color(0xFF6EE7B7)
                              : const Color(0xFF059669),
                          bg: subtleBg,
                          border: innerBorder,
                          ink: palette.ink,
                          muted: palette.muted,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _clockTimeTile(
                          label: 'CLOCK OUT',
                          value: clockOut ?? '— : —',
                          recorded: clockOut != null,
                          icon: Icons.logout_rounded,
                          accent: dark
                              ? const Color(0xFF93C5FD)
                              : const Color(0xFF2563EB),
                          bg: subtleBg,
                          border: innerBorder,
                          ink: palette.ink,
                          muted: palette.muted,
                        ),
                      ),
                    ],
                  ),

                  if (clockIn == null || clockOut == null) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: supportsCampusCapture
                            ? (dark
                                  ? const Color(0x263B82F6)
                                  : const Color(0xFFEFF6FF))
                            : (dark
                                  ? const Color(0x26F59E0B)
                                  : const Color(0xFFFFFBEB)),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: supportsCampusCapture
                              ? (dark
                                    ? const Color(0x4D60A5FA)
                                    : const Color(0xFFBFDBFE))
                              : (dark
                                    ? const Color(0x4DF59E0B)
                                    : const Color(0xFFFDE68A)),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            supportsCampusCapture
                                ? Icons.location_on_outlined
                                : Icons.smartphone_rounded,
                            size: 17,
                            color: supportsCampusCapture
                                ? (dark
                                      ? const Color(0xFF93C5FD)
                                      : const Color(0xFF1D4ED8))
                                : (dark
                                      ? const Color(0xFFFCD34D)
                                      : const Color(0xFFB45309)),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              clockIn == null
                                  ? (supportsCampusCapture
                                        ? 'Clock in from inside TAR UMT Kuala Lumpur campus.'
                                        : 'Open Uni360 on Android or iOS to clock in.')
                                  : (supportsCampusCapture
                                        ? 'Clock out from campus when your shift ends.'
                                        : 'Open Uni360 on Android or iOS to clock out.'),
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: supportsCampusCapture
                                    ? (dark
                                          ? const Color(0xFFBFDBFE)
                                          : const Color(0xFF1E40AF))
                                    : (dark
                                          ? const Color(0xFFFDE68A)
                                          : const Color(0xFF92400E)),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    NeomorphicPrimaryButton(
                      label: _busy
                          ? 'Checking location…'
                          : (clockIn == null ? 'Clock in' : 'Clock out'),
                      icon: clockIn == null
                          ? Icons.login_rounded
                          : Icons.logout_rounded,
                      onPressed: supportsCampusCapture && !_busy
                          ? () => _clock(
                              pageContext,
                              palette,
                              clockOut: clockIn != null,
                            )
                          : null,
                    ),
                  ],
                  if (_busy) ...[
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(color: palette.link),
                    ),
                  ],
                ],
              ),
            ),

            // Monthly Performance Score Card
            if (score != null) ...[
              const SizedBox(height: 16),
              _buildScoreCard(
                palette: palette,
                score: score.clamp(0, 100),
                deductions: deductions,
                innerBorder: innerBorder,
                subtleBg: subtleBg,
              ),
            ],
          ],
        ),
      );
    },
  );

  Widget _clockTimeTile({
    required String label,
    required String value,
    required bool recorded,
    required IconData icon,
    required Color accent,
    required Color bg,
    required Color border,
    required Color ink,
    required Color muted,
  }) => Container(
    padding: const EdgeInsets.all(13),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 14, color: recorded ? accent : muted),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.6,
                color: muted,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          value,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: recorded ? ink : muted.withValues(alpha: 0.7),
          ),
        ),
      ],
    ),
  );

  Widget _buildScoreCard({
    required NeomorphicPalette palette,
    required int score,
    required List<_Row> deductions,
    required Color innerBorder,
    required Color subtleBg,
  }) {
    final dark = palette.dark;
    final ink = palette.ink;
    final muted = palette.muted;
    final dividerColor = muted.withValues(alpha: dark ? 0.18 : 0.14);
    final (rating, color, softBg) = score >= 85
        ? (
            'Strong',
            dark ? const Color(0xFF6EE7B7) : const Color(0xFF059669),
            dark ? const Color(0x3310B981) : const Color(0xFFECFDF5),
          )
        : score >= 70
        ? (
            'Moderate',
            dark ? const Color(0xFFFCD34D) : const Color(0xFFD97706),
            dark ? const Color(0x33F59E0B) : const Color(0xFFFFFBEB),
          )
        : (
            'Needs attention',
            dark ? const Color(0xFFFCA5A5) : const Color(0xFFDC2626),
            dark ? const Color(0x33EF4444) : const Color(0xFFFEF2F2),
          );
    final visibleDeductions = _showAllDeductions
        ? deductions
        : deductions.take(5).toList();

    return NeomorphicPanel(
      palette: palette,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: softBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(Icons.insights_rounded, color: color, size: 21),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Monthly performance',
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                        color: ink,
                      ),
                    ),
                    Text(
                      'Current month score',
                      style: TextStyle(fontSize: 12, color: muted),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: softBg,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  rating,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '$score',
                style: TextStyle(
                  fontSize: 36,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -1,
                  color: color,
                ),
              ),
              const SizedBox(width: 4),
              Text(
                '/ 100',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: muted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: score / 100,
              minHeight: 8,
              backgroundColor: subtleBg,
              valueColor: AlwaysStoppedAnimation(color),
            ),
          ),

          // Deduction breakdown
          if (deductions.isNotEmpty) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: subtleBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: innerBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Text(
                        'DEDUCTION BREAKDOWN',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.7,
                          color: muted,
                        ),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: softBg,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '${deductions.length} ${deductions.length == 1 ? 'item' : 'items'}',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: color,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  for (var i = 0; i < visibleDeductions.length; i++) ...[
                    if (i > 0)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Divider(height: 1, color: dividerColor),
                      ),
                    _deductionRow(
                      item: visibleDeductions[i],
                      dark: dark,
                      ink: ink,
                      muted: muted,
                    ),
                  ],
                  if (deductions.length > 5) ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        style: TextButton.styleFrom(
                          foregroundColor: palette.link,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 4,
                          ),
                          visualDensity: VisualDensity.compact,
                          textStyle: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        onPressed: () => setState(
                          () => _showAllDeductions = !_showAllDeductions,
                        ),
                        icon: Icon(
                          _showAllDeductions
                              ? Icons.expand_less_rounded
                              : Icons.expand_more_rounded,
                          size: 18,
                        ),
                        label: Text(
                          _showAllDeductions
                              ? 'Show fewer'
                              : 'Show all ${deductions.length} deductions',
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ] else if (score == 100) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: dark ? const Color(0x2610B981) : const Color(0xFFECFDF5),
                borderRadius: BorderRadius.circular(13),
                border: Border.all(
                  color: const Color(0xFF10B981).withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.verified_rounded,
                    size: 17,
                    color: dark
                        ? const Color(0xFF6EE7B7)
                        : const Color(0xFF059669),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'No deductions this month — great work!',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: dark
                            ? const Color(0xFF6EE7B7)
                            : const Color(0xFF047857),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: subtleBg,
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: innerBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'SCORING RULES',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.7,
                    color: muted,
                  ),
                ),
                const SizedBox(height: 8),
                _ruleRow(
                  badge: '−5 pts',
                  text: 'Per overdue task or unexcused absence',
                  color: dark
                      ? const Color(0xFFFCA5A5)
                      : const Color(0xFFDC2626),
                  bg: dark ? const Color(0x33EF4444) : const Color(0xFFFEF2F2),
                  textColor: muted,
                ),
                const SizedBox(height: 6),
                _ruleRow(
                  badge: '−2 pts',
                  text: 'Per late clock-in (up to 1 hr) or attitude penalty',
                  color: dark
                      ? const Color(0xFFFCD34D)
                      : const Color(0xFFD97706),
                  bg: dark ? const Color(0x33F59E0B) : const Color(0xFFFFFBEB),
                  textColor: muted,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _deductionRow({
    required _Row item,
    required bool dark,
    required Color ink,
    required Color muted,
  }) {
    final kind = (item['kind'] ?? '').toString();
    final points = item['points'] as int? ?? 0;
    final label = (item['label'] ?? 'Performance deduction').toString();
    final detail = (item['detail'] ?? '').toString().trim();
    final isSevere = points <= -5;
    final badgeColor = isSevere
        ? (dark ? const Color(0xFFFCA5A5) : const Color(0xFFDC2626))
        : (dark ? const Color(0xFFFCD34D) : const Color(0xFFD97706));
    final badgeBg = isSevere
        ? (dark ? const Color(0x33EF4444) : const Color(0xFFFEF2F2))
        : (dark ? const Color(0x33F59E0B) : const Color(0xFFFFFBEB));
    final icon = switch (kind) {
      'absent' => Icons.person_off_outlined,
      'late_clock_in' => Icons.schedule_rounded,
      'overdue' => Icons.assignment_late_outlined,
      'attitude' => Icons.report_outlined,
      _ => Icons.remove_circle_outline_rounded,
    };

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: badgeBg,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 15, color: badgeColor),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: ink,
                  height: 1.25,
                ),
              ),
              if (detail.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  detail,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: muted,
                    height: 1.3,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
          decoration: BoxDecoration(
            color: badgeBg,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            '${points < 0 ? '−' : ''}${points.abs()}',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: badgeColor,
            ),
          ),
        ),
      ],
    );
  }

  Widget _ruleRow({
    required String badge,
    required String text,
    required Color color,
    required Color bg,
    required Color textColor,
  }) => Row(
    children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(7),
        ),
        child: Text(
          badge,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          text,
          style: TextStyle(fontSize: 12.5, color: textColor, height: 1.3),
        ),
      ),
    ],
  );

  Widget _historyView(BuildContext context, NeomorphicPalette palette) =>
      FutureBuilder(
        future: _history ??= _loadHistory(),
        builder: (context, snapshot) {
          final waiting = snapshot.connectionState != ConnectionState.done;
          final data = waiting ? null : snapshot.data;
          return RefreshIndicator(
            color: palette.link,
            onRefresh: () async {
              final next = _loadHistory();
              setState(() => _history = next);
              try {
                await next;
              } catch (_) {}
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
              children: [
                _monthCard(context, palette, data, loading: waiting),
                if (!waiting && data == null) ...[
                  const SizedBox(height: 12),
                  _retry(
                    palette,
                    'Attendance history could not be loaded.',
                    () => setState(() => _history = _loadHistory()),
                  ),
                ],
              ],
            ),
          );
        },
      );

  Widget _monthCard(
    BuildContext context,
    NeomorphicPalette palette,
    _Row? data, {
    required bool loading,
  }) {
    final today = malaysiaToday();
    final isCurrentMonth =
        today.year == _month.year && today.month == _month.month;
    final attended = data?['attended_days'] as int?;
    final scheduled = data?['scheduled_days'] as int?;
    final days = (data?['days'] as List?)?.cast<_Row>();
    final dark = palette.dark;
    final innerBorder = dark
        ? Colors.white.withValues(alpha: 0.1)
        : Colors.white.withValues(alpha: 0.85);
    final subtleBg = dark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.white.withValues(alpha: 0.56);
    final accent = dark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB);
    final accentSoft = dark
        ? const Color(0x333B82F6)
        : const Color(0xFFEFF6FF);

    return NeomorphicPanel(
      palette: palette,
      prominent: true,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Month Switcher Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            decoration: BoxDecoration(
              color: subtleBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: innerBorder),
            ),
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Previous month',
                  onPressed: () => _changeMonth(-1),
                  icon: Icon(Icons.chevron_left_rounded, color: palette.ink),
                ),
                Expanded(
                  child: Text(
                    MaterialLocalizations.of(context).formatMonthYear(_month),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.2,
                      color: palette.ink,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Next month',
                  onPressed: isCurrentMonth ? null : () => _changeMonth(1),
                  icon: Icon(
                    Icons.chevron_right_rounded,
                    color: isCurrentMonth
                        ? palette.muted.withValues(alpha: 0.35)
                        : palette.ink,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          if (loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Center(child: CircularProgressIndicator()),
            )
          else ...[
            Row(
              children: [
                AttendanceRateRing(
                  attended: attended,
                  scheduled: scheduled,
                  palette: palette,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Monthly attendance rate',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: palette.ink,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        scheduled == null
                            ? 'No attendance summary available.'
                            : scheduled == 0
                            ? 'No scheduled days counted for this month.'
                            : '$attended of $scheduled scheduled days attended',
                        style: TextStyle(
                          fontSize: 13,
                          color: palette.muted,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (days != null) ...[
              const SizedBox(height: 18),
              FilledButton.tonalIcon(
                style: FilledButton.styleFrom(
                  backgroundColor: accentSoft,
                  foregroundColor: accent,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 13,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(13),
                  ),
                ),
                onPressed: () => Navigator.of(context).push<void>(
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
                icon: const Icon(Icons.calendar_month_outlined, size: 19),
                label: const Text(
                  'View daily attendance log',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ],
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
  ) => NeomorphicPanel(
    palette: palette,
    padding: const EdgeInsets.all(20),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(
          Icons.error_outline_rounded,
          color: Color(0xFFEF4444),
          size: 28,
        ),
        const SizedBox(height: 10),
        Text(
          message,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: palette.ink,
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.tonal(
          onPressed: retry,
          child: const Text(
            'Retry',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );
}
