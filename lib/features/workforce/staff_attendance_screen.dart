import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/theme/neomorphic_theme.dart';
import '../corrective/corrective_repository.dart';
import '../corrective/corrective_widgets.dart';
import '../preventive/admin/admin_location_picker.dart' show ModernAdminPalette;

class StaffAttendanceScreen extends StatefulWidget {
  const StaffAttendanceScreen(
    this.client, {
    super.key,
    this.administrator = false,
    this.embedded = false,
  });

  final SupabaseClient client;
  final bool administrator;
  final bool embedded;

  @override
  State<StaffAttendanceScreen> createState() => _StaffAttendanceScreenState();
}

class _StaffAttendanceScreenState extends State<StaffAttendanceScreen> {
  final _searchController = TextEditingController();
  late var _data = _load();
  bool _busy = false;
  String? _error;
  String _search = '';
  String _dutyFilter = 'all';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<(CorrectiveRow, List<CorrectiveRow>)> _load() async {
    final clock = await widget.client.rpc<CorrectiveRow>('staff_clock');
    final scores = await widget.client.rpc<List<dynamic>>('staff_performance');
    return (clock, correctiveRows(scores));
  }

  void _reload() => setState(() => _data = _load());

  Future<void> _clock(String action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.client.rpc('staff_clock', params: {'action': action});
      if (mounted) setState(() => _data = _load());
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Attendance could not be saved. Try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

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

  int _intOf(Object? value) =>
      value is num ? value.toInt() : int.tryParse('$value') ?? 0;

  @override
  Widget build(BuildContext context) {
    if (!widget.administrator) {
      return NeomorphicPage(title: 'Attendance', builder: (_, _) => _workerBody());
    }
    if (widget.embedded) {
      return _adminBody();
    }
    return Scaffold(
      backgroundColor: ModernAdminPalette.canvas,
      appBar: AppBar(title: const Text('Staff attendance & performance')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: _adminBody(),
      ),
    );
  }

  Widget _adminBody() => Padding(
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
                    Icons.punch_clock_outlined,
                    color: ModernAdminPalette.indigo,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 14),
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Staff attendance & performance',
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.6,
                        color: ModernAdminPalette.ink,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Monitor daily clock-in status and monthly performance scores across campus staff.',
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

        FutureBuilder<(CorrectiveRow, List<CorrectiveRow>)>(
          future: _data,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return Container(
                padding: const EdgeInsets.symmetric(vertical: 56),
                decoration: BoxDecoration(
                  color: ModernAdminPalette.surface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: ModernAdminPalette.border),
                  boxShadow: ModernAdminPalette.cardShadow,
                ),
                child: const Center(
                  child: CircularProgressIndicator(
                    color: ModernAdminPalette.indigo,
                  ),
                ),
              );
            }
            final data = snapshot.data;
            if (data == null) {
              return Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: ModernAdminPalette.surface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: ModernAdminPalette.roseBorder),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      color: ModernAdminPalette.rose,
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Text(
                        'Attendance and performance data could not be loaded.',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: ModernAdminPalette.roseDark,
                        ),
                      ),
                    ),
                    FilledButton.tonal(
                      style: FilledButton.styleFrom(
                        backgroundColor: ModernAdminPalette.indigoSoft,
                        foregroundColor: ModernAdminPalette.indigoDark,
                      ),
                      onPressed: _reload,
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              );
            }

            final (clock, scores) = data;
            final clockIn = DateTime.tryParse(
              clock['clock_in']?.toString() ?? '',
            );
            final clockOut = DateTime.tryParse(
              clock['clock_out']?.toString() ?? '',
            );

            final totalStaff = scores.length;
            final onDutyCount = scores.where((r) => r['on_duty'] == true).length;
            final avgScore = totalStaff == 0
                ? 100
                : (scores.fold<int>(0, (sum, r) => sum + _intOf(r['score'])) /
                          totalStaff)
                      .round();
            final attentionCount = scores
                .where((r) => _intOf(r['score']) < 80)
                .length;

            final q = _search.trim().toLowerCase();
            final filteredScores = [
              for (final row in scores)
                if ((_dutyFilter == 'all' ||
                        (_dutyFilter == 'on_duty' && row['on_duty'] == true) ||
                        (_dutyFilter == 'off_duty' &&
                            row['on_duty'] != true)) &&
                    (q.isEmpty ||
                        (row['name'] ?? '')
                            .toString()
                            .toLowerCase()
                            .contains(q)))
                  row,
            ];

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Today's Admin Attendance Card
                _buildTodayClockCard(clockIn, clockOut),
                const SizedBox(height: 18),

                // KPI Summary Row
                Wrap(
                  spacing: 14,
                  runSpacing: 14,
                  children: [
                    _AttendanceKpiTile(
                      icon: Icons.groups_outlined,
                      iconColor: ModernAdminPalette.indigo,
                      iconBg: ModernAdminPalette.indigoSoft,
                      label: 'Total staff',
                      value: '$totalStaff',
                      badge: 'Active roster',
                      badgeColor: ModernAdminPalette.indigoDark,
                      badgeBg: ModernAdminPalette.indigoSoft,
                    ),
                    _AttendanceKpiTile(
                      icon: Icons.how_to_reg_outlined,
                      iconColor: ModernAdminPalette.emerald,
                      iconBg: ModernAdminPalette.emeraldSoft,
                      label: 'On duty today',
                      value: '$onDutyCount',
                      badge: totalStaff == 0
                          ? '0%'
                          : '${((onDutyCount / totalStaff) * 100).round()}% active',
                      badgeColor: ModernAdminPalette.emeraldDark,
                      badgeBg: ModernAdminPalette.emeraldSoft,
                    ),
                    _AttendanceKpiTile(
                      icon: Icons.insights_rounded,
                      iconColor: avgScore >= 85
                          ? ModernAdminPalette.emerald
                          : avgScore >= 70
                          ? ModernAdminPalette.amber
                          : ModernAdminPalette.rose,
                      iconBg: avgScore >= 85
                          ? ModernAdminPalette.emeraldSoft
                          : avgScore >= 70
                          ? ModernAdminPalette.amberSoft
                          : ModernAdminPalette.roseSoft,
                      label: 'Average monthly score',
                      value: '$avgScore / 100',
                      badge: avgScore >= 85
                          ? 'Strong'
                          : avgScore >= 70
                          ? 'Moderate'
                          : 'Needs focus',
                      badgeColor: avgScore >= 85
                          ? ModernAdminPalette.emeraldDark
                          : avgScore >= 70
                          ? ModernAdminPalette.amberDark
                          : ModernAdminPalette.roseDark,
                      badgeBg: avgScore >= 85
                          ? ModernAdminPalette.emeraldSoft
                          : avgScore >= 70
                          ? ModernAdminPalette.amberSoft
                          : ModernAdminPalette.roseSoft,
                    ),
                    _AttendanceKpiTile(
                      icon: attentionCount == 0
                          ? Icons.verified_outlined
                          : Icons.warning_amber_rounded,
                      iconColor: attentionCount == 0
                          ? ModernAdminPalette.emerald
                          : ModernAdminPalette.amber,
                      iconBg: attentionCount == 0
                          ? ModernAdminPalette.emeraldSoft
                          : ModernAdminPalette.amberSoft,
                      label: 'Below 80 score',
                      value: '$attentionCount',
                      badge: attentionCount == 0 ? 'All healthy' : 'Review',
                      badgeColor: attentionCount == 0
                          ? ModernAdminPalette.emeraldDark
                          : ModernAdminPalette.amberDark,
                      badgeBg: attentionCount == 0
                          ? ModernAdminPalette.emeraldSoft
                          : ModernAdminPalette.amberSoft,
                    ),
                  ],
                ),
                const SizedBox(height: 20),

                // Monthly Performance Table Card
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
                      // Section Header + Rule Pill
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 12,
                              runSpacing: 8,
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                const Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Monthly performance score',
                                      style: TextStyle(
                                        fontSize: 17,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -0.3,
                                        color: ModernAdminPalette.ink,
                                      ),
                                    ),
                                    SizedBox(height: 3),
                                    Text(
                                      '−5 per overdue task or absence · −2 per clock-in up to one hour late or recorded attitude penalty.',
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: ModernAdminPalette.inkMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            // Search + Duty Filter Toolbar
                            Wrap(
                              spacing: 12,
                              runSpacing: 10,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    minWidth: 240,
                                    maxWidth: 360,
                                  ),
                                  child: TextField(
                                    controller: _searchController,
                                    onChanged: (value) =>
                                        setState(() => _search = value),
                                    decoration: InputDecoration(
                                      hintText: 'Search staff member…',
                                      hintStyle: const TextStyle(
                                        color: ModernAdminPalette.inkFaint,
                                        fontSize: 13.5,
                                      ),
                                      prefixIcon: const Icon(
                                        Icons.search_rounded,
                                        size: 20,
                                        color: ModernAdminPalette.inkMuted,
                                      ),
                                      suffixIcon: _search.isNotEmpty
                                          ? IconButton(
                                              tooltip: 'Clear search',
                                              icon: const Icon(
                                                Icons.close_rounded,
                                                size: 18,
                                                color:
                                                    ModernAdminPalette.inkMuted,
                                              ),
                                              onPressed: () {
                                                _searchController.clear();
                                                setState(() => _search = '');
                                              },
                                            )
                                          : null,
                                      filled: true,
                                      fillColor: ModernAdminPalette.subtle,
                                      isDense: true,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                            horizontal: 14,
                                            vertical: 12,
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
                                Container(
                                  padding: const EdgeInsets.all(3),
                                  decoration: BoxDecoration(
                                    color: ModernAdminPalette.subtle,
                                    borderRadius: BorderRadius.circular(11),
                                    border: Border.all(
                                      color: ModernAdminPalette.border,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      for (final (value, label) in const [
                                        ('all', 'All'),
                                        ('on_duty', 'On duty'),
                                        ('off_duty', 'Off duty'),
                                      ])
                                        InkWell(
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                          onTap: () => setState(
                                            () => _dutyFilter = value,
                                          ),
                                          child: AnimatedContainer(
                                            duration: const Duration(
                                              milliseconds: 140,
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 13,
                                              vertical: 8,
                                            ),
                                            decoration: BoxDecoration(
                                              color: _dutyFilter == value
                                                  ? ModernAdminPalette.surface
                                                  : Colors.transparent,
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              boxShadow: _dutyFilter == value
                                                  ? const [
                                                      BoxShadow(
                                                        color: Color(
                                                          0x120F172A,
                                                        ),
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
                                                color: _dutyFilter == value
                                                    ? ModernAdminPalette
                                                          .indigoDark
                                                    : ModernAdminPalette
                                                          .inkMuted,
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const Divider(
                        height: 1,
                        color: ModernAdminPalette.border,
                      ),

                      if (filteredScores.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 24,
                            vertical: 48,
                          ),
                          child: Center(
                            child: Column(
                              children: [
                                Container(
                                  width: 52,
                                  height: 52,
                                  decoration: BoxDecoration(
                                    color: ModernAdminPalette.subtle,
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: const Icon(
                                    Icons.people_outline_rounded,
                                    size: 26,
                                    color: ModernAdminPalette.inkFaint,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  scores.isEmpty
                                      ? 'No staff records yet'
                                      : 'No matching staff members',
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: ModernAdminPalette.ink,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                const Text(
                                  'Try adjusting your search or duty filter.',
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
                        _buildScoresTable(filteredScores),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ],
    ),
  );

  Widget _buildTodayClockCard(DateTime? clockIn, DateTime? clockOut) {
    final isDone = clockOut != null;
    final isIn = clockIn != null && !isDone;
    final statusLabel = isDone
        ? 'Shift completed'
        : isIn
        ? 'Clocked in'
        : 'Waiting for clock-in';
    final (badgeBg, badgeBorder, badgeDot, badgeFg) = isDone
        ? (
            ModernAdminPalette.indigoSoft,
            ModernAdminPalette.indigoBorder,
            ModernAdminPalette.indigo,
            ModernAdminPalette.indigoDark,
          )
        : isIn
        ? (
            ModernAdminPalette.emeraldSoft,
            ModernAdminPalette.emeraldBorder,
            ModernAdminPalette.emerald,
            ModernAdminPalette.emeraldDark,
          )
        : (
            ModernAdminPalette.amberSoft,
            ModernAdminPalette.amberBorder,
            ModernAdminPalette.amber,
            ModernAdminPalette.amberDark,
          );

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: ModernAdminPalette.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: ModernAdminPalette.border),
        boxShadow: ModernAdminPalette.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: badgeBg,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: badgeBorder),
                    ),
                    child: Icon(
                      Icons.fingerprint_rounded,
                      color: badgeFg,
                      size: 23,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 10,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          const Text(
                            'Today’s attendance',
                            style: TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w800,
                              color: ModernAdminPalette.ink,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: badgeBg,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: badgeBorder),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.circle, size: 7, color: badgeDot),
                                const SizedBox(width: 6),
                                Text(
                                  statusLabel,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: badgeFg,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 14,
                        runSpacing: 4,
                        children: [
                          Text(
                            clockIn == null
                                ? 'Not yet clocked in today'
                                : 'Clock in · ${correctiveTime(clockIn)}',
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                              color: ModernAdminPalette.inkSecondary,
                            ),
                          ),
                          if (clockOut != null)
                            Text(
                              'Clock out · ${correctiveTime(clockOut)}',
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500,
                                color: ModernAdminPalette.inkSecondary,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
              if (clockOut == null)
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: clockIn == null
                        ? ModernAdminPalette.indigo
                        : ModernAdminPalette.emerald,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 14,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: _busy
                      ? null
                      : () => _clock(clockIn == null ? 'in' : 'out'),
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
                          clockIn == null
                              ? Icons.login_rounded
                              : Icons.logout_rounded,
                          size: 18,
                        ),
                  label: Text(
                    clockIn == null ? 'Clock in' : 'Clock out',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                ),
            ],
          ),
          if (_error case final error?) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: ModernAdminPalette.roseSoft,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: ModernAdminPalette.roseBorder),
              ),
              child: Text(
                error,
                style: const TextStyle(
                  fontSize: 13,
                  color: ModernAdminPalette.roseDark,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildScoresTable(List<CorrectiveRow> rows) {
    const attendanceWidth = 118.0;
    const scoreWidth = 176.0;
    const metricWidth = 112.0;
    const minNameWidth = 190.0;
    const horizontalPadding = 32.0;
    const minTableWidth =
        horizontalPadding +
        minNameWidth +
        attendanceWidth +
        scoreWidth +
        metricWidth * 4;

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
                    Expanded(child: _StaffHeader('STAFF MEMBER')),
                    SizedBox(
                      width: attendanceWidth,
                      child: _StaffHeader('ATTENDANCE'),
                    ),
                    SizedBox(
                      width: scoreWidth,
                      child: _StaffHeader('PERFORMANCE SCORE'),
                    ),
                    SizedBox(
                      width: metricWidth,
                      child: Center(child: _StaffHeader('ABSENCES')),
                    ),
                    SizedBox(
                      width: metricWidth,
                      child: Center(child: _StaffHeader('OVERDUE')),
                    ),
                    SizedBox(
                      width: metricWidth,
                      child: Center(child: _StaffHeader('LATE IN')),
                    ),
                    SizedBox(
                      width: metricWidth,
                      child: Center(child: _StaffHeader('PENALTIES')),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: ModernAdminPalette.border),
              for (var i = 0; i < rows.length; i++) ...[
                if (i > 0)
                  const Divider(height: 1, color: ModernAdminPalette.border),
                _buildScoreRow(
                  rows[i],
                  attendanceWidth: attendanceWidth,
                  scoreWidth: scoreWidth,
                  metricWidth: metricWidth,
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

  Widget _buildScoreRow(
    CorrectiveRow row, {
    required double attendanceWidth,
    required double scoreWidth,
    required double metricWidth,
  }) {
    final name = (row['name'] ?? 'Staff').toString();
    final onDuty = row['on_duty'] == true;
    final score = _intOf(row['score']).clamp(0, 100);
    final absences = _intOf(row['absences']);
    final overdue = _intOf(row['late']);
    final lateIn = _intOf(row['late_clock_ins']);
    final penalties = _intOf(row['attitude_penalties']);

    final (scoreFg, scoreBg, scoreBar) = score >= 85
        ? (
            ModernAdminPalette.emeraldDark,
            ModernAdminPalette.emeraldSoft,
            ModernAdminPalette.emerald,
          )
        : score >= 70
        ? (
            ModernAdminPalette.amberDark,
            ModernAdminPalette.amberSoft,
            ModernAdminPalette.amber,
          )
        : (
            ModernAdminPalette.roseDark,
            ModernAdminPalette.roseSoft,
            ModernAdminPalette.rose,
          );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Staff member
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
                      _initials(name),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: ModernAdminPalette.indigoDark,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: ModernAdminPalette.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          // Attendance
          SizedBox(
            width: attendanceWidth,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: onDuty
                      ? ModernAdminPalette.emeraldSoft
                      : ModernAdminPalette.subtle,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: onDuty
                        ? ModernAdminPalette.emeraldBorder
                        : ModernAdminPalette.border,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.circle,
                      size: 7,
                      color: onDuty
                          ? ModernAdminPalette.emerald
                          : ModernAdminPalette.inkFaint,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      onDuty ? 'On duty' : 'Off duty',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: onDuty
                            ? ModernAdminPalette.emeraldDark
                            : ModernAdminPalette.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          // Performance Score + Mini Bar
          SizedBox(
            width: scoreWidth,
            child: Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: scoreBg,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '$score / 100',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: scoreFg,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: score / 100,
                        minHeight: 6,
                        backgroundColor: ModernAdminPalette.subtle,
                        valueColor: AlwaysStoppedAnimation(scoreBar),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          // Deduction Counters
          SizedBox(
            width: metricWidth,
            child: Center(child: _countPill(absences, severe: true)),
          ),
          SizedBox(
            width: metricWidth,
            child: Center(child: _countPill(overdue, severe: true)),
          ),
          SizedBox(
            width: metricWidth,
            child: Center(child: _countPill(lateIn, severe: false)),
          ),
          SizedBox(
            width: metricWidth,
            child: Center(child: _countPill(penalties, severe: true)),
          ),
        ],
      ),
    );
  }

  Widget _countPill(int count, {required bool severe}) {
    if (count == 0) {
      return const Text(
        '0',
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: ModernAdminPalette.inkFaint,
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: severe
            ? ModernAdminPalette.roseSoft
            : ModernAdminPalette.amberSoft,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: severe
              ? ModernAdminPalette.roseBorder
              : ModernAdminPalette.amberBorder,
        ),
      ),
      child: Text(
        '$count',
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w800,
          color: severe
              ? ModernAdminPalette.roseDark
              : ModernAdminPalette.amberDark,
        ),
      ),
    );
  }

  Widget _workerBody() => FutureBuilder(
    future: _data,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      final data = snapshot.data;
      if (data == null) {
        return Padding(
          padding: const EdgeInsets.all(20),
          child: CorrectiveMessage(
            'Attendance could not be loaded.',
            onRetry: _reload,
          ),
        );
      }
      final (clock, scores) = data;
      final clockIn = DateTime.tryParse(clock['clock_in']?.toString() ?? '');
      final clockOut = DateTime.tryParse(clock['clock_out']?.toString() ?? '');
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          CorrectivePanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const CorrectiveHeading('Today’s attendance'),
                Text(
                  clockIn == null
                      ? 'Waiting for clock-in'
                      : 'Clocked in ${correctiveTime(clockIn)}',
                ),
                if (clockOut != null)
                  Text('Clocked out ${correctiveTime(clockOut)}'),
                if (_error case final error?) CorrectiveMessage(error),
                if (clockOut == null)
                  FilledButton(
                    onPressed: _busy
                        ? null
                        : () => _clock(clockIn == null ? 'in' : 'out'),
                    child: Text(clockIn == null ? 'Clock in' : 'Clock out'),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const CorrectiveHeading('Monthly performance score'),
          const Text(
            '−5 per overdue task or absence. −2 per clock-in up to one hour late or recorded attitude penalty.',
          ),
          const SizedBox(height: 12),
          for (final row in scores)
            CorrectivePanel(child: Text('${row['score']} / 100')),
        ],
      );
    },
  );
}

class _AttendanceKpiTile extends StatelessWidget {
  const _AttendanceKpiTile({
    required this.icon,
    required this.iconColor,
    required this.iconBg,
    required this.label,
    required this.value,
    required this.badge,
    required this.badgeColor,
    required this.badgeBg,
  });

  final IconData icon;
  final Color iconColor;
  final Color iconBg;
  final String label;
  final String value;
  final String badge;
  final Color badgeColor;
  final Color badgeBg;

  @override
  Widget build(BuildContext context) => Container(
    width: 230,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: ModernAdminPalette.surface,
      borderRadius: BorderRadius.circular(15),
      border: Border.all(color: ModernAdminPalette.border),
      boxShadow: ModernAdminPalette.cardShadow,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(icon, color: iconColor, size: 19),
            ),
            const Spacer(),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: badgeBg,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                badge,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: badgeColor,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          value,
          style: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            color: ModernAdminPalette.ink,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: const TextStyle(
            fontSize: 12.5,
            color: ModernAdminPalette.inkMuted,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    ),
  );
}

class _StaffHeader extends StatelessWidget {
  const _StaffHeader(this.text);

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
