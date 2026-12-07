import '../shared/account/presentation/admin_portal_button.dart'
    show adminPortalRoute;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/theme/app_theme.dart';
import '../core/theme/neomorphic_theme.dart';
import '../core/widgets/phone_viewport.dart';
import '../features/corrective/corrective_access.dart';
import '../features/corrective/corrective_public_report.dart';
import '../features/corrective/incident_report_screen.dart';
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
  StreamSubscription<AuthState>? _recoverySubscription;
  late bool _recovering = widget.initialRecovery;
  late String? _qrFacility = _readQrFacility();
  bool _signInForFacility = false;

  String? _readQrFacility() {
    final facility = Uri.base.queryParameters['reportFacility'];
    return facility != null &&
            RegExp(
              r'^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$',
              caseSensitive: false,
            ).hasMatch(facility)
        ? facility
        : null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _recoverySubscription = widget.corrective?.client.auth.onAuthStateChange
        .listen((state) {
          if (mounted && state.event == AuthChangeEvent.passwordRecovery) {
            setState(() => _recovering = true);
          }
        });
    _sessionTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _accounts.checkSession(),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _accounts.checkSession();
    }
  }

  @override
  void dispose() {
    _sessionTimer?.cancel();
    unawaited(_recoverySubscription?.cancel());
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
      key: ValueKey(
        _recovering ? 'corrective-recovery' : _accounts.account?.id,
      ),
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
        child: Listener(onPointerDown: (_) => _accounts.touch(), child: child!),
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

  Widget _home() {
    final account = _accounts.account;
    final corrective = widget.corrective;
    if (_recovering && corrective != null) {
      return CorrectivePasswordResetScreen(
        client: corrective.client,
        onDone: () => setState(() => _recovering = false),
      );
    }
    if (_qrFacility case final facility? when corrective != null) {
      if (account != null) {
        return Theme(
          data: buildWorkerTheme(buildAppTheme()),
          child: IncidentReportScreen(
            corrective,
            initialFacility: facility,
            fromReportingQr: true,
            darkAppearance: _darkAppearance,
            onExit: (_) => setState(() => _qrFacility = null),
          ),
        );
      }
      if (!_signInForFacility) {
        return NeomorphicPage(
          title: 'Report a campus fault',
          darkAppearance: _darkAppearance,
          builder: (context, _) => ListView(
            padding: const EdgeInsets.all(20),
            children: [
              FilledButton(
                onPressed: () => setState(() => _signInForFacility = true),
                child: const Text('Sign in to report'),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => Navigator.of(context).push(
                  correctivePage<void>(
                    context,
                    builder: (_) => CorrectivePublicReport(
                      darkAppearance: _darkAppearance,
                      repository: corrective,
                      facility: facility,
                    ),
                  ),
                ),
                child: const Text('Report without an account'),
              ),
            ],
          ),
        );
      }
    }
    if (account == null) {
      return LoginScreen(
        controller: _accounts,
        darkAppearance: _darkAppearance,
        openAccess: corrective == null
            ? null
            : (context, register) {
                Navigator.of(context).push(
                  correctivePage<void>(
                    context,
                    theme: buildWorkerTheme(Theme.of(context)),
                    builder: (_) => CorrectiveAccessScreen(
                      client: corrective.client,
                      register: register,
                      darkAppearance: _darkAppearance,
                    ),
                  ),
                );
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
