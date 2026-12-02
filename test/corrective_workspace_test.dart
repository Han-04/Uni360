import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uni360/app/uni360_app.dart';
import 'package:uni360/core/theme/app_theme.dart';
import 'package:uni360/features/corrective/corrective_case_pdf.dart';
import 'package:uni360/features/corrective/corrective_photo_diagnostics.dart';
import 'package:uni360/features/corrective/corrective_repository.dart';
import 'package:uni360/shared/account/account.dart';

import 'support/test_accounts.dart';

class _CorrectiveFixture extends CorrectiveRepository {
  _CorrectiveFixture(
    this.actor, {
    required this.status,
    this.ownsReport = false,
  }) : super(
         SupabaseClient(
           'https://example.invalid',
           'test-key',
           authOptions: const AuthClientOptions(autoRefreshToken: false),
         ),
       );

  final String actor;
  final bool ownsReport;
  String status;
  bool withdrawn = false;
  final actions = <String>[];
  static const id = 'test-incident';

  CorrectiveIncident get incident => CorrectiveIncident({
    'id': id,
    'reference': 1,
    'facility_id': 'facility',
    'title': 'Burst pipe',
    'facility_name': 'Campus / Library',
    'location_detail': 'First floor',
    'category': 'Plumbing',
    'urgency': 'Critical',
    'status': status,
    'reporter_name': 'Campus staff',
    'reporter_id': ownsReport ? actor : 'reporter',
    if (withdrawn) 'withdrawn_at': '2026-11-12T04:10:00Z',
    'worker_name': 'Test Account',
    'worker_id': actor,
    'description': 'Water is pooling around the sink.',
    'created_at': '2026-11-12T04:00:00Z',
    'attempt': 1,
    'checklist': ['Confirm the repair'],
  });

  @override
  Future<int> unreadNotifications() async => 0;

  @override
  Future<List<CorrectiveIncident>> list(
    String actor, {
    bool admin = false,
  }) async => [incident];

  @override
  Future<CorrectiveDetail> detail(String id) async =>
      CorrectiveDetail(incident, [], [], []);

  @override
  Future<CorrectiveRow> adminOptions(String id) async => {
    'candidates': [],
    'preventive': [],
    'triage': {'category': 'Plumbing', 'confidence': 87, 'priority': 'High'},
  };

  @override
  Future<CorrectiveRow> catalog() async => {
    'categories': [
      {'name': 'Plumbing', 'team': 'Plumbing'},
    ],
  };

  @override
  RealtimeChannel watch(
    String listener,
    void Function() onChange, {
    String? incidentId,
  }) => client.channel(listener);

  @override
  Future<void> unwatch(RealtimeChannel channel) async {}

  @override
  Future<void> reporterAction(
    String id,
    String command,
    CorrectiveRow payload,
  ) async {
    actions.add(command);
    if (command == 'withdraw') {
      status = 'dismissed';
      withdrawn = true;
    }
  }

  @override
  Future<void> action(
    String id,
    String command, {
    bool admin = false,
    CorrectiveRow payload = const {},
  }) async {
    actions.add(command);
    if (command == 'acknowledge') status = 'acknowledged';
    if (command == 'start') status = 'in_progress';
    if (command == 'review_approve') {
      expect(admin, isTrue);
      expect(payload['category'], 'Plumbing');
      expect(payload['urgency'], 'High');
      status = 'approved';
    }
    if (command == 'approve') {
      expect(admin, isTrue);
      expect(payload['note'], 'Repair verified on site.');
      status = 'resolved';
    }
  }
}

Future<void> _signIn(
  WidgetTester tester,
  TestAccounts accounts,
  _CorrectiveFixture corrective,
) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    Uni360App(
      accounts: accounts,
      loadAssignedWork: (_, _) async => [],
      corrective: corrective,
    ),
  );
  expect(find.text('Welcome to Uni360'), findsOneWidget);
  await tester.tap(find.widgetWithText(FilledButton, 'Login'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextFormField).first, TestAccounts.email);
  await tester.enterText(
    find.byType(TextFormField).last,
    TestAccounts.password,
  );
  await tester.tap(find.widgetWithText(FilledButton, 'Login'));
  await tester.pumpAndSettle();
}

