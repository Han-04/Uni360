import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/curved_back_button.dart';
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
import 'admin_overview.dart';
import 'admin_overdue_tasks.dart';
import 'admin_scheduling.dart';
import 'admin_workforce.dart';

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
          appBar: AppBar(
            leading: CurvedBackButton.forRoute(context),
            title: const Text('Uni360 Administration'),
          ),
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'An Administrator or Super Administrator account is required.',
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: accounts.signOut,
                  child: const Text('Sign out'),
                ),
              ],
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

  @override
  Widget build(BuildContext context) {
    final busy = widget.accounts.busy;
    final message = error ?? widget.accounts.sessionMessage;
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, size) {
          return Row(
            children: [
              if (size.maxWidth >= 850)
                Expanded(
                  flex: 2,
                  child: ColoredBox(
                    color: AppColors.navy,
                    child: Padding(
                      padding: const EdgeInsets.all(44),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const _Brand(),
                          const Spacer(),
                          const Icon(
                            Icons.shield_outlined,
                            size: 52,
                            color: Color(0xFFADE2DC),
                          ),
                          const SizedBox(height: 18),
                          Text(
                            'Administration workspace',
                            style: Theme.of(context).textTheme.headlineLarge
                                ?.copyWith(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                ),
                          ),
                          const SizedBox(height: 10),
                          const Text(
                            'Manage preventive maintenance and workforce access.',
                            style: TextStyle(color: Colors.white70),
                          ),
                          const Spacer(),
                        ],
                      ),
                    ),
                  ),
                ),
              Expanded(
                flex: 3,
                child: Stack(
                  children: [
                    if (Navigator.canPop(context))
                      const Padding(
                        padding: EdgeInsets.all(12),
                        child: CurvedBackButton(),
                      ),
                    Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(24, 64, 24, 32),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 480),
                          child: Card(
                            color: Colors.white,
                            child: Padding(
                              padding: const EdgeInsets.all(28),
                              child: Form(
                                key: form,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Text(
                                      'Administrator sign-in',
                                      style: Theme.of(context)
                                          .textTheme
                                          .headlineSmall
                                          ?.copyWith(
                                            fontWeight: FontWeight.w800,
                                          ),
                                    ),
                                    const SizedBox(height: 10),
                                    const Text(
                                      'Use your Uni360 Administrator or Super Administrator account.',
                                    ),
                                    const SizedBox(height: 20),
                                    TextFormField(
                                      controller: email,
                                      enabled: !busy,
                                      keyboardType: TextInputType.emailAddress,
                                      autofillHints: const [
                                        AutofillHints.username,
                                      ],
                                      decoration: const InputDecoration(
                                        labelText: 'Email',
                                        prefixIcon: Icon(Icons.mail_outline),
                                      ),
                                      validator: (value) =>
                                          (value ?? '').contains('@')
                                          ? null
                                          : 'Enter your email.',
                                    ),
                                    const SizedBox(height: 12),
                                    TextFormField(
                                      controller: password,
                                      enabled: !busy,
                                      obscureText: hidePassword,
                                      autofillHints: const [
                                        AutofillHints.password,
                                      ],
                                      decoration: InputDecoration(
                                        labelText: 'Password',
                                        prefixIcon: const Icon(
                                          Icons.lock_outline,
                                        ),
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
                                          ),
                                        ),
                                      ),
                                      validator: (value) =>
                                          (value ?? '').isEmpty
                                          ? 'Enter your password.'
                                          : null,
                                      onFieldSubmitted: (_) => signIn(),
                                    ),
                                    if (message != null)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 12),
                                        child: Text(
                                          message,
                                          style: TextStyle(
                                            color: Theme.of(context)
                                                .colorScheme
                                                .error,
                                          ),
                                        ),
                                      ),
                                    const SizedBox(height: 18),
                                    FilledButton(
                                      onPressed: busy ? null : signIn,
                                      child: Text(
                                        busy ? 'Signing in…' : 'Sign in',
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
                  ],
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
  Widget build(BuildContext context) => const Row(
    children: [
      Icon(Icons.shield_outlined, color: Color(0xFFADE2DC)),
      SizedBox(width: 12),
      Text(
        'Uni360',
        style: TextStyle(
          color: Colors.white,
          fontSize: 23,
          fontWeight: FontWeight.w800,
        ),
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
  overview('Overview', Icons.dashboard_outlined),
  accounts('Account management', Icons.manage_accounts_outlined),
  workforce('Workforce management', Icons.groups_outlined),
  facilities('Facilities', Icons.apartment_outlined),
  scheduling('Task Template', Icons.fact_check_outlined),
  autoSchedule('Auto Schedule Task', Icons.event_available_outlined),
  approvals('Task approvals', Icons.fact_check_outlined),
  leave('Leave requests', Icons.event_busy_outlined),
  overdue('Overdue tasks', Icons.warning_amber_rounded);

  const _AdminSection(this.label, this.icon);

  final String label;
  final IconData icon;
}

class _WorkspaceState extends State<_Workspace> {
  _AdminSection selected = _AdminSection.overview;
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

  Future<void> _confirmSignOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Sign out of Uni360?'),
        content: const Text('You will return to the sign-in page.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (mounted && confirmed == true) widget.signOut();
  }

  int overdueCount = 0;
  int patrolGapCount = 0;
  bool patrolFromAlert = false;
  Timer? overdueTimer;

  @override
  void initState() {
    super.initState();
    unawaited(refreshOverdueCount());
    unawaited(refreshPatrolGapCount());
    overdueTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      unawaited(refreshOverdueCount());
      unawaited(refreshPatrolGapCount());
    });
  }

  @override
  void dispose() {
    overdueTimer?.cancel();
    super.dispose();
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

  Widget sidebar({required bool compact}) => Material(
    color: AppColors.navy,
    child: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 22, 16, 22),
            child: _Brand(),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              children: [
                for (final section in _AdminSection.values)
                  ListTile(
                    leading:
                        section == _AdminSection.overdue && overdueCount > 0
                        ? Badge.count(
                            count: overdueCount,
                            child: Icon(section.icon, color: Colors.white70),
                          )
                        : Icon(section.icon, color: Colors.white70),
                    title: Text(section.label),
                    textColor: Colors.white,
                    selected: correctivePage == null && section == selected,
                    selectedColor: Colors.white,
                    selectedTileColor: Colors.white12,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    onTap: () {
                      select(section);
                      if (compact) Navigator.of(context).pop();
                    },
                  ),
                if (widget.corrective != null) ...[
                  const Divider(
                    color: Colors.white24,
                    indent: 10,
                    endIndent: 10,
                  ),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(12, 10, 10, 6),
                    child: Text(
                      'Corrective Maintenance',
                      style: TextStyle(
                        color: Color(0xFFADE2DC),
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  for (final page in CorrectiveAdminPage.values)
                    ListTile(
                      key: ValueKey(('corrective-nav', page)),
                      visualDensity: VisualDensity.compact,
                      leading: Icon(page.icon, size: 20, color: Colors.white70),
                      title: Text(page.label),
                      textColor: Colors.white,
                      selected: correctivePage == page,
                      selectedColor: Colors.white,
                      selectedTileColor: Colors.white12,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      onTap: () {
                        _openCorrective(page);
                        if (compact) Navigator.of(context).pop();
                      },
                    ),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  widget.account.name,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  widget.account.role.label,
                  style: const TextStyle(color: Colors.white70),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: _confirmSignOut,
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: AppColors.navy,
                  ),
                  child: const Text('Sign out'),
                ),
              ],
            ),
          ),
        ],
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
          _AdminSection.accounts => DialogTheme(
            data: DialogTheme.of(context)
                .copyWith(elevation: 28, shadowColor: const Color(0xA6142234)),
            child: AdminAccounts(data: data, superAdmin: superAdmin),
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
              TextButton.icon(
                onPressed: () => select(_AdminSection.overview),
                icon: const Icon(Icons.arrow_back),
                label: const Text('Back to Overview'),
              ),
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
              ),
            ],
          ),
          _AdminSection.scheduling => AdminTaskTemplates(data: data),
          _AdminSection.autoSchedule => AdminCleaningOptimizer(data: data),
          _AdminSection.approvals => AdminApprovals(data: data),
          _AdminSection.leave => AdminLeaveRequests(data: data),
          _AdminSection.overdue => AdminOverdueTasks(data: data),
        };
        return Scaffold(
          appBar: AppBar(
            automaticallyImplyLeading: compact,
            leading: !compact && _previousSections.isNotEmpty
                ? IconButton(
                    tooltip: 'Return to previous section',
                    onPressed: _returnToPreviousSection,
                    icon: const Icon(Icons.arrow_back),
                  )
                : null,
            title: const Text('Uni360 Administration'),
            actions: [
              if (compact && _previousSections.isNotEmpty)
                IconButton(
                  tooltip: 'Return to previous section',
                  onPressed: _returnToPreviousSection,
                  icon: const Icon(Icons.arrow_back),
                ),
              if (patrolGapCount > 0)
                IconButton(
                  tooltip: 'Security patrol rounds needing coverage',
                  icon: Badge.count(
                    count: patrolGapCount,
                    child: const Icon(Icons.notifications_outlined),
                  ),
                  onPressed: () => setState(() {
                    _rememberSection();
                    selected = _AdminSection.autoSchedule;
                    correctivePage = null;
                    overviewSchedule = null;
                    patrolFromAlert = true;
                  }),
                ),
              if (corrective != null)
                IconButton(
                  tooltip: 'Staff attendance and performance',
                  icon: const Icon(Icons.punch_clock_outlined),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => StaffAttendanceScreen(
                        corrective.client,
                        administrator: true,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          drawer: compact ? Drawer(child: sidebar(compact: true)) : null,
          body: SafeArea(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!compact)
                  SizedBox(width: 246, child: sidebar(compact: false)),
                Expanded(
                  child: corrective != null && correctivePage != null
                      ? CorrectiveAdmin(
                          key: ValueKey(_correctiveSelection),
                          repository: corrective,
                          administratorId: widget.account.id,
                          page: correctivePage!,
                          onNavigate: _openCorrective,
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
