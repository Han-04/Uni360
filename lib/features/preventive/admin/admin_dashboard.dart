import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/account/account.dart';
import '../../../shared/account/account_controller.dart';
import '../../../shared/account/account_repository.dart';
import '../../corrective/corrective_admin.dart';
import '../../corrective/corrective_repository.dart';
import '../../workforce/staff_attendance_screen.dart';
import 'admin_accounts.dart';
import 'admin_approvals.dart';
import 'admin_catalog.dart';
import 'admin_cleaning_optimizer.dart';
import 'admin_data.dart';
import 'admin_fixed_patrol.dart';
import 'admin_leave_requests.dart';
import 'admin_location_picker.dart' show ModernAdminPalette;
import 'admin_overview.dart';
import 'admin_overdue_tasks.dart';
import 'admin_scheduling.dart';
import 'admin_workforce.dart';
import 'modern_admin_theme.dart';

class AdminDashboard extends StatelessWidget {
  const AdminDashboard({
    super.key,
    required this.accounts,
    required this.data,
    this.corrective,
  });
  final AccountController accounts;
  final AdminData data;
  final CorrectiveRepository? corrective;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: accounts,
    builder: (context, _) {
      final account = accounts.account;
      if (account == null) return _AdminSignIn(accounts: accounts);
      if (!account.role.isAdministrator) {
        return Scaffold(
          backgroundColor: ModernAdminPalette.canvas,
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Container(
                  padding: const EdgeInsets.all(28),
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.surface,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: ModernAdminPalette.border),
                    boxShadow: ModernAdminPalette.cardShadow,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: ModernAdminPalette.amberSoft,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: ModernAdminPalette.amberBorder,
                          ),
                        ),
                        child: const Icon(
                          Icons.shield_outlined,
                          color: ModernAdminPalette.amberDark,
                          size: 26,
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Administrator access required',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                          color: ModernAdminPalette.ink,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'An Administrator or Super Administrator account is required to open Uni360 Administration.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13.5,
                          color: ModernAdminPalette.inkMuted,
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: 22),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: ModernAdminPalette.indigo,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 22,
                            vertical: 14,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(11),
                          ),
                        ),
                        onPressed: accounts.signOut,
                        icon: const Icon(Icons.logout_rounded, size: 18),
                        label: const Text(
                          'Sign out',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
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
      return _Workspace(
        data: data,
        account: account,
        signOut: accounts.signOut,
        corrective: corrective,
      );
    },
  );
}

class _AdminSignIn extends StatefulWidget {
  const _AdminSignIn({required this.accounts});
  final AccountController accounts;

  @override
  State<_AdminSignIn> createState() => _AdminSignInState();
}