Future<void> _tapVisible(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(
    target,
    180,
    scrollable: find.byType(Scrollable).first,
  );
  await Scrollable.ensureVisible(tester.element(target), alignment: 0.4);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Login field text stays centered when focus moves', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 693);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      Uni360App(accounts: TestAccounts(), loadAssignedWork: (_, _) async => []),
    );

    final email = find.byType(TextFormField).first;
    final password = find.byType(TextFormField).last;
    final emailText = find.descendant(
      of: email,
      matching: find.byType(EditableText),
    );
    final passwordText = find.descendant(
      of: password,
      matching: find.byType(EditableText),
    );

    await tester.enterText(email, TestAccounts.email);
    await tester.pumpAndSettle();
    final focusedEmailY = tester.getCenter(emailText).dy;

    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    expect(
      tester.widget<EditableText>(passwordText).focusNode.hasFocus,
      isTrue,
    );
    expect(tester.getCenter(emailText).dy, closeTo(focusedEmailY, .01));
    expect(
      tester.getCenter(emailText).dy,
      closeTo(tester.getCenter(email).dy, 1),
    );

    await tester.enterText(password, TestAccounts.password);
    await tester.pumpAndSettle();
    final focusedPasswordY = tester.getCenter(passwordText).dy;

    await tester.tap(email);
    await tester.pumpAndSettle();
    expect(tester.getCenter(passwordText).dy, closeTo(focusedPasswordY, .01));
    expect(
      tester.getCenter(passwordText).dy,
      closeTo(tester.getCenter(password).dy, 1),
    );
  });

  testWidgets('Account screens share appearance and keep their entry links', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      Uni360App(
        accounts: TestAccounts(),
        loadAssignedWork: (_, _) async => [],
        corrective: _CorrectiveFixture('reporter', status: 'submitted'),
      ),
    );

    final login = find.widgetWithText(FilledButton, 'Login');
    final signUp = find.widgetWithText(OutlinedButton, 'Sign Up');
    expect(
      Theme.of(tester.element(login)).colorScheme.primary,
      WorkerColors.blue,
    );
    expect(find.text('Admin login'), findsNothing);

    await tester.tap(find.byTooltip('Use dark appearance'));
    await tester.pumpAndSettle();
    await tester.tap(signUp);
    await tester.pumpAndSettle();
    expect(find.text('Create a reporter account'), findsOneWidget);
    final createAccount = find.widgetWithText(FilledButton, 'Create account');
    expect(Theme.of(tester.element(createAccount)).brightness, Brightness.dark);
    await tester.enterText(find.byType(TextFormField).first, 'Campus Reporter');
    await tester.tap(find.byTooltip('Use light appearance'));
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(createAccount)).brightness,
      Brightness.light,
    );
    expect(find.text('Campus Reporter'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(login)).brightness, Brightness.light);

    await tester.tap(find.byTooltip('Use dark appearance'));
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(login)).brightness, Brightness.dark);

    await tester.tap(login);
    await tester.pumpAndSettle();
    expect(find.text('Welcome Back'), findsOneWidget);
    final submit = find.widgetWithText(FilledButton, 'Login');
    expect(Theme.of(tester.element(submit)).brightness, Brightness.dark);
    expect(find.text('Admin login'), findsOneWidget);
    expect(find.text('Create a reporter account'), findsNothing);
    expect(find.text('Sign Up'), findsNothing);

    await tester.enterText(
      find.byType(TextFormField).first,
      TestAccounts.email,
    );
    await tester.tap(find.byTooltip('Use light appearance'));
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(submit)).brightness, Brightness.light);
    expect(find.text(TestAccounts.email), findsOneWidget);

    final recovery = find.text('Forgot password');
    await tester.ensureVisible(recovery);
    await tester.tap(recovery);
    await tester.pumpAndSettle();
    expect(find.text('Recover your account'), findsOneWidget);
    final sendLink = find.widgetWithText(FilledButton, 'Send recovery link');
    expect(Theme.of(tester.element(sendLink)).brightness, Brightness.light);
    await tester.tap(sendLink);
    await tester.pumpAndSettle();
    expect(find.text('Enter your email.'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField), TestAccounts.email);
    await tester.tap(find.byTooltip('Use dark appearance'));
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(sendLink)).brightness, Brightness.dark);
    expect(find.text(TestAccounts.email), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(submit)).brightness, Brightness.dark);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(login, findsOneWidget);
    expect(Theme.of(tester.element(login)).brightness, Brightness.dark);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Photo analysis detects underexposed evidence', (tester) async {
    final result = await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawColor(const Color(0xff050505), ui.BlendMode.src);
      final picture = recorder.endRecording();
      final photo = await picture.toImage(18, 16);
      final png = await photo.toByteData(format: ui.ImageByteFormat.png);
      photo.dispose();
      picture.dispose();
      return inspectCorrectivePhoto(png!.buffer.asUint8List());
    });
    expect(result, {'quality': 'dark'});
  });

  test('An approved case exports a PDF document', () async {
    final repository = _CorrectiveFixture('worker', status: 'resolved');
    final bytes = await createCorrectiveCasePdf(
      await repository.detail(_CorrectiveFixture.id),
    );
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    expect(
      String.fromCharCodes(bytes.skip(bytes.length - 20)),
      contains('%%EOF'),
    );
  });

  testWidgets(
    'Reporter opens the report workspace without technician navigation',
    (tester) async {
      final accounts = TestAccounts(role: AccountRole.reporter);
      final repository = _CorrectiveFixture(
        accounts.profile.id,
        status: 'reported',
      );
      await _signIn(tester, accounts, repository);
      expect(find.text('Preventive Maintenance'), findsNothing);
      await _tapVisible(tester, find.text('Corrective Maintenance'));
      expect(find.text('My reports'), findsOneWidget);
      expect(find.text('Report an incident'), findsOneWidget);
      expect(find.text('Assigned'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('Intake displays triage and requires approval before dispatch', (
    tester,
  ) async {
    final accounts = TestAccounts(role: AccountRole.administrator);
    final repository = _CorrectiveFixture(
      accounts.profile.id,
      status: 'reported',
    );
    await _signIn(tester, accounts, repository);
    await _tapVisible(tester, find.text('Corrective Maintenance'));
    await _tapVisible(tester, find.text('Burst pipe'));
    expect(find.textContaining('87%'), findsOneWidget);
    expect(find.text('Assign approved work'), findsNothing);
    await _tapVisible(tester, find.text('Review and approve'));
    await tester.tap(find.text('Approve report'));
    await tester.pumpAndSettle();
    expect(repository.actions, ['review_approve']);
    expect(find.text('Assign approved work'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('A reporter can confirm withdrawal of a pending report', (
    tester,
  ) async {
    final accounts = TestAccounts(role: AccountRole.reporter);
    final repository = _CorrectiveFixture(
      accounts.profile.id,
      status: 'reported',
      ownsReport: true,
    );
    await _signIn(tester, accounts, repository);
    await _tapVisible(tester, find.text('Corrective Maintenance'));
    await _tapVisible(tester, find.text('Burst pipe'));
    await _tapVisible(tester, find.text('Withdraw report'));
    expect(find.text('Withdraw this report?'), findsOneWidget);
    await tester.tap(find.text('Withdraw'));
    await tester.pumpAndSettle();
    expect(repository.actions, ['withdraw']);
    expect(find.text('Withdrawn'), findsOneWidget);
    expect(find.text('Edit pending report'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'Worker switches maintenance modules and starts a verified repair',
    (tester) async {
      final accounts = TestAccounts();
      final repository = _CorrectiveFixture(
        accounts.profile.id,
        status: 'assigned',
      );
      await _signIn(tester, accounts, repository);
      final workspace = find.text('Campus operations');
      expect(workspace, findsOneWidget);
      await tester.tap(find.byTooltip('Use dark appearance'));
      await tester.pumpAndSettle();
      expect(Theme.of(tester.element(workspace)).brightness, Brightness.dark);
      await _tapVisible(tester, find.text('Preventive Maintenance'));
      expect(find.textContaining('assignments'), findsWidgets);
      final progress = find.text('Today’s progress');
      expect(Theme.of(tester.element(progress)).brightness, Brightness.dark);
      await tester.tap(find.byTooltip('Use light appearance'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(Theme.of(tester.element(workspace)).brightness, Brightness.light);
      await tester.tap(find.byTooltip('My profile'));
      await tester.pumpAndSettle();
      final profile = find.text('My profile');
      expect(Theme.of(tester.element(profile)).brightness, Brightness.light);
      await tester.tap(find.byTooltip('Use dark appearance'));
      await tester.pumpAndSettle();
      expect(Theme.of(tester.element(profile)).brightness, Brightness.dark);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(Theme.of(tester.element(workspace)).brightness, Brightness.dark);
      await _tapVisible(tester, find.text('Corrective Maintenance'));
      await _tapVisible(tester, find.text('Burst pipe'));
      await _tapVisible(tester, find.text('Acknowledge assignment'));
      expect(repository.actions, ['acknowledge']);
      expect(find.text('Scan facility QR and check in'), findsOneWidget);
      repository.status = 'checked_in';
      await tester.tap(find.byTooltip('Refresh incident'));
      await tester.pumpAndSettle();
      await _tapVisible(tester, find.text('Start work timer'));
      expect(repository.actions, ['acknowledge', 'start']);
      expect(find.text('Complete the site visit'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Administrator approves submitted corrective work with review remarks',
    (tester) async {
      final accounts = TestAccounts(role: AccountRole.administrator);
      final repository = _CorrectiveFixture(
        accounts.profile.id,
        status: 'submitted',
      );
      await _signIn(tester, accounts, repository);
      await _tapVisible(tester, find.text('Corrective Maintenance'));
      expect(find.text('Incident command centre'), findsOneWidget);
      await _tapVisible(tester, find.text('Burst pipe'));
      await _tapVisible(tester, find.text('Approve and resolve'));
      await tester.enterText(
        find.byType(TextFormField).last,
        'Repair verified on site.',
      );
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(repository.actions, ['approve']);
      expect(find.text('Resolved'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
