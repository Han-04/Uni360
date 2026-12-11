import '../shared/account/presentation/admin_portal_button.dart'
    show adminPortalRoute;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/theme/app_theme.dart';
import '../core/widgets/phone_viewport.dart';
import '../features/corrective/corrective_access.dart';
import '../features/corrective/corrective_public_report.dart';
import '../features/corrective/corrective_repository.dart';
import '../features/corrective/corrective_widgets.dart';
import '../features/preventive/admin/admin_dashboard.dart';
import '../features/preventive/admin/admin_data.dart';
import '../features/preventive/data/assigned_work_repository.dart';
import '../features/preventive/data/preventive_alert_repository.dart';
import '../features/preventive/presentation/screens/assigned_work_shell.dart';
import '../features/workforce/worker_attendance_screen.dart';
import '../features/workforce/worker_profile_repository.dart';
import '../features/workforce/worker_leave_repository.dart';
import '../features/workforce/worker_leave_screen.dart';
import '../features/workforce/worker_status_badge.dart';
import '../shared/account/account.dart';
import '../shared/account/account_controller.dart';
import '../shared/account/account_repository.dart';
import '../shared/account/supabase_account_repository.dart';
import '../shared/account/presentation/account_access_layout.dart';
import '../shared/account/presentation/login_screen.dart';
import 'campus_workspace.dart';

class Uni360App extends StatefulWidget {
  const Uni360App({
    super.key,
    required this.accounts,
    this.loadWorkerProfile,
    required this.loadAssignedWork,
    this.workActions,
    this.corrective,
    this.administration,
    this.alerts,
    this.leave,
    this.initialRecovery = false,
    this.initialConfirmation = false,
    this.confirmationLinks,
    this.initialAccount,
    this.initialAccountActivity,
    this.onAccountActivity,
  });
  final AccountRepository accounts;
  final WorkerProfileLoader? loadWorkerProfile;
  final AssignedWorkLoader loadAssignedWork;
  final AssignedWorkActions? workActions;
  final CorrectiveRepository? corrective;
  final AdminData? administration;
  final PreventiveAlertRepository? alerts;
  final WorkerLeaveRepository? leave;
  final bool initialRecovery;
  final bool initialConfirmation;
  final Stream<Uri>? confirmationLinks;
  final Account? initialAccount;
  final DateTime? initialAccountActivity;
  final ValueChanged<DateTime>? onAccountActivity;
  @override
  State<Uni360App> createState() => _Uni360AppState();
}