class _AdminSignInState extends State<_AdminSignIn> {
  final email = TextEditingController();
  final password = TextEditingController();
  final form = GlobalKey<FormState>();
  bool hidePassword = true;
  String? error;

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  InputDecoration _inputDecoration({
    required String label,
    required String hint,
    required IconData icon,
    Widget? suffixIcon,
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
    prefixIcon: Icon(icon, size: 20, color: ModernAdminPalette.inkMuted),
    suffixIcon: suffixIcon,
    filled: true,
    fillColor: ModernAdminPalette.subtle,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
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

  Future<void> signIn() async {
    if (widget.accounts.busy || !form.currentState!.validate()) return;
    setState(() => error = null);
    try {
      await widget.accounts.signIn(
        email.text,
        password.text,
        administratorOnly: true,
      );
    } on AccountException catch (failure) {
      if (mounted) setState(() => error = failure.message);
    } catch (_) {
      if (mounted) setState(() => error = 'Sign-in is unavailable. Try again.');
    } finally {
      if (mounted) password.clear();
    }
  }

  Widget _featurePill(IconData icon, String title, String subtitle) =>
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: ModernAdminPalette.indigo.withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 19, color: const Color(0xFFA5B4FC)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: Color(0xFF94A3B8),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final busy = widget.accounts.busy;
    final message = error ?? widget.accounts.sessionMessage;
    return Scaffold(
      backgroundColor: ModernAdminPalette.canvas,
      body: LayoutBuilder(
        builder: (context, size) {
          final wide = size.maxWidth >= 880;
          return Row(
            children: [
              if (wide)
                Expanded(
                  flex: 5,
                  child: Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Color(0xFF0F172A),
                          Color(0xFF171E3A),
                          Color(0xFF1E1B4B),
                        ],
                      ),
                      border: Border(
                        right: BorderSide(color: Color(0xFF1E293B)),
                      ),
                    ),
                    child: SafeArea(
                      child: Padding(
                        padding: const EdgeInsets.all(44),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const _Brand(),
                            const Spacer(),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: ModernAdminPalette.indigo.withValues(
                                  alpha: 0.22,
                                ),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: ModernAdminPalette.indigo.withValues(
                                    alpha: 0.45,
                                  ),
                                ),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.verified_user_outlined,
                                    size: 14,
                                    color: Color(0xFFA5B4FC),
                                  ),
                                  SizedBox(width: 6),
                                  Text(
                                    'Administrator Portal',
                                    style: TextStyle(
                                      color: Color(0xFFC7D2FE),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 18),
                            const Text(
                              'Campus operations,\nunified in one place.',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 34,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.9,
                                height: 1.15,
                              ),
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              'Manage preventive schedules, workforce attendance, campus facilities, and task approvals with real-time visibility.',
                              style: TextStyle(
                                color: Color(0xFF94A3B8),
                                fontSize: 14.5,
                                height: 1.55,
                              ),
                            ),
                            const SizedBox(height: 28),
                            _featurePill(
                              Icons.auto_awesome_rounded,
                              'OR-Tools Smart Scheduling',
                              'Automated daily, weekly, monthly & event task optimization',
                            ),
                            const SizedBox(height: 10),
                            _featurePill(
                              Icons.route_rounded,
                              'QR Checkpoints & Route Replay',
                              'Track security patrol checkpoints across TAR UMT campus',
                            ),
                            const SizedBox(height: 10),
                            _featurePill(
                              Icons.groups_outlined,
                              'Workforce & Leave Control',
                              'Live attendance, performance scoring, and instant coverage',
                            ),
                            const Spacer(),
                            const Text(
                              'Uni360 · Campus Facilities & Preventive Operations',
                              style: TextStyle(
                                color: Color(0xFF64748B),
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              Expanded(
                flex: 6,
                child: SafeArea(
                  child: Stack(
                    children: [
                      if (Navigator.canPop(context))
                        Positioned(
                          top: 16,
                          left: 16,
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: ModernAdminPalette.inkSecondary,
                              backgroundColor: ModernAdminPalette.surface,
                              side: const BorderSide(
                                color: ModernAdminPalette.border,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            onPressed: () => Navigator.of(context).pop(),
                            icon: const Icon(
                              Icons.arrow_back_rounded,
                              size: 17,
                              color: ModernAdminPalette.indigo,
                            ),
                            label: const Text(
                              'Back',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(24, 64, 24, 32),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 440),
                            child: Container(
                              padding: const EdgeInsets.all(32),
                              decoration: BoxDecoration(
                                color: ModernAdminPalette.surface,
                                borderRadius: BorderRadius.circular(22),
                                border: Border.all(
                                  color: ModernAdminPalette.border,
                                ),
                                boxShadow: ModernAdminPalette.cardShadow,
                              ),
                              child: Form(
                                key: form,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          width: 48,
                                          height: 48,
                                          decoration: BoxDecoration(
                                            color:
                                                ModernAdminPalette.indigoSoft,
                                            borderRadius: BorderRadius.circular(
                                              14,
                                            ),
                                            border: Border.all(
                                              color: ModernAdminPalette
                                                  .indigoBorder,
                                            ),
                                          ),
                                          child: const Icon(
                                            Icons.lock_person_outlined,
                                            color: ModernAdminPalette.indigo,
                                            size: 24,
                                          ),
                                        ),
                                        if (!wide) ...[
                                          const SizedBox(width: 12),
                                          const Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                'Uni360',
                                                style: TextStyle(
                                                  fontSize: 18,
                                                  fontWeight: FontWeight.w800,
                                                  color: ModernAdminPalette.ink,
                                                ),
                                              ),
                                              Text(
                                                'ADMIN CONSOLE',
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w700,
                                                  letterSpacing: 0.9,
                                                  color: ModernAdminPalette
                                                      .inkMuted,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ],
                                    ),
                                    const SizedBox(height: 20),
                                    const Text(
                                      'Administrator sign-in',
                                      style: TextStyle(
                                        fontSize: 24,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -0.5,
                                        color: ModernAdminPalette.ink,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    const Text(
                                      'Use your Uni360 Administrator or Super Administrator credentials to continue.',
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        color: ModernAdminPalette.inkMuted,
                                        height: 1.45,
                                      ),
                                    ),
                                    const SizedBox(height: 24),
                                    TextFormField(
                                      controller: email,
                                      enabled: !busy,
                                      keyboardType: TextInputType.emailAddress,
                                      autofillHints: const [
                                        AutofillHints.username,
                                      ],
                                      decoration: _inputDecoration(
                                        label: 'Email address',
                                        hint: 'admin@uni360.edu.my',
                                        icon: Icons.mail_outline_rounded,
                                      ),
                                      validator: (value) =>
                                          (value ?? '').contains('@')
                                          ? null
                                          : 'Enter your email address.',
                                    ),
                                    const SizedBox(height: 14),
                                    TextFormField(
                                      controller: password,
                                      enabled: !busy,
                                      obscureText: hidePassword,
                                      autofillHints: const [
                                        AutofillHints.password,
                                      ],
                                      decoration: _inputDecoration(
                                        label: 'Password',
                                        hint: 'Enter your password',
                                        icon: Icons.lock_outline_rounded,
                                        suffixIcon: IconButton(
                                          tooltip: hidePassword
                                              ? 'Show password'
                                              : 'Hide password',
                                          onPressed: () => setState(
                                            () => hidePassword = !hidePassword,
                                          ),
                                          icon: Icon(
                                            hidePassword
                                                ? Icons.visibility_outlined
                                                : Icons.visibility_off_outlined,
                                            size: 20,
                                            color: ModernAdminPalette.inkMuted,
                                          ),
                                        ),
                                      ),
                                      validator: (value) =>
                                          (value ?? '').isEmpty
                                          ? 'Enter your password.'
                                          : null,
                                      onFieldSubmitted: (_) => signIn(),
                                    ),
                                    if (message != null) ...[
                                      const SizedBox(height: 14),
                                      Container(
                                        padding: const EdgeInsets.all(12),
                                        decoration: BoxDecoration(
                                          color: ModernAdminPalette.roseSoft,
                                          borderRadius: BorderRadius.circular(
                                            11,
                                          ),
                                          border: Border.all(
                                            color:
                                                ModernAdminPalette.roseBorder,
                                          ),
                                        ),
                                        child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            const Icon(
                                              Icons.error_outline_rounded,
                                              size: 18,
                                              color: ModernAdminPalette.rose,
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Text(
                                                message,
                                                style: const TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w600,
                                                  color: ModernAdminPalette
                                                      .roseDark,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 22),
                                    FilledButton.icon(
                                      style: FilledButton.styleFrom(
                                        backgroundColor:
                                            ModernAdminPalette.indigo,
                                        foregroundColor: Colors.white,
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 16,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                        ),
                                      ),
                                      onPressed: busy ? null : signIn,
                                      icon: busy
                                          ? const SizedBox(
                                              width: 17,
                                              height: 17,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: Colors.white,
                                              ),
                                            )
                                          : const Icon(
                                              Icons.login_rounded,
                                              size: 19,
                                            ),
                                      label: Text(
                                        busy ? 'Signing in…' : 'Sign in',
                                        style: const TextStyle(
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Brand extends StatelessWidget {
  const _Brand();
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: ModernAdminPalette.indigo,
          borderRadius: BorderRadius.circular(11),
          boxShadow: const [
            BoxShadow(
              color: Color(0x4D4F46E5),
              blurRadius: 10,
              offset: Offset(0, 3),
            ),
          ],
        ),
        child: const Icon(Icons.shield_rounded, color: Colors.white, size: 21),
      ),
      const SizedBox(width: 12),
      const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Uni360',
            style: TextStyle(
              color: Colors.white,
              fontSize: 19,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
              height: 1.1,
            ),
          ),
          SizedBox(height: 2),
          Text(
            'ADMIN CONSOLE',
            style: TextStyle(
              color: Color(0xFF94A3B8),
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.0,
            ),
          ),
        ],
      ),
    ],
  );
}

class _Workspace extends StatefulWidget {
  const _Workspace({
    required this.account,
    required this.data,
    required this.signOut,
    this.corrective,
  });
  final Account account;
  final AdminData data;
  final VoidCallback signOut;
  final CorrectiveRepository? corrective;

  @override
  State<_Workspace> createState() => _WorkspaceState();
}

enum _AdminSection {
  overview('Schedule Task Overview', Icons.dashboard_outlined),
  accounts('Account Management', Icons.manage_accounts_outlined),
  reporters('Reporter Management', Icons.people_outline),
  workforce('Workforce Management', Icons.groups_outlined),
  facilities('Facilities', Icons.apartment_outlined),
  scheduling('Task Template', Icons.fact_check_outlined),
  autoSchedule('Auto Schedule Task', Icons.event_available_outlined),
  approvals('Task Approvals', Icons.fact_check_outlined),
  leave('Leave Request', Icons.event_busy_outlined),
  overdue('Overdue Tasks', Icons.warning_amber_rounded),
  attendance('Staff Attendance & Performance', Icons.punch_clock_outlined);

  const _AdminSection(this.label, this.icon);

  final String label;
  final IconData icon;
}

class _WorkspaceState extends State<_Workspace> {
  _AdminSection selected = _AdminSection.accounts;
  AdminOverviewDestination? overviewSchedule;
  CorrectiveAdminPage? correctivePage;
  int _correctiveSelection = 0;
  final _previousSections =
      <
        (_AdminSection, AdminOverviewDestination?, CorrectiveAdminPage?, bool)
      >[];

  void _rememberSection() => _previousSections.add((
    selected,
    overviewSchedule,
    correctivePage,
    patrolFromAlert,
  ));

  void _returnToPreviousSection() {
    if (_previousSections.isEmpty) return;
    setState(() {
      final (section, schedule, corrective, fromAlert) = _previousSections
          .removeLast();
      selected = section;
      overviewSchedule = schedule;
      correctivePage = corrective;
      patrolFromAlert = fromAlert;
    });
  }

  void _openCorrective(CorrectiveAdminPage page) {
    setState(() {
      if (correctivePage == page) {
        _correctiveSelection++;
      } else {
        _rememberSection();
        correctivePage = page;
      }
    });
  }

  int overdueCount = 0;
  int patrolGapCount = 0;
  bool patrolFromAlert = false;
  Timer? overdueTimer;
  VoidCallback? _stopCorrectiveAlerts;
  Timer? _correctiveAlertTimer;
  int _workerReviewCount = 0;
  int _workerReviewRefresh = 0;

  @override
  void initState() {
    super.initState();
    unawaited(refreshOverdueCount());
    unawaited(refreshPatrolGapCount());
    if (widget.corrective case final repository?) {
      unawaited(_refreshWorkerReviews());
      final channel = repository.watch('admin-worker-reviews', () {
        _correctiveAlertTimer?.cancel();
        _correctiveAlertTimer = Timer(
          const Duration(milliseconds: 250),
          _refreshWorkerReviews,
        );
      });
      _stopCorrectiveAlerts = () => unawaited(repository.unwatch(channel));
    }
    overdueTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      unawaited(refreshOverdueCount());
      unawaited(refreshPatrolGapCount());
      unawaited(_refreshWorkerReviews());
    });
  }

  @override
  void dispose() {
    overdueTimer?.cancel();
    _correctiveAlertTimer?.cancel();
    _stopCorrectiveAlerts?.call();
    super.dispose();
  }

  Future<void> _refreshWorkerReviews() async {
    final repository = widget.corrective;
    if (repository == null) return;
    final refresh = ++_workerReviewRefresh;
    try {
      final count = await repository.pendingWorkerReviews();
      if (mounted && refresh == _workerReviewRefresh && count != _workerReviewCount) {
        setState(() => _workerReviewCount = count);
      }
    } on Exception {
      // Retain the last count during a temporary connection failure.
    }
  }

  Future<void> refreshOverdueCount() async {
    try {
      final count = await widget.data.overdueCount();
      if (mounted && overdueCount != count) {
        setState(() => overdueCount = count);
      }
    } catch (_) {
      // Keep the last count during a temporary connection failure.
    }
  }

  Future<void> refreshPatrolGapCount() async {
    try {
      final count = await widget.data.fixedPatrolGapCount();
      if (mounted && patrolGapCount != count) {
        setState(() => patrolGapCount = count);
      }
    } catch (_) {
      // Keep the last count while the connection is unavailable.
    }
  }

  void select(_AdminSection section, {AdminOverviewDestination? schedule}) {
    setState(() {
      if (correctivePage != null ||
          selected != section ||
          overviewSchedule != schedule) {
        _rememberSection();
      }
      correctivePage = null;
      selected = section;
      overviewSchedule = schedule;
      patrolFromAlert = false;
    });
    if (section == _AdminSection.overdue) unawaited(refreshOverdueCount());
  }

  void openOverviewDestination(AdminOverviewDestination destination) {
    switch (destination) {
      case AdminOverviewDestination.scheduledToday:
      case AdminOverviewDestination.coverage:
        select(_AdminSection.autoSchedule, schedule: destination);
      case AdminOverviewDestination.overdue:
        select(_AdminSection.overdue);
      case AdminOverviewDestination.approvals:
        select(_AdminSection.approvals);
      case AdminOverviewDestination.leave:
        select(_AdminSection.leave);
    }
  }

  String _initials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'A';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return '${parts.first[0]}${parts[1][0]}'.toUpperCase();
  }

  Future<void> _confirmSignOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: ModernAdminPalette.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: ModernAdminPalette.roseSoft,
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(
                          color: ModernAdminPalette.roseBorder,
                        ),
                      ),
                      child: const Icon(
                        Icons.logout_rounded,
                        color: ModernAdminPalette.rose,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 14),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Sign out of Uni360?',
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                              color: ModernAdminPalette.ink,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'End your current administration session',
                            style: TextStyle(
                              fontSize: 13,
                              color: ModernAdminPalette.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.subtle,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: ModernAdminPalette.border),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: ModernAdminPalette.indigoSoft,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          _initials(widget.account.name),
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: ModernAdminPalette.indigoDark,
                          ),
                        ),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.account.name,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: ModernAdminPalette.ink,
                              ),
                            ),
                            Text(
                              widget.account.role.label,
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: ModernAdminPalette.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'You will need to sign in again with your administrator credentials to return to Uni360 Administration.',
                  style: TextStyle(
                    fontSize: 13.5,
                    color: ModernAdminPalette.inkSecondary,
                    height: 1.45,
                  ),
                ),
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
                      onPressed: () => Navigator.pop(dialogContext, false),
                      child: const Text(
                        'Cancel',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: ModernAdminPalette.rose,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 14,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(11),
                        ),
                      ),
                      onPressed: () => Navigator.pop(dialogContext, true),
                      icon: const Icon(Icons.logout_rounded, size: 18),
                      label: const Text(
                        'Sign out',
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
          ),
        ),
      ),
    );
    if (confirmed == true && mounted) {
      widget.signOut();
    }
  }

  Widget sidebar({required bool compact}) => Container(
    decoration: const BoxDecoration(
      color: Color(0xFF0F172A),
      border: Border(right: BorderSide(color: Color(0xFF1E293B))),
    ),
    child: Material(
      color: Colors.transparent,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(18, 20, 16, 18),
              child: _Brand(),
            ),
            const Divider(height: 1, color: Color(0xFF1E293B)),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(10, 14, 10, 14),
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(10, 2, 10, 8),
                    child: Text(
                      'GENERAL',
                      style: TextStyle(
                        color: Color(0xFF818CF8),
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.9,
                      ),
                    ),
                  ),
                  for (final section in const [
                    _AdminSection.accounts,
                    _AdminSection.reporters,
                    _AdminSection.workforce,
                    _AdminSection.facilities,
                  ])
                    _SidebarNavItem(
                      key: ValueKey(('admin-nav', section.label)),
                      label: section.label,
                      icon: section.icon,
                      selected: correctivePage == null && section == selected,
                      onTap: () {
                        select(section);
                        if (compact) Navigator.of(context).pop();
                      },
                    ),
                  if (widget.corrective != null)
                    _SidebarNavItem(
                      key: const ValueKey((
                        'corrective-nav',
                        CorrectiveAdminPage.settings,
                      )),
                      label: CorrectiveAdminPage.settings.label,
                      icon: CorrectiveAdminPage.settings.icon,
                      selected: correctivePage == CorrectiveAdminPage.settings,
                      onTap: () {
                        _openCorrective(CorrectiveAdminPage.settings);
                        if (compact) Navigator.of(context).pop();
                      },
                    ),
                  for (final section in const [
                    _AdminSection.leave,
                    _AdminSection.attendance,
                  ])
                    _SidebarNavItem(
                      key: ValueKey(('admin-nav', section.label)),
                      label: section.label,
                      icon: section.icon,
                      selected: correctivePage == null && section == selected,
                      onTap: () {
                        select(section);
                        if (compact) Navigator.of(context).pop();
                      },
                    ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                    child: Divider(height: 1, color: Color(0xFF1E293B)),
                  ),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(10, 2, 10, 8),
                    child: Text(
                      'PREVENTIVE MAINTENANCE',
                      style: TextStyle(
                        color: Color(0xFF818CF8),
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.9,
                      ),
                    ),
                  ),
                  for (final section in const [
                    _AdminSection.overview,
                    _AdminSection.scheduling,
                    _AdminSection.autoSchedule,
                    _AdminSection.approvals,
                    _AdminSection.overdue,
                  ])
                    _SidebarNavItem(
                      key: ValueKey(('admin-nav', section.label)),
                      label: section.label,
                      icon: section.icon,
                      selected: correctivePage == null && section == selected,
                      badgeCount: section == _AdminSection.overdue
                          ? overdueCount
                          : 0,
                      onTap: () {
                        select(section);
                        if (compact) Navigator.of(context).pop();
                      },
                    ),
                  if (widget.corrective != null) ...[
                    const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 12,
                      ),
                      child: Divider(height: 1, color: Color(0xFF1E293B)),
                    ),
                    const Padding(
                      padding: EdgeInsets.fromLTRB(10, 2, 10, 8),
                      child: Text(
                        'CORRECTIVE MAINTENANCE',
                        style: TextStyle(
                          color: Color(0xFF818CF8),
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.9,
                        ),
                      ),
                    ),
                    for (final page in const [
                      CorrectiveAdminPage.incidents,
                      CorrectiveAdminPage.dispatch,
                      CorrectiveAdminPage.assigned,
                      CorrectiveAdminPage.evidence,
                      CorrectiveAdminPage.analytics,
                    ])
                      _SidebarNavItem(
                        key: ValueKey(('corrective-nav', page)),
                        label: page.label,
                        icon: page.icon,
                        selected: correctivePage == page,
                        compact: true,
                        onTap: () {
                          _openCorrective(page);
                          if (compact) Navigator.of(context).pop();
                        },
                      ),
                  ],
                ],
              ),
            ),
            const Divider(height: 1, color: Color(0xFF1E293B)),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF1E293B),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFF334155)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: ModernAdminPalette.indigo,
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Text(
                            _initials(widget.account.name),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.account.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                widget.account.role.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xFF94A3B8),
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 11),
                    OutlinedButton.icon(
                      onPressed: () {
                        if (compact) Navigator.of(context).pop();
                        _confirmSignOut();
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFF8FAFC),
                        backgroundColor: const Color(0xFF0F172A),
                        side: const BorderSide(color: Color(0xFF334155)),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      icon: const Icon(
                        Icons.logout_rounded,
                        size: 16,
                        color: Color(0xFFFCA5A5),
                      ),
                      label: const Text(
                        'Sign out',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final corrective = widget.corrective;
    final superAdmin = widget.account.role == AccountRole.superAdministrator;
    return LayoutBuilder(
      builder: (context, size) {
        final compact = size.maxWidth < 820;
        final padding = EdgeInsets.all(compact ? 16 : 32);
        final section = switch (selected) {
          _AdminSection.overview => AdminOverview(
            data: data,
            open: openOverviewDestination,
          ),
          _AdminSection.accounts || _AdminSection.reporters => DialogTheme(
            data: DialogTheme.of(context)
                .copyWith(elevation: 28, shadowColor: const Color(0xA6142234)),
            child: AdminAccounts(
              key: ValueKey(selected),
              data: data,
              superAdmin: superAdmin,
              reportersOnly: selected == _AdminSection.reporters,
            ),
          ),
          _AdminSection.workforce => AdminWorkforce(data: data),
          _AdminSection.facilities => AdminFacilities(
            data: data,
            padding: padding,
          ),
          _AdminSection.autoSchedule when patrolFromAlert => AdminFixedPatrol(
            data: data,
            back: () => select(_AdminSection.autoSchedule),
          ),
          _AdminSection.autoSchedule when overviewSchedule != null => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: ModernAdminPalette.ink,
                    backgroundColor: ModernAdminPalette.surface,
                    side: const BorderSide(color: ModernAdminPalette.border),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                  ),
                  onPressed: () => select(_AdminSection.overview),
                  icon: const Icon(Icons.arrow_back_rounded, size: 17),
                  label: const Text(
                    'Back to Overview',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              AdminScheduledTasks(
                key: ValueKey(overviewSchedule),
                data: data,
                first: adminToday(),
                last:
                    overviewSchedule == AdminOverviewDestination.scheduledToday
                    ? adminToday()
                    : null,
                coverageOnly:
                    overviewSchedule == AdminOverviewDestination.coverage,
                overviewSearch:
                    overviewSchedule == AdminOverviewDestination.scheduledToday,
              ),
            ],
          ),
          _AdminSection.scheduling => AdminTaskTemplates(data: data),
          _AdminSection.autoSchedule => AdminCleaningOptimizer(data: data),
          _AdminSection.approvals => AdminApprovals(data: data),
          _AdminSection.leave => AdminLeaveRequests(data: data),
          _AdminSection.overdue => AdminOverdueTasks(data: data),
          _AdminSection.attendance => StaffAttendanceScreen(
            corrective?.client ?? data.client,
            administrator: true,
            embedded: true,
          ),
        };
        final activeSectionLabel = corrective != null && correctivePage != null
            ? correctivePage!.label
            : selected.label;
        return Scaffold(
          backgroundColor: ModernAdminPalette.canvas,
          appBar: AppBar(
            automaticallyImplyLeading: compact,
            leading: !compact && _previousSections.isNotEmpty
                ? IconButton(
                    tooltip: 'Return to previous section',
                    onPressed: _returnToPreviousSection,
                    icon: const Icon(Icons.arrow_back),
                  )
                : null,
            backgroundColor: ModernAdminPalette.surface,
            surfaceTintColor: Colors.transparent,
            foregroundColor: ModernAdminPalette.ink,
            elevation: 0,
            toolbarHeight: 62,
            titleSpacing: compact ? 8 : 24,
            bottom: const PreferredSize(
              preferredSize: Size.fromHeight(1),
              child: Divider(height: 1, color: ModernAdminPalette.border),
            ),
            title: Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: ModernAdminPalette.indigoSoft,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: ModernAdminPalette.indigoBorder),
                  ),
                  child: const Icon(
                    Icons.admin_panel_settings_outlined,
                    size: 17,
                    color: ModernAdminPalette.indigo,
                  ),
                ),
                const SizedBox(width: 10),
                const Text(
                  'Uni360 Administration',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                    color: ModernAdminPalette.ink,
                  ),
                ),
                if (!compact) ...[
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10),
                    child: Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: ModernAdminPalette.inkFaint,
                    ),
                  ),
                  Container(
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
                      activeSectionLabel,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: ModernAdminPalette.inkSecondary,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            actions: [
              if (compact && _previousSections.isNotEmpty)
                IconButton(
                  tooltip: 'Return to previous section',
                  onPressed: _returnToPreviousSection,
                  icon: const Icon(Icons.arrow_back),
                ),
              if (_workerReviewCount > 0)
                IconButton(
                  tooltip: 'Review $_workerReviewCount worker requests',
                  onPressed: () => _openCorrective(CorrectiveAdminPage.assigned),
                  icon: Badge.count(
                    count: _workerReviewCount,
                    child: const Icon(Icons.notification_important_outlined),
                  ),
                ),
              if (patrolGapCount > 0)
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      backgroundColor: ModernAdminPalette.amberSoft,
                      foregroundColor: ModernAdminPalette.amberDark,
                      side: const BorderSide(
                        color: ModernAdminPalette.amberBorder,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: () => setState(() {
                      _rememberSection();
                      selected = _AdminSection.autoSchedule;
                      correctivePage = null;
                      overviewSchedule = null;
                      patrolFromAlert = true;
                    }),
                    icon: const Icon(
                      Icons.notifications_active_outlined,
                      size: 17,
                    ),
                    label: Text(
                      '$patrolGapCount patrol gap${patrolGapCount == 1 ? '' : 's'}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              if (!compact)
                Padding(
                  padding: const EdgeInsets.only(right: 20),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(6, 5, 12, 5),
                    decoration: BoxDecoration(
                      color: ModernAdminPalette.canvas,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: ModernAdminPalette.border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: ModernAdminPalette.indigoSoft,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            _initials(widget.account.name),
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: ModernAdminPalette.indigoDark,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          widget.account.name,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: ModernAdminPalette.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          drawer: compact
              ? Drawer(
                  backgroundColor: const Color(0xFF0F172A),
                  child: sidebar(compact: true),
                )
              : null,
          body: SafeArea(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!compact)
                  SizedBox(width: 256, child: sidebar(compact: false)),
                Expanded(
                  child: corrective != null && correctivePage != null
                      ? Theme(
                          data: buildModernAdminTheme(Theme.of(context)),
                          child: CorrectiveAdmin(
                            key: ValueKey(_correctiveSelection),
                            repository: corrective,
                            administratorId: widget.account.id,
                            page: correctivePage!,
                            onNavigate: _openCorrective,
                          ),
                        )
                      : selected == _AdminSection.facilities
                      ? section
                      : SingleChildScrollView(
                          key: ValueKey((selected, overviewSchedule)),
                          padding: padding,
                          child: section,
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SidebarNavItem extends StatelessWidget {
  const _SidebarNavItem({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.badgeCount = 0,
    this.compact = false,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  final int badgeCount;
  final bool compact;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 3),
    child: InkWell(
      borderRadius: BorderRadius.circular(11),
      hoverColor: Colors.white.withValues(alpha: 0.06),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: EdgeInsets.symmetric(
          horizontal: 11,
          vertical: compact ? 9 : 10.5,
        ),
        decoration: BoxDecoration(
          color: selected
              ? ModernAdminPalette.indigo.withValues(alpha: 0.22)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: selected
                ? ModernAdminPalette.indigo.withValues(alpha: 0.45)
                : Colors.transparent,
          ),
        ),
        child: Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              width: 3,
              height: selected ? 18 : 0,
              margin: const EdgeInsets.only(right: 9),
              decoration: BoxDecoration(
                color: const Color(0xFF818CF8),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            Icon(
              icon,
              size: compact ? 18 : 19,
              color: selected
                  ? const Color(0xFFA5B4FC)
                  : const Color(0xFF94A3B8),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: compact ? 13 : 13.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? Colors.white : const Color(0xFFCBD5E1),
                  height: 1.25,
                ),
              ),
            ),
            if (badgeCount > 0) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: ModernAdminPalette.rose,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '$badgeCount',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}
