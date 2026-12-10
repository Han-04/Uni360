import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app/uni360_app.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/phone_viewport.dart';
import 'features/corrective/corrective_access.dart';
import 'features/corrective/corrective_repository.dart';
import 'features/preventive/admin/admin_data.dart';
import 'features/preventive/data/assigned_work_repository.dart';
import 'features/preventive/data/preventive_alert_repository.dart';
import 'features/workforce/worker_leave_repository.dart';
import 'features/workforce/worker_profile_repository.dart';
import 'shared/account/supabase_account_repository.dart';
import 'shared/account/account.dart';
import 'shared/account/browser_session_storage_stub.dart'
    if (dart.library.js_interop) 'shared/account/browser_session_storage_web.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  const url = String.fromEnvironment('SUPABASE_URL');
  const publishableKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  final projectUri = Uri.tryParse(url);
  if (projectUri == null ||
      projectUri.scheme != 'https' ||
      projectUri.host.isEmpty ||
      !publishableKey.startsWith('sb_publishable_')) {
    runApp(const _SetupRequired());
    return;
  }
  final appLinks =
      !kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS)
      ? AppLinks()
      : null;
  final initialLink = kIsWeb ? Uri.base : await appLinks?.getInitialLink();
  final recoveryLink =
      initialLink != null && isCorrectiveRecoveryUri(initialLink);
  final confirmationLink =
      initialLink != null && isCorrectiveConfirmationUri(initialLink);
  final sessionStorage = recoveryLink
      ? const EmptyLocalStorage()
      : browserSessionStorage(projectUri);
  await Supabase.initialize(
    url: url,
    publishableKey: publishableKey,
    authOptions: FlutterAuthClientOptions(
      localStorage: sessionStorage,
      detectSessionInUriPredicate: isCorrectiveRecoveryUri,
    ),
  );
  final client = Supabase.instance.client;
  final accounts = SupabaseAccountRepository(client);
  Account? initialAccount;
  if (kIsWeb && !recoveryLink && !confirmationLink) {
    try {
      initialAccount = await accounts.restoreAccount();
    } on Exception {
      // A temporary connection failure during startup should leave sign-in usable.
    }
  }
  final work = AssignedWorkRepository(client);
  runApp(
    Uni360App(
      accounts: accounts,
      initialAccount: initialAccount,
      initialAccountActivity: browserSessionActivity(sessionStorage),
      onAccountActivity: (time) =>
          recordBrowserSessionActivity(sessionStorage, time),
      loadWorkerProfile: WorkerProfileRepository(client).load,
      loadAssignedWork: work.load,
      workActions: work,
      alerts: PreventiveAlertRepository(client),
      leave: WorkerLeaveRepository(client),
      corrective: CorrectiveRepository(client),
      administration: kIsWeb ? AdminData(client) : null,
      initialRecovery: recoveryLink && client.auth.currentSession != null,
      initialConfirmation: confirmationLink,
      confirmationLinks: appLinks?.uriLinkStream,
    ),
  );
}

class _SetupRequired extends StatelessWidget {
  const _SetupRequired();

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Uni360',
    debugShowCheckedModeBanner: false,
    theme: buildAppTheme(),
    builder: (context, child) => PhoneViewport(child: child!),
    home: const Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Uni360 needs a Supabase project URL and publishable key. See the project setup guide.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    ),
  );
}