class _Uni360AppState extends State<Uni360App> with WidgetsBindingObserver {
  late final _accounts = AccountController(
    widget.accounts,
    initialAccount: widget.initialAccount,
    initialActivity: widget.initialAccountActivity,
    onActivity: widget.onAccountActivity,
    administratorsUsePortal:
        widget.corrective != null || widget.administration != null,
  );
  final _darkAppearance = ValueNotifier(false);
  late final _adminVisible = ValueNotifier(
    widget.administration != null && Uri.base.fragment == adminPortalRoute,
  );
  Route<dynamic>? _adminEntry;
  Timer? _sessionTimer;
  bool _checkingReporterAccess = false;
  StreamSubscription<AuthState>? _recoverySubscription;
  StreamSubscription<Uri>? _confirmationSubscription;
  late bool _recovering = widget.initialRecovery;
  late int _confirmationCount = widget.initialConfirmation ? 1 : 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final confirmations = widget.confirmationLinks?.where(
      isCorrectiveConfirmationUri,
    );
    _confirmationSubscription = confirmations?.listen((_) {
      if (mounted && _accounts.account == null && !_recovering) {
        setState(() => _confirmationCount++);
      }
    });
    _recoverySubscription = widget.corrective?.client.auth.onAuthStateChange
        .listen((state) {
          if (mounted && state.event == AuthChangeEvent.passwordRecovery) {
            setState(() => _recovering = true);
          }
        });
    _sessionTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => unawaited(_checkSession()),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_checkSession());
    }
  }

  Future<void> _checkSession() async {
    _accounts.checkSession();
    final account = _accounts.account;
    final repository = widget.accounts;
    if (_checkingReporterAccess ||
        account == null ||
        account.role != AccountRole.reporter ||
        repository is! SupabaseAccountRepository) {
      return;
    }
    _checkingReporterAccess = true;
    try {
      final active = await repository.isCurrentAccountActive(account.id);
      if (mounted && !active && identical(_accounts.account, account)) {
        await _accounts.signOut(
          message: 'This account is disabled. Contact your administrator.',
        );
      }
    } on Exception {
      // An unavailable connection is not a definitive access decision.
    } finally {
      _checkingReporterAccess = false;
    }
  }

  @override
  void dispose() {
    _sessionTimer?.cancel();
    unawaited(_recoverySubscription?.cancel());
    unawaited(_confirmationSubscription?.cancel());
    WidgetsBinding.instance.removeObserver(this);
    _accounts.dispose();
    _darkAppearance.dispose();
    _adminVisible.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _accounts,
    builder: (context, _) => MaterialApp(
      key: ValueKey((_recovering, _accounts.account?.id, _confirmationCount)),
      title: 'Uni360',
      initialRoute: !_recovering && _adminVisible.value
          ? adminPortalRoute
          : null,
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      navigatorObservers: [
        _AdminRouteObserver((topRoute) {
          if (topRoute.settings.name == adminPortalRoute) {
            _adminEntry = topRoute;
          }
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              _adminVisible.value =
                  widget.administration != null &&
                  _adminEntry?.isActive == true;
            }
          });
        }),
      ],
      builder: (context, child) => ValueListenableBuilder<bool>(
        valueListenable: _adminVisible,
        child: MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: false),
          child: Listener(onPointerDown: (_) => _accounts.touch(), child: child!),
        ),
        builder: (context, visible, navigator) => PhoneViewport(
          fullWidth:
              visible || (_accounts.account?.role.isAdministrator ?? false),
          child: navigator!,
        ),
      ),
      routes: {
        adminPortalRoute: (context) {
          final data = widget.administration;
          return Theme(
            data: buildPreventiveTheme(Theme.of(context)),
            child: data == null
                ? Scaffold(
                    appBar: AppBar(title: const Text('Uni360 Administration')),
                    body: const Center(
                      child: Text(
                        'Open Uni360 in a desktop browser to manage accounts.',
                      ),
                    ),
                  )
                : AdminDashboard(
                    accounts: _accounts,
                    data: data,
                    corrective: widget.corrective,
                  ),
          );
        },
      },
      home: _home(),
    ),
  );

  void _openAccess(
    BuildContext context,
    CorrectiveRepository repository, {
    required bool register,
    String? email,
  }) {
    Navigator.of(context).push(
      correctivePage<void>(
        context,
        theme: buildWorkerTheme(Theme.of(context)),
        builder: (_) => CorrectiveAccessScreen(
          client: repository.client,
          register: register,
          darkAppearance: _darkAppearance,
          initialEmail: email,
        ),
      ),
    );
  }

  Future<void> _offerGuestSignup(
    BuildContext context,
    CorrectiveRepository repository,
    String email,
  ) async {
    final style = AccountAccessStyle(_darkAppearance.value);
    final theme = style.applyTo(buildWorkerTheme(Theme.of(context)));
    final colors = theme.colorScheme;
    final create = await showDialog<bool>(
      context: context,
      builder: (dialog) => Theme(
        data: theme,
        child: AlertDialog(
          scrollable: true,
          backgroundColor: colors.surface,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 24,
          ),
          icon: CircleAvatar(
            radius: 26,
            backgroundColor: colors.primaryContainer,
            foregroundColor: colors.onPrimaryContainer,
            child: const Icon(Icons.mark_email_read_outlined),
          ),
          title: const Text('Create an account?'),
          content: SizedBox(
            width: 360,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              spacing: 18,
              children: [
                style.fieldSurface(
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 4,
                      children: [
                        Text(
                          'Email',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: style.muted,
                          ),
                        ),
                        Text(
                          email,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const Text(
                  'Do you want to verify your email to track your previous campus reports?',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Later'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Sign up'),
            ),
          ],
        ),
      ),
    );
    if (create == true && context.mounted) {
      _openAccess(context, repository, register: true, email: email);
    }
  }

  Widget _home() {
    final account = _accounts.account;
    final corrective = widget.corrective;
    if (_recovering && corrective != null) {
      return CorrectivePasswordResetScreen(
        client: corrective.client,
        onDone: () => setState(() => _recovering = false),
      );
    }
    if (account == null) {
      return LoginScreen(
        controller: _accounts,
        darkAppearance: _darkAppearance,
        initialSignIn: _confirmationCount > 0,
        openAccess: corrective == null
            ? null
            : (context, register) async {
                final preferences = await SharedPreferences.getInstance();
                if (!context.mounted) return;
                _openAccess(
                  context,
                  corrective,
                  register: register,
                  email: register
                      ? preferences.getString(correctiveGuestEmailKey)
                      : null,
                );
              },
        openGuestReport: corrective == null
            ? null
            : (context) {
                Navigator.of(context).push(
                  correctivePage<void>(
                    context,
                    builder: (_) => CorrectivePublicReport(
                      repository: corrective,
                      darkAppearance: _darkAppearance,
                      onRegister: (email) =>
                          _offerGuestSignup(context, corrective, email),
                    ),
                  ),
                );
              },
        onFailedLogin: corrective == null
            ? null
            : (context, email) async {
                if (isCorrectiveCampusEmail(email)) {
                  await _offerGuestSignup(context, corrective, email);
                }
              },
      );
    }
    if (account.role == AccountRole.worker) {
      final workerStatus = switch (widget.leave) {
        final repository? => WorkerStatusBadge(
          workerId: account.id,
          repository: repository,
        ),
        null => null,
      };
      final corrective = widget.corrective;
      final workforceDetails = widget.leave == null && corrective == null
          ? null
          : WorkerLeaveEntry(
              workerId: account.id,
              repository: widget.leave,
              darkAppearance: _darkAppearance,
              attendance: corrective == null
                  ? null
                  : WorkerAttendanceEntry(
                      client: corrective.client,
                      workerId: account.id,
                      darkAppearance: _darkAppearance,
                    ),
            );
      final preventive = AssignedWorkShell(
        accounts: _accounts,
        darkAppearance: _darkAppearance,
        workerId: account.id,
        load: widget.loadAssignedWork,
        actions: widget.workActions,
        loadPatrolRoster: switch (widget.workActions) {
          final AssignedWorkRepository repository =>
            repository.loadPatrolRoster,
          _ => null,
        },
        corrective: widget.corrective,
        alerts: widget.alerts,
        workforceDetails: workforceDetails,
        loadWorkerProfile: widget.loadWorkerProfile,
        workerStatus: workerStatus,
      );
      if (corrective == null) return preventive;
      return CampusWorkspace(
        accounts: _accounts,
        account: account,
        corrective: corrective,
        darkAppearance: _darkAppearance,
        preventive: preventive,
        workforceDetails: workforceDetails,
        loadWorkerProfile: widget.loadWorkerProfile,
        workerStatus: workerStatus,
      );
    }
    if (widget.corrective case final corrective?
        when account.role == AccountRole.reporter) {
      return CampusWorkspace(
        accounts: _accounts,
        account: account,
        corrective: corrective,
        darkAppearance: _darkAppearance,
      );
    }
    if (widget.administration case final data?) {
      return Builder(
        builder: (context) => Theme(
          data: buildPreventiveTheme(Theme.of(context)),
          child: AdminDashboard(
            accounts: _accounts,
            data: data,
            corrective: corrective,
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Administration unavailable')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const Text(
              'Open the Uni360 administration portal on your computer to manage accounts.',
            ),
            const SizedBox(height: 20),
            OutlinedButton(
              onPressed: () => _accounts.signOut(),
              child: const Text('Sign out'),
            ),
          ],
        ),
      ),
    );
  }
}

class _AdminRouteObserver extends NavigatorObserver {
  _AdminRouteObserver(this.onChanged);
  final ValueChanged<Route<dynamic>> onChanged;

  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    onChanged(topRoute);
  }
}
