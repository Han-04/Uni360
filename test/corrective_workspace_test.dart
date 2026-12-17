import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uni360/app/uni360_app.dart';
import 'package:uni360/core/theme/app_theme.dart';
import 'package:uni360/core/widgets/phone_viewport.dart';
import 'package:uni360/features/corrective/corrective_admin.dart';
import 'package:uni360/features/corrective/corrective_access.dart';
import 'package:uni360/features/corrective/corrective_analytics.dart';
import 'package:uni360/features/corrective/corrective_case_pdf.dart';
import 'package:uni360/features/corrective/corrective_mobile.dart';
import 'package:uni360/features/corrective/corrective_photo_diagnostics.dart';
import 'package:uni360/features/corrective/corrective_repository.dart';
import 'package:uni360/features/corrective/corrective_widgets.dart';
import 'package:uni360/features/corrective/incident_report_screen.dart';
import 'package:uni360/features/preventive/admin/admin_dashboard.dart';
import 'package:uni360/features/preventive/admin/admin_data.dart';
import 'package:uni360/shared/account/account.dart';
import 'package:uni360/shared/account/account_controller.dart';
import 'package:uni360/shared/account/presentation/account_profile_screen.dart';
import 'package:uni360/shared/account/presentation/profile_avatar.dart';

import 'support/test_accounts.dart';

class _CorrectiveFixture extends CorrectiveRepository {
  _CorrectiveFixture(
    this.actor, {
    required this.status,
    this.ownsReport = false,
    this.savedPhoto,
    http.Client? httpClient,
  }) : super(
         SupabaseClient(
           'https://example.invalid',
           'test-key',
           authOptions: const AuthClientOptions(autoRefreshToken: false),
           httpClient: httpClient,
         ),
       );

  final String actor;
  final bool ownsReport;
  final String? savedPhoto;
  String? savedVoice;
  Uint8List? uploadedVoice;
  static const replacementVoicePath = 'reporter/test-incident/report/new.m4a';
  final photoPreviews = <String>[];
  final extraIncidents = <CorrectiveIncident>[];
  List<CorrectiveRow> extraFacilities = const [];
  CorrectiveRow? configuredSite;
  String status;
  bool withdrawn = false;
  final actions = <String>[];
  final candidates = <CorrectiveRow>[];
  CorrectiveRow? savedRequirements;
  String? assignedWorker;
  CorrectiveRow incidentFields = const {};
  String? assistanceRequestedAt;
  CorrectiveRow? submittedReport;
  String? existingReport;
  final reportingLocations = <String, CorrectiveRow>{};
  final reportingLookups = <String>[];

  @override
  Future<CorrectiveRow?> reportingLocation(String facilityId) async {
    reportingLookups.add(facilityId);
    return reportingLocations[facilityId];
  }

  @override
  Future<String?> repeatCandidate(CorrectiveRow report) async => existingReport;

  @override
  Future<String> report(CorrectiveRow report, {String? photo}) async {
    submittedReport = report;
    return (report['repeat_of'] ?? report['id']) as String;
  }

  @override
  Future<String> reportReceipt(String id) async => 'CM-0001 · Burst pipe';
  final updates = <CorrectiveRow>[];
  final events = <CorrectiveRow>[];
  final helpQuestions = <String>[];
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
    if (!const {'reported', 'approved'}.contains(status)) ...{
      'worker_name': 'Test Account',
      'worker_id': actor,
    },
    'assistance_requested_at': assistanceRequestedAt,
    'description': 'Water is pooling around the sink.',
    'report_photo': savedPhoto,
    'voice_path': savedVoice,
    'created_at': '2026-11-12T04:00:00Z',
    'attempt': 1,
    'checklist': ['Confirm the repair'],
    ...incidentFields,
  });

  @override
  Future<int> unreadNotifications() async => 0;

  @override
  Future<String?> helpIntent(String question, List<String> topics) async {
    helpQuestions.add(question);
    return topics.contains('tracking') ? 'tracking' : null;
  }

  @override
  Future<List<CorrectiveRow>> categories() async => [
    {'name': 'Plumbing', 'team': 'Plumbing', 'active': true},
  ];

  @override
  Future<List<CorrectiveRow>> notifications() async => updates;

  @override
  Future<List<CorrectiveIncident>> list(
    String actor, {
    bool admin = false,
  }) async => [incident, ...extraIncidents];

  @override
  Future<CorrectiveRow?> site(String id) async => configuredSite;

  @override
  Future<List<CorrectiveRow>> sites() async => [?configuredSite];

  @override
  Future<void> deleteSite(String id) async {
    expect(id, 'facility');
    configuredSite = null;
  }

  @override
  Future<CorrectiveRow> saveSite(String id, CorrectiveRow payload) async {
    expect(id, 'facility');
    return configuredSite = {
      ...payload,
      'facility_id': id,
      'label': 'Library',
      'qr_token': 'test-token',
    };
  }

  @override
  Future<CorrectiveDetail> detail(String id) async =>
      CorrectiveDetail(incident, events, [], []);

  @override
  String get actorId => actor;

  @override
  Future<String> photoUrl(String path) async {
    photoPreviews.add(path);
    throw const CorrectiveException(
      'Image network is unavailable in this test',
    );
  }

  @override
  Future<CorrectiveRow> adminOptions(String id) async => {
    'candidates': candidates,
    'preventive': [],
    'triage': {'category': 'Plumbing', 'confidence': 87, 'priority': 'High'},
  };

  @override
  Future<CorrectiveRow> catalog() async => {
    'facilities': [
      ...extraFacilities,
      {
        'id': 'facility',
        'label': 'Library',
        'zone': 'Campus',
        'can_manage': true,
      },
    ],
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
    if (payload['voice_path'] case final String path when command == 'edit') {
      savedVoice = path;
    }
    if (command == 'withdraw') {
      status = 'dismissed';
      withdrawn = true;
    }
  }

  @override
  Future<String> uploadVoice(String id, Uint8List bytes, {bool dispatch = false}) async {
    uploadedVoice = bytes;
    return replacementVoicePath;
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
    if (command == 'requirements') savedRequirements = payload;
    if (command == 'assign') assignedWorker = payload['worker_id'] as String;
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
    if (command == 'assign_helpers') {
      expect(admin, isTrue);
      expect(payload['worker_ids'], ['helper-1']);
      expect(payload['requested_at'], assistanceRequestedAt);
      assistanceRequestedAt = null;
    }
  }
}

class _ReportingCamera extends MobileScannerPlatform {
  final captures = StreamController<BarcodeCapture>.broadcast();
  bool started = false;

  @override
  Stream<BarcodeCapture> get barcodesStream => captures.stream;

  @override
  Stream<TorchState> get torchStateStream => const Stream.empty();

  @override
  Stream<double> get zoomScaleStateStream => const Stream.empty();

  @override
  Future<MobileScannerViewAttributes> start(StartOptions options) async {
    started = true;
    return const MobileScannerViewAttributes(
      cameraDirection: CameraFacing.back,
      currentTorchMode: TorchState.off,
      size: Size(720, 1280),
    );
  }

  @override
  Widget buildCameraView() => const ColoredBox(color: Colors.black);

  @override
  Future<void> updateScanWindow(Rect? window) async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {}

  void scan(String code) =>
      captures.add(BarcodeCapture(barcodes: [Barcode(rawValue: code)]));
}

class _AdminFixture extends AdminData {
  _AdminFixture(super.client);

  @override
  Future<AdminRow> accounts(String action, AdminRow values) async => {
    'rows': <AdminRow>[],
    'hasNext': false,
  };
}

Future<void> _signIn(
  WidgetTester tester,
  TestAccounts accounts,
  _CorrectiveFixture corrective, {
  double width = 390,
  AdminData? administration,
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    Uni360App(
      accounts: accounts,
      loadAssignedWork: (_, _) async => [],
      corrective: corrective,
      administration: administration,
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

Future<void> _openAdminQueue(
  WidgetTester tester,
  _CorrectiveFixture repository, {
  CorrectiveAdminPage page = CorrectiveAdminPage.incidents,
  ValueChanged<CorrectiveAdminPage>? onNavigate,
}) async {
  tester.view.physicalSize = const Size(790, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(),
      home: Scaffold(
        body: CorrectiveAdmin(
          repository: repository,
          administratorId: repository.actor,
          page: page,
          onNavigate: onNavigate,
        ),
      ),
    ),
  );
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
  testWidgets('A signup confirmation opens the Uni360 sign-in form', (
    tester,
  ) async {
    final links = StreamController<Uri>();
    addTearDown(links.close);
    await tester.pumpWidget(
      Uni360App(
        accounts: TestAccounts(),
        loadAssignedWork: (_, _) async => [],
        corrective: _CorrectiveFixture('guest', status: 'reported'),
        confirmationLinks: links.stream,
      ),
    );
    expect(find.text('Welcome to Uni360'), findsOneWidget);
    links.add(correctiveRecoveryUri);
    await tester.pumpAndSettle();
    expect(find.text('Welcome to Uni360'), findsOneWidget);
    links.add(correctiveConfirmationUri);
    await tester.pumpAndSettle();
    expect(find.text('Welcome Back'), findsOneWidget);
    expect(find.text('Welcome to Uni360'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Welcome opens the camera before the public incident form', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const active = '12345678-1234-1234-1234-123456789abc';
    const inactive = '12345678-1234-1234-1234-123456789def';
    final repository = _CorrectiveFixture('guest', status: 'reported');
    repository.reportingLocations[active] = {
      'block': 'Block A',
      'level': 'Level 1',
      'room': 'A118',
    };
    final previousCamera = MobileScannerPlatform.instance;
    final camera = _ReportingCamera();
    MobileScannerPlatform.instance = camera;
    addTearDown(() async {
      MobileScannerPlatform.instance = previousCamera;
      await camera.captures.close();
    });

    await tester.pumpWidget(
      Uni360App(
        accounts: TestAccounts(),
        loadAssignedWork: (_, _) async => [],
        corrective: repository,
      ),
    );
    expect(
      find.widgetWithText(OutlinedButton, 'Report an incident'),
      findsOneWidget,
    );
    await tester.tap(find.text('Tap to scan a Reporting QR'));
    await tester.pumpAndSettle();
    expect(camera.started, isTrue);
    expect(find.byType(ScanWindowOverlay), findsOneWidget);
    expect(find.byType(IncidentReportScreen), findsNothing);

    camera.scan('facility-check-in-token');
    await tester.pumpAndSettle();
    expect(
      find.text(
        'This QR code is unverified. Scan the Reporting QR displayed at the facility.',
      ),
      findsOneWidget,
    );
    expect(repository.reportingLookups, isEmpty);

    camera.scan('uni360-report:$inactive');
    await tester.pumpAndSettle();
    expect(
      find.text('This Reporting QR location is inactive.'),
      findsOneWidget,
    );
    expect(find.byType(IncidentReportScreen), findsNothing);

    camera.scan(
      'https://example.invalid/functions/v1/uni360-reporting?reportFacility=$active',
    );
    await tester.pumpAndSettle();
    expect(repository.reportingLookups, [inactive, active]);
    expect(find.byType(MobileScanner), findsNothing);
    final form = tester.widget<IncidentReportScreen>(
      find.byType(IncidentReportScreen),
    );
    expect(form.initialFacility, active);
    expect(form.onGuestRegister, isNotNull);
    expect(
      find.widgetWithText(InputDecorator, 'Block A / Level 1 / A118'),
      findsOneWidget,
    );
    expect(find.text('Scan facility QR'), findsNothing);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Welcome to Uni360'), findsOneWidget);
  });

  testWidgets(
    'Voice evidence opens an in-app dialog when the file cannot load',
    (tester) async {
      final repository = _CorrectiveFixture('worker', status: 'in_progress');
      const path = 'evidence.m4a';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: CorrectiveVoiceMessage(repository, path)),
        ),
      );
      await tester.tap(find.text('Play voice message'));
      await tester.pumpAndSettle();

      expect(repository.photoPreviews, [path]);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Could not load the voice message.'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    },
  );

  testWidgets('Assistant opens report tracking and fault starters', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    addTearDown(() => SharedPreferences.setMockInitialValues({}));
    final account = TestAccounts(role: AccountRole.worker).profile;
    final repository = _CorrectiveFixture(
      account.id,
      status: 'resolved',
      ownsReport: true,
    );
    repository.events.add({
      'event': 'Work approved',
      'note': 'The pipe passed the leak check.',
      'actor_name': 'Campus operations',
      'occurred_at': '2026-11-13T04:00:00Z',
    });
    tester.view.physicalSize = const Size(390, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildWorkerTheme(buildAppTheme()),
        home: CorrectiveMobile(
          repository: repository,
          account: account,
          profile: const SizedBox(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Maintenance assistant'));
    await tester.pumpAndSettle();
    expect(find.text('Track my report'), findsOneWidget);
    Future<void> ask(String text) async {
      await tester.enterText(find.byType(TextField), text);
      await tester.tap(find.byTooltip('Ask with AI'));
      await tester.pumpAndSettle();
    }

    await ask('HI');
    expect(find.textContaining('Hi, I’m Uni.'), findsOneWidget);
    await ask('Can you help me ?');
    expect(find.textContaining('help you report a fault'), findsWidgets);
    await ask('Where is my report?');
    expect(find.textContaining('CM-0001 · Burst pipe'), findsOneWidget);
    expect(find.text('Open incident'), findsOneWidget);
    await ask('What was the outcome?');
    expect(
      find.textContaining('Latest decision: The pipe passed the leak check.'),
      findsOneWidget,
    );
    expect(repository.helpQuestions, isEmpty);
    await ask('Could you walk me through finding older requests?');
    expect(repository.helpQuestions, [
      'Could you walk me through finding older requests?',
    ]);
    await tester.tap(find.text('Open My reports'));
    await tester.pumpAndSettle();
    expect(find.text('Reports overview'), findsOneWidget);
    await _tapVisible(tester, find.text('Burst pipe'));
    expect(find.text('Current stage: Outcome'), findsOneWidget);
    expect(find.text('The pipe passed the leak check.'), findsWidgets);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Report an incident'));
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.widgetWithText(ChoiceChip, 'Water leak'));
    final report = find.byType(IncidentReportScreen);
    expect(
      find.descendant(
        of: report,
        matching: find.text('Water is leaking at this location.'),
      ),
      findsOneWidget,
    );
    expect(find.text('Use last location: Campus / Library'), findsNothing);
    expect(find.widgetWithText(InputDecorator, 'Campus location'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Maintenance display settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Larger text'));
    await tester.tap(find.text('Start with open incidents'));
    await tester.tap(find.text('Save settings'));
    await tester.pumpAndSettle();
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getBool('corrective.${account.id}.largerText'), isTrue);
    expect(preferences.getBool('corrective.${account.id}.hideClosed'), isTrue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final role in [AccountRole.worker, AccountRole.reporter]) {
    testWidgets('${role.name} needs a QR and keeps exact location separate', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.physicalSize = const Size(390, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const facility = '12345678-1234-1234-1234-123456789abc';
      final repository = _CorrectiveFixture(
        TestAccounts(role: role).profile.id,
        status: 'reported',
      )..reportingLocations[facility] = {
          'block': 'Block A',
          'level': 'Level 1',
          'room': 'A118',
        };
      final previousCamera = MobileScannerPlatform.instance;
      final camera = _ReportingCamera();
      MobileScannerPlatform.instance = camera;
      addTearDown(() async {
        MobileScannerPlatform.instance = previousCamera;
        await camera.captures.close();
      });
      await tester.pumpWidget(MaterialApp(home: IncidentReportScreen(repository)));
      await tester.pumpAndSettle();
      await _tapVisible(tester, find.text('Review and submit'));
      expect(find.text('Scan a facility QR to set Campus location before submitting.'), findsOneWidget);
      expect(repository.submittedReport, isNull);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 1200));
      await tester.pumpAndSettle();
      final exact = find.widgetWithText(TextFormField, 'Exact location (optional)');
      final extraLocation = role == AccountRole.worker ? 'Beside the entrance' : '';
      if (extraLocation.isNotEmpty) {
        await tester.enterText(exact, extraLocation);
      }
      await tester.tap(find.text('Scan facility QR'));
      await tester.pumpAndSettle();
      camera.scan('uni360-report:$facility');
      await tester.pumpAndSettle();
      expect(find.widgetWithText(InputDecorator, 'Block A / Level 1 / A118'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, 'Campus location'), findsNothing);
      expect(tester.widget<TextFormField>(exact).controller?.text, extraLocation);
      await tester.pumpWidget(const SizedBox.shrink());
      // The platform override must be cleared before Flutter verifies test invariants.
      debugDefaultTargetPlatformOverride = null;
    });
  }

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
        ownsReport: true,
      );
      repository.updates.add({
        'id': 1,
        'incident_id': _CorrectiveFixture.id,
        'title': 'Reported',
        'incident_title': 'Burst pipe',
        'created_at': '2026-11-12T04:00:00Z',
      });
      await _signIn(tester, accounts, repository, width: 1280);
      expect(
        tester.getSize(find.byType(SafeArea).first).width,
        PhoneViewport.maxWidth,
      );
      expect(find.text('Preventive Maintenance'), findsNothing);
      await _tapVisible(tester, find.text('Corrective Maintenance'));
      final theme = Theme.of(tester.element(find.text('Reports overview')));
      expect(theme.colorScheme.primary, WorkerColors.blue);
      expect(theme.scaffoldBackgroundColor, WorkerColors.background);
      expect(find.text('My reports'), findsOneWidget);
      expect(find.byTooltip('Report an incident'), findsOneWidget);
      expect(find.text('Assigned'), findsNothing);
      final footer = find.byKey(const ValueKey('corrective-footer'));
      Finder item(String label) =>
          find.descendant(of: footer, matching: find.text(label));
      final centers = [
        for (final label in [
          'My reports',
          'Ask Uni',
          'Report',
          'Updates',
          'Profile',
        ])
          tester.getCenter(item(label)).dx,
      ];
      for (var i = 2; i < centers.length; i++) {
        expect(
          centers[i] - centers[i - 1],
          closeTo(centers[1] - centers[0], 1),
        );
      }
      await tester.tap(item('Ask Uni'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Hi, I’m Uni.'), findsOneWidget);
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      await tester.tap(item('Updates'));
      await tester.pumpAndSettle();
      expect(find.text('CM-0001 · Burst pipe'), findsOneWidget);
      expect(find.text('Now: Awaiting review'), findsOneWidget);
      expect(
        find.text('Your report was received. Open it to see its progress.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Unread (1)'));
      await tester.pumpAndSettle();
      expect(find.text('New'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('A restored administrator opens the portal on startup', (
    tester,
  ) async {
    final accounts = TestAccounts(role: AccountRole.administrator);
    final repository = _CorrectiveFixture(
      accounts.profile.id,
      status: 'reported',
    );
    tester.view.physicalSize = const Size(1280, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      Uni360App(
        accounts: accounts,
        initialAccount: accounts.profile,
        loadAssignedWork: (_, _) async => [],
        corrective: repository,
        administration: _AdminFixture(repository.client),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Uni360 Administration'), findsOneWidget);
    expect(find.text('Administrator sign-in'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Admin login opens the dedicated portal from mobile sign-in', (
    tester,
  ) async {
    final accounts = TestAccounts(role: AccountRole.administrator);
    final repository = _CorrectiveFixture(
      accounts.profile.id,
      status: 'reported',
    );
    await _signIn(
      tester,
      accounts,
      repository,
      width: 1280,
      administration: _AdminFixture(repository.client),
    );
    expect(find.text('Use Admin login on the Uni360 website.'), findsOneWidget);
    expect(find.text('Campus operations'), findsNothing);

    await _tapVisible(tester, find.text('Admin login'));
    expect(find.byType(AdminDashboard), findsOneWidget);
    expect(tester.getSize(find.byType(AdminDashboard)).width, 1280);
    expect(find.text('Administrator sign-in'), findsOneWidget);

    Navigator.of(tester.element(find.byType(AdminDashboard))).pop();
    await tester.pumpAndSettle();
    expect(find.text('Welcome Back'), findsOneWidget);
    expect(
      tester.getSize(find.byType(SafeArea).first).width,
      PhoneViewport.maxWidth,
    );

    await _tapVisible(tester, find.text('Admin login'));
    await tester.enterText(
      find.byType(TextFormField).first,
      TestAccounts.email,
    );
    await tester.enterText(
      find.byType(TextFormField).last,
      TestAccounts.password,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
    await _tapVisible(
      tester,
      find.byKey(const ValueKey(('admin-nav', 'Account management'))),
    );
    expect(find.text('Worker Accounts'), findsOneWidget);
    final dashboardFont = Theme.of(tester.element(find.text('Worker Accounts')))
        .textTheme
        .bodyMedium
        ?.fontFamily;

    await _tapVisible(
      tester,
      find.byKey(
        const ValueKey(('corrective-nav', CorrectiveAdminPage.incidents)),
      ),
    );
    expect(tester.getSize(find.byType(CorrectiveAdmin)).width, 1024);
    expect(find.text('Reports to review'), findsOneWidget);
    final adminDock = find.byKey(const ValueKey('corrective-admin-footer'));
    expect(adminDock, findsNothing);
    await _tapVisible(
      tester,
      find.byKey(
        const ValueKey(('corrective-nav', CorrectiveAdminPage.dispatch)),
      ),
    );
    expect(find.textContaining('No repairs need assignment'), findsOneWidget);
    await _tapVisible(
      tester,
      find.byKey(
        const ValueKey(('corrective-nav', CorrectiveAdminPage.incidents)),
      ),
    );
    expect(find.text('CORRECTIVE MAINTENANCE'), findsOneWidget);
    expect(find.text('Sign out'), findsOneWidget);
    final correctiveFont = Theme.of(
      tester.element(find.byType(CorrectiveAdmin)),
    ).textTheme.bodyMedium?.fontFamily;
    expect(correctiveFont, dashboardFont);
    await tester.tap(find.text('Campus / Library'));
    await tester.pumpAndSettle();
    expect(find.text('Sign out'), findsOneWidget);
    expect(find.text('Review and approve'), findsOneWidget);
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(find.text('Incident history'), findsOneWidget);
    expect(find.text('Review and approve'), findsNothing);
    await tester.tap(find.text('Back to incidents'));
    await tester.pumpAndSettle();
    expect(find.text('Burst pipe'), findsOneWidget);

    await _tapVisible(
      tester,
      find.byKey(
        const ValueKey(('corrective-nav', CorrectiveAdminPage.dispatch)),
      ),
    );
    expect(find.textContaining('No repairs need assignment'), findsOneWidget);
    expect(find.text('Burst pipe'), findsNothing);
    await _tapVisible(
      tester,
      find.byKey(
        const ValueKey(('corrective-nav', CorrectiveAdminPage.incidents)),
      ),
    );
    expect(find.text('Burst pipe'), findsOneWidget);
    await _tapVisible(
      tester,
      find.byKey(
        const ValueKey(('corrective-nav', CorrectiveAdminPage.analytics)),
      ),
    );
    expect(find.text('Corrective analytics'), findsOneWidget);
    expect(find.text('Sign out'), findsOneWidget);
    await _tapVisible(
      tester,
      find.byKey(
        const ValueKey(('corrective-nav', CorrectiveAdminPage.settings)),
      ),
    );
    expect(find.text('Set up facility QR'), findsOneWidget);
    expect(find.text('Maintenance categories'), findsNothing);
    expect(find.text('Sign out'), findsOneWidget);
    repository.extraFacilities = [
      for (var i = 0; i < 2000; i++)
        {'id': 'room-$i', 'label': 'Block A / Room $i', 'can_manage': true},
      {
        'id': 'restricted',
        'label': 'Library restricted store',
        'can_manage': false,
      },
    ];
    await tester.tap(find.text('Set up facility QR'));
    await tester.pumpAndSettle();
    expect(find.text('Block A / Room 0'), findsNothing);
    final facilitySearch = find.widgetWithText(
      TextField,
      'Search for a facility',
    );
    await tester.enterText(facilitySearch, 'Block B /');
    await tester.pumpAndSettle();
    expect(find.text('Block A / Room 0'), findsNothing);
    await tester.enterText(facilitySearch, 'library');
    await tester.pumpAndSettle();
    expect(find.text('Library restricted store'), findsNothing);
    await tester.tap(find.text('Library'));
    await tester.pumpAndSettle();
    expect(find.text('Use current location'), findsOneWidget);
    expect(find.text('Latitude'), findsNothing);
    final pinField = find.widgetWithText(TextFormField, 'Paste a map pin');
    await tester.enterText(pinField, '91, 101.728');
    await tester.tap(find.text('Save site'));
    await tester.pumpAndSettle();
    expect(repository.configuredSite, isNull);
    await tester.enterText(pinField, '3.215, 101.728');
    await tester.tap(find.text('Save site'));
    await tester.pumpAndSettle();
    expect(repository.configuredSite?['latitude'], 3.215);
    expect(repository.configuredSite?['longitude'], 101.728);
    expect(repository.configuredSite?['radius_m'], 60);
    expect(find.text('Facility check-in settings'), findsNothing);
    expect(find.text('Library'), findsOneWidget);
    expect(find.byTooltip('Download QR for reprinting'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Search facilities'),
      'no match',
    );
    await tester.pumpAndSettle();
    expect(find.text('Library'), findsNothing);
    await tester.enterText(
      find.widgetWithText(TextField, 'Search facilities'),
      '',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Edit facility QR'));
    await tester.pumpAndSettle();
    expect(find.text('Saved check-in location'), findsOneWidget);
    expect(find.text('Replace QR code when saving'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete facility QR'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete QR'));
    await tester.pumpAndSettle();
    expect(repository.configuredSite, isNull);
    expect(find.text('No facility QRs have been set up yet.'), findsOneWidget);
    await _tapVisible(
      tester,
      find.byKey(
        const ValueKey(('corrective-nav', CorrectiveAdminPage.incidents)),
      ),
    );
    await tester.tap(find.text('Report an incident'));
    await tester.pumpAndSettle();
    expect(find.text('Sign out'), findsOneWidget);
    expect(find.byType(IncidentReportScreen), findsOneWidget);
    await tester.tap(find.byTooltip('Back to incidents'));
    await tester.pumpAndSettle();
    expect(find.text('Burst pipe'), findsOneWidget);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 500));
    await tester.pumpAndSettle();
    await _tapVisible(
      tester,
      find.byKey(const ValueKey(('admin-nav', 'Account management'))),
    );
    expect(find.text('Worker Accounts'), findsOneWidget);
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    expect(find.text('Sign out of Uni360?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Worker Accounts'), findsOneWidget);
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.widgetWithText(FilledButton, 'Sign out'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Administrator sign-in'), findsOneWidget);
  });

  testWidgets('The admin incident list defaults to every status', (
    tester,
  ) async {
    final repository = _CorrectiveFixture('admin', status: 'reported');
    repository.extraIncidents.addAll([
      CorrectiveIncident({
        ...repository.incident.data,
        'id': 'archived-case',
        'title': 'Archived repair',
        'status': 'resolved',
        'archived_at': '2026-11-13T04:00:00Z',
      }),
      CorrectiveIncident({
        ...repository.incident.data,
        'id': 'withdrawn-case',
        'title': 'Withdrawn repair',
        'status': 'dismissed',
        'withdrawn_at': '2026-11-13T04:00:00Z',
      }),
    ]);
    await _openAdminQueue(tester, repository);
    expect(find.text('All statuses'), findsOneWidget);
    expect(find.text('Burst pipe'), findsOneWidget);
    expect(find.text('Archived repair'), findsOneWidget);
    expect(find.text('Withdrawn repair'), findsOneWidget);
    await tester.tap(find.text('All statuses'));
    await tester.pumpAndSettle();
    expect(find.text('Active incidents'), findsNothing);
    await tester.tap(find.text('Needs review'));
    await tester.pumpAndSettle();
    expect(find.text('Burst pipe'), findsOneWidget);
    expect(find.text('Archived repair'), findsNothing);
    expect(find.text('Withdrawn repair'), findsNothing);
  });

  testWidgets('Admin filters open a compact report date dialog', (
    tester,
  ) async {
    final repository = _CorrectiveFixture('admin', status: 'reported');
    repository.extraIncidents.add(
      CorrectiveIncident({
        ...repository.incident.data,
        'id': 'medium-case',
        'title': 'Leaking tap',
        'urgency': 'Medium',
      }),
    );
    await _openAdminQueue(tester, repository);
    expect(find.text('All priorities'), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'Filters'));
    await tester.pumpAndSettle();
    expect(find.text('All priorities'), findsOneWidget);
    await tester.tap(find.text('Select report dates'));
    await tester.pumpAndSettle();
    final dateDialog = find.descendant(
      of: find.byType(DateRangePickerDialog),
      matching: find.byType(Dialog),
    );
    final size = tester.getSize(dateDialog);
    expect(size.width, lessThanOrEqualTo(488));
    expect(size.height, lessThanOrEqualTo(580));
    expect(find.text('Apply dates'), findsOneWidget);
    final today = find
        .descendant(
          of: dateDialog,
          matching: find.text(DateTime.now().day.toString()),
        )
        .hitTestable()
        .first;
    await tester.tap(today);
    await tester.pumpAndSettle();
    await tester.tap(today);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply dates'));
    await tester.pumpAndSettle();
    expect(dateDialog, findsNothing);
    expect(find.text('Filters (1)'), findsOneWidget);
    await tester.tap(find.text('Clear filters'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All priorities'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Medium').last);
    await tester.pumpAndSettle();
    expect(find.text('Filters (1)'), findsOneWidget);
    expect(find.text('Leaking tap'), findsOneWidget);
    expect(find.text('Burst pipe'), findsNothing);
    final mediumBadge = find.widgetWithText(CorrectiveBadge, 'Medium');
    expect(
      tester.widget<CorrectiveBadge>(mediumBadge).foreground,
      const Color(0xFFAD4400),
    );
    await tester.tap(find.text('Clear filters'));
    await tester.pumpAndSettle();
    expect(find.text('All priorities'), findsOneWidget);
    expect(find.text('Burst pipe'), findsOneWidget);
  });

  testWidgets('Analytics renders real reports when none are marked fake', (
    tester,
  ) async {
    final repository = _CorrectiveFixture('admin', status: 'reported');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CorrectiveAnalyticsScreen([
            repository.incident,
          ], onRefresh: () {}, onOpenIncident: (_) {}),
        ),
      ),
    );
    await _tapVisible(tester, find.text('All time'));
    await tester.tap(find.text('Specific year'));
    await tester.pumpAndSettle();
    expect(find.text('Choose a date in the year'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Reports marked as fake · 0'), 400);
    expect(find.text('No reports marked as fake in this period'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Analytics always excludes demo incidents', (tester) async {
    final repository = _CorrectiveFixture('admin', status: 'reported');
    final demo = CorrectiveIncident({
      ...repository.incident.data,
      'title': '[Demo] Broken chair',
      'triage': {'demo_seed': 'test'},
      'created_at': '2026-10-31T16:15:00Z',
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CorrectiveAnalyticsScreen([demo], onRefresh: () {}, onOpenIncident: (_) {}),
        ),
      ),
    );
    expect(find.text('Include demo reports'), findsNothing);
    expect(find.text('1 demo report included'), findsNothing);
    expect(find.text('Reports by month'), findsNothing);
    expect(
      find.text(
        'No reports are available for the selected period and filters.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('Intake displays triage and requires approval before dispatch', (
    tester,
  ) async {
    final accounts = TestAccounts(role: AccountRole.administrator);
    final repository = _CorrectiveFixture(
      accounts.profile.id,
      status: 'reported',
    );
    await _openAdminQueue(tester, repository);
    await _tapVisible(tester, find.text('Burst pipe'));
    await tester.scrollUntilVisible(
      find.textContaining('87%'),
      160,
      scrollable: find.byType(Scrollable).last,
    );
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

  testWidgets('Helper picker requires a request and excludes the lead', (
    tester,
  ) async {
    final repository = _CorrectiveFixture('lead', status: 'assigned')
      ..candidates.addAll([
        {'worker_id': 'lead', 'worker_name': 'Lead candidate'},
        {'worker_id': 'helper-1', 'worker_name': 'Available helper'},
      ]);
    await _openAdminQueue(tester, repository);
    await _tapVisible(tester, find.text('Burst pipe'));
    expect(find.text('Assign approved work'), findsNothing);
    expect(find.text('Choose helpers'), findsNothing);

    repository.assistanceRequestedAt = '2026-12-08T01:00:00Z';
    await tester.tap(find.byTooltip('Refresh details'));
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.text('Choose helpers'));
    expect(find.text('Lead candidate'), findsNothing);
    await tester.tap(find.text('Available helper'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Assign helpers'));
    await tester.pumpAndSettle();
    expect(repository.actions, ['assign_helpers']);
    expect(find.text('Choose helpers'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Assignment uses live workforce roles, skills and employee IDs', (
    tester,
  ) async {
    final workforce = [
      {
        'worker_id': 'worker-a',
        'full_name': 'Ali Hassan',
        'employee_id': 'EMP-0521',
      },
      {
        'worker_id': 'worker-b',
        'full_name': 'Maya Tan',
        'employee_id': 'EMP-0522',
      },
      {
        'worker_id': 'worker-c',
        'full_name': 'Ali Rahman',
        'employee_id': 'EMP-0523',
      },
    ];
    final client = MockClient((request) async {
      final data = switch (request.url.pathSegments.last) {
        'workforce_job_roles' => ['Facilities Technician', 'Gardener'],
        'assigned_workforce_skills' => [
          {'skill_id': 'skill-irrigation', 'skill_name': 'Irrigation repair'},
        ],
        'workforce_directory' => workforce,
        final endpoint => throw StateError('Unexpected request to $endpoint'),
      };
      return http.Response(
        jsonEncode(data),
        200,
        headers: {'content-type': 'application/json'},
        request: request,
      );
    });
    addTearDown(client.close);
    final repository =
        _CorrectiveFixture('admin', status: 'approved', httpClient: client)
          ..candidates.addAll([
            {'worker_id': 'worker-b', 'worker_name': 'Maya Tan', 'workload': 0},
            {
              'worker_id': 'worker-a',
              'worker_name': 'Ali Hassan',
              'workload': 1,
            },
          ]);
    await _openAdminQueue(
      tester,
      repository,
      page: CorrectiveAdminPage.dispatch,
    );
    await _tapVisible(tester, find.text('Burst pipe'));
    await _tapVisible(tester, find.text('Edit assignment requirements'));
    expect(find.text('Assignment requirements'), findsOneWidget);
    expect(
      find.text('Workforce roles and skills could not be loaded.'),
      findsNothing,
      reason: 'Workforce data should populate the assignment dialog.',
    );
    await tester.tap(find.text('Any role'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gardener').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('No specific skill'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Irrigation repair').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save requirements'));
    await tester.pumpAndSettle();
    expect(repository.savedRequirements, {
      'role': 'gardener',
      'skill_id': 'skill-irrigation',
      'urgency': 'Critical',
    });

    final search = find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          widget.decoration?.labelText == 'Find an eligible worker',
    );
    await _tapVisible(tester, search);
    await tester.enterText(search, 'Ali');
    await tester.pumpAndSettle();
    expect(find.text('Ali Hassan'), findsOneWidget);
    expect(find.text('Ali Rahman'), findsNothing);
    expect(find.text('Maya Tan'), findsNothing);
    await tester.enterText(search, 'emp-0521');
    await tester.pumpAndSettle();
    expect(find.text('Ali Hassan'), findsOneWidget);
    await _tapVisible(tester, find.widgetWithText(OutlinedButton, 'Assign'));
    await tester.enterText(
      find.byType(TextFormField).last,
      'Assign the repair.',
    );
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(repository.assignedWorker, 'worker-a');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Desktop review cards can reopen after collapsing', (
    tester,
  ) async {
    final repository = _CorrectiveFixture('admin', status: 'reported');
    for (var index = 2; index <= 24; index++) {
      repository.extraIncidents.add(CorrectiveIncident({
        ...repository.incident.data,
        'id': 'reported-$index',
        'reference': index,
        'title': 'Reported fault $index',
      }));
    }
    await _openAdminQueue(tester, repository);
    tester.view.physicalSize = const Size(1320, 960);
    await tester.pumpAndSettle();
    final heading = find.text('Needs review');
    expect(find.byType(DataTable), findsNothing);
    for (var attempt = 0; attempt < 2; attempt++) {
      await _tapVisible(tester, heading);
      expect(tester.widget<DataTable>(find.byType(DataTable)).rows, hasLength(20));
      expect(tester.takeException(), isNull);
      await _tapVisible(tester, heading);
      expect(find.byType(DataTable), findsNothing);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Overdue cases and assigned staff are easy to find', (
    tester,
  ) async {
    final repository = _CorrectiveFixture('admin', status: 'submitted')
      ..incidentFields = {
        'worker_name': 'Ali Hassan',
        'helper_names': ['Maya Tan'],
        'target_at': '2026-11-12T04:00:00Z',
      };
    repository.extraIncidents.add(
      CorrectiveIncident({
        ...repository.incident.data,
        'id': 'resolved-incident',
        'reference': 2,
        'title': 'Resolved loose sign',
        'status': 'resolved',
      }),
    );
    await _openAdminQueue(tester, repository, onNavigate: (_) {});
    await _tapVisible(tester, find.text('Overdue incidents'));
    expect(find.text('Overdue only'), findsOneWidget);
    expect(find.byType(CorrectiveOverdueIcon), findsOneWidget);
    expect(find.text('Resolved loose sign'), findsNothing);
    await _tapVisible(tester, find.text('Burst pipe'));
    for (final tab in ['Work & evidence', 'History', 'Report']) {
      await _tapVisible(tester, find.text(tab));
      expect(find.text('Assigned staff'), findsOneWidget);
      expect(find.text('Lead worker: Ali Hassan'), findsOneWidget);
      expect(find.text('Helpers: Maya Tan'), findsOneWidget);
      expect(find.text('Overdue'), findsOneWidget);
      expect(find.textContaining('Target:'), findsOneWidget);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'Declining GPS still submits the incident without a location pin',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final reporter = _CorrectiveFixture('reporter', status: 'reported');
      await tester.pumpWidget(
        MaterialApp(
          home: IncidentReportScreen(
            reporter,
            initialFacility: 'facility',
            administrator: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Share GPS with admin'), findsNothing);
      for (final (label, value) in [
        ('Exact location', 'First floor'),
        ('Short title', 'Broken light'),
        ('What happened?', 'The light has stopped working.'),
      ]) {
        final field = find.widgetWithText(TextFormField, label);
        await tester.ensureVisible(field);
        await tester.enterText(field, value);
      }
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await _tapVisible(tester, find.text('Review and submit'));
      await tester.tap(find.text('Submit report'));
      await tester.pumpAndSettle();
      expect(find.text('Share your current location?'), findsOneWidget);
      expect(reporter.submittedReport, isNull);
      await tester.tap(find.text('No, continue'));
      await tester.pumpAndSettle();
      expect(reporter.submittedReport!.containsKey('position'), isFalse);
      expect(find.text('Report received'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('A repeat must be confirmed and opens the original report', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final reporter = _CorrectiveFixture('reporter', status: 'reported')
      ..existingReport = _CorrectiveFixture.id;
    IncidentReportResult? result;
    await tester.pumpWidget(
      MaterialApp(
        home: IncidentReportScreen(
          reporter,
          initialFacility: 'facility',
          administrator: true,
          onExit: (value) => result = value,
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final (label, value) in [
      ('Exact location', 'First floor'),
      ('Short title', 'Broken light'),
      ('What happened?', 'The light has stopped working.'),
    ]) {
      final field = find.widgetWithText(TextFormField, label);
      await tester.ensureVisible(field);
      await tester.enterText(field, value);
    }
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    Future<void> review() async {
      await _tapVisible(tester, find.text('Review and submit'));
      await tester.tap(find.text('Submit report'));
      await tester.pumpAndSettle();
      expect(find.text('You already reported this incident'), findsOneWidget);
    }

    await review();
    await tester.tap(find.text('Go back'));
    await tester.pumpAndSettle();
    expect(reporter.submittedReport, isNull);
    await review();
    await tester.tap(find.text('Update existing report'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('No, continue'));
    await tester.pumpAndSettle();
    expect(reporter.submittedReport?['repeat_of'], _CorrectiveFixture.id);
    expect(find.text('Report updated'), findsOneWidget);
    await tester.tap(find.text('Track report'));
    await tester.pumpAndSettle();
    expect(result, (id: _CorrectiveFixture.id, openDetails: true));
  });

  testWidgets('Admin facility search matches the requested block', (tester) async {
    final administrator = _CorrectiveFixture('admin', status: 'reported')
      ..extraFacilities = [
        {'id': 'a101', 'label': 'Block A / Level 1 / A101', 'type': 'room', 'can_manage': true},
        {'id': 'b101', 'label': 'Block B / Level 1 / B101', 'type': 'room', 'can_manage': true},
      ];
    await tester.pumpWidget(MaterialApp(
      home: IncidentReportScreen(administrator, administrator: true),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Campus location'),
      'Block B /',
    );
    await tester.pumpAndSettle();
    expect(find.text('Block A / Level 1 / A101'), findsNothing);
    expect(find.text('Block B / Level 1 / B101'), findsOneWidget);
  });

  testWidgets('Only the reporter can open the edit form with saved evidence', (
    tester,
  ) async {
    const path = 'report/current.jpg';
    final owner = _CorrectiveFixture(
      'reporter',
      status: 'reported',
      ownsReport: true,
      savedPhoto: path,
    );
    await tester.pumpWidget(
      MaterialApp(home: IncidentReportScreen(owner, pending: owner.incident)),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Current attachment'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Current attachment'), findsOneWidget);
    expect(owner.photoPreviews, [path]);
    expect(find.byType(CheckboxListTile), findsNothing);

    final administrator = _CorrectiveFixture('admin', status: 'reported');
    await tester.pumpWidget(
      MaterialApp(
        key: const ValueKey('other-session'),
        home: IncidentReportScreen(
          administrator,
          pending: owner.incident,
          administrator: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TextFormField), findsNothing);
    expect(find.textContaining('Only the original reporter'), findsOneWidget);
    expect(administrator.photoPreviews, isEmpty);
  });

  testWidgets('Incident details show the description and photo finding', (
    tester,
  ) async {
    final repository = _CorrectiveFixture('reporter', status: 'reported');
    final incident = CorrectiveIncident({
      ...repository.incident.data,
      'triage': {
        'vision_status': 'vision_fault',
        'observation': 'Possible visible leak from sink plumbing.',
        'photo_category': 'Plumbing',
        'photo_priority': 'Medium',
      },
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: IncidentSummary(incident, repository),
          ),
        ),
      ),
    );
    final description = find.ancestor(
      of: find.text('Reporter description'),
      matching: find.byType(CorrectivePanel),
    );
    expect(
      find.descendant(
        of: description,
        matching: find.text('Water is pooling around the sink.'),
      ),
      findsOneWidget,
    );
    expect(find.text('Location'), findsOneWidget);
    expect(find.text('Report details'), findsOneWidget);
    expect(
      find.text('Possible visible leak from sink plumbing.'),
      findsOneWidget,
    );
    expect(find.text('Photo priority · Medium'), findsOneWidget);
  });

  test(
    'Report status badges distinguish pending, withdrawn and successful cases',
    () {
      CorrectiveBadge badge(String status, {bool withdrawn = false}) =>
          CorrectiveBadge.status(
            CorrectiveIncident({
              'status': status,
              if (withdrawn) 'withdrawn_at': '2026-11-26T15:46:00Z',
            }),
          );
      expect(badge('reported').background, const Color(0xFFFFF0A7));
      expect(
        badge('dismissed', withdrawn: true).background,
        const Color(0xFFFFE6E7),
      );
      expect(badge('approved').background, const Color(0xFFD8F5E4));
      expect(badge('resolved').background, const Color(0xFFD8F5E4));
    },
  );

  testWidgets('Reporter confirms before opening the pending report editor', (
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
    await _tapVisible(tester, find.text('Edit pending report'));
    expect(find.byType(CorrectiveHistory), findsNothing);
    expect(find.text('Edit report CM-0001?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(IncidentReportScreen), findsNothing);
    await _tapVisible(tester, find.text('Edit pending report'));
    await tester.tap(find.text('Continue to edit'));
    await tester.pumpAndSettle();
    expect(find.byType(IncidentReportScreen), findsOneWidget);
    expect(repository.actions, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Pending report editor saves a replacement voice message', (
    tester,
  ) async {
    final repository = _CorrectiveFixture(
      'reporter',
      status: 'reported',
      ownsReport: true,
      savedPhoto: 'reporter/test-incident/report/evidence.jpg',
    )..savedVoice = 'reporter/test-incident/report/old.m4a';
    final bytes = Uint8List.fromList([1, 2, 3]);
    const channel = MethodChannel('uni360/repair_voice');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => switch (call.method) {
        'stop' => bytes,
        'level' => 0.5,
        _ => null,
      },
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    IncidentReportResult? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: IncidentReportScreen(
          repository,
          pending: repository.incident,
          onExit: (result) => saved = result,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.text('Replace voice message'));
    await tester.tap(find.byTooltip('Start recording'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.byTooltip('Stop recording'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Attach'));
    await tester.pumpAndSettle();
    expect(repository.savedVoice, endsWith('old.m4a'));

    await _tapVisible(tester, find.text('Review changes'));
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(repository.uploadedVoice, bytes);
    expect(repository.savedVoice, _CorrectiveFixture.replacementVoicePath);
    expect(saved?.id, _CorrectiveFixture.id);
  });

  testWidgets(
    'Reporter profile and password use the same mobile theme from home and reports',
    (tester) async {
      final accounts = TestAccounts(role: AccountRole.reporter);
      final repository = _CorrectiveFixture(
        accounts.profile.id,
        status: 'reported',
      );
      await _signIn(tester, accounts, repository);
      await tester.tap(find.byTooltip('My profile'));
      await tester.pumpAndSettle();
      final homeTheme = Theme.of(tester.element(find.text('Personal details')));
      expect(homeTheme.colorScheme.primary, WorkerColors.blue);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await _tapVisible(tester, find.text('Corrective Maintenance'));
      await _tapVisible(tester, find.text('Profile'));
      expect(
        Theme.of(tester.element(find.text('Personal details'))).colorScheme,
        homeTheme.colorScheme,
      );
      await _tapVisible(tester, find.text('Change password'));
      expect(
        Theme.of(tester.element(find.text('New password'))).colorScheme,
        homeTheme.colorScheme,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Returning to a profile paints the uploaded avatar on the first frame',
    (tester) async {
      final accounts = TestAccounts(role: AccountRole.reporter);
      accounts.profile = Account(
        id: accounts.profile.id,
        employeeId: accounts.profile.employeeId,
        email: accounts.profile.email,
        name: accounts.profile.name,
        phone: '',
        role: AccountRole.reporter,
        photoPath: 'reporter/photo.png',
      );
      final controller = AccountController(accounts);
      addTearDown(controller.dispose);
      await controller.signIn(TestAccounts.email, TestAccounts.password);
      final photo = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aLxkAAAAASUVORK5CYII=',
      );
      await controller.updateProfile('Reporter', '', photo: photo);
      final avatar = MaterialApp(
        home: AccountAvatar(
          controller: controller,
          profile: controller.account!,
        ),
      );
      await tester.pumpWidget(avatar);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(avatar);
      expect(
        tester.widget<ProfileAvatar>(find.byType(ProfileAvatar)).preview,
        same(photo),
      );
      await controller.signOut();
      await controller.signIn(TestAccounts.email, TestAccounts.password);
      expect(await controller.profilePhoto(controller.account!), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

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
    final withdraw = find.widgetWithText(FilledButton, 'Withdraw report');
    final trigger = tester.widget<FilledButton>(withdraw);
    expect(
      Theme.of(tester.element(withdraw)).colorScheme.primary,
      WorkerColors.blue,
    );
    expect(
      trigger.style?.backgroundColor?.resolve({}),
      Theme.of(tester.element(withdraw)).colorScheme.error,
    );
    await _tapVisible(tester, find.text('Withdraw report'));
    expect(find.text('Withdraw this report?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(repository.actions, isEmpty);
    await _tapVisible(tester, find.text('Withdraw report'));
    await tester.tap(find.text('Withdraw'));
    await tester.pumpAndSettle();
    expect(repository.actions, ['withdraw']);
    expect(find.text('Withdrawn'), findsOneWidget);
    expect(find.text('Edit pending report'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Worker filters fit a narrow screen and reset the result list', (
    tester,
  ) async {
    final accounts = TestAccounts();
    final repository = _CorrectiveFixture(
      accounts.profile.id,
      status: 'assigned',
    );
    await _signIn(tester, accounts, repository, width: 320);
    await _tapVisible(tester, find.text('Corrective Maintenance'));
    await _tapVisible(tester, find.text('Filters'));
    await _tapVisible(tester, find.text('All priorities'));
    await tester.tap(find.text('Low').last);
    await tester.pumpAndSettle();
    expect(find.text('No incidents match these filters.'), findsOneWidget);
    expect(find.text('Burst pipe'), findsNothing);
    await _tapVisible(tester, find.text('Clear filters'));
    expect(find.text('Burst pipe'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'Corrective footer switches the worker sections on a narrow phone',
    (tester) async {
      final accounts = TestAccounts();
      final repository =
          _CorrectiveFixture(
              accounts.profile.id,
              status: 'assigned',
              ownsReport: true,
            )
            ..updates.add({
              'title': 'Assigned to you',
              'incident_title': 'Burst pipe',
              'created_at': '2026-11-12T04:00:00Z',
            });
      await _signIn(tester, accounts, repository, width: 320);
      await _tapVisible(tester, find.text('Corrective Maintenance'));
      final footer = find.byKey(const ValueKey('corrective-footer'));
      final footerTop = tester.getTopLeft(footer).dy;
      final addIncident = find.byTooltip('Report an incident');
      expect(tester.getCenter(addIncident).dx, tester.getCenter(footer).dx);
      expect(
        tester.getBottomLeft(find.byType(ListView)).dy,
        lessThanOrEqualTo(footerTop),
      );
      expect(find.text('Assigned incidents'), findsOneWidget);

      await tester.tap(find.text('My reports'));
      await tester.pumpAndSettle();
      expect(find.text('Your reports'), findsOneWidget);
      expect(find.byTooltip('Report an incident'), findsOneWidget);

      await tester.tap(find.text('Updates'));
      await tester.pumpAndSettle();
      expect(find.text('Assigned to you'), findsOneWidget);
      expect(find.text('Your reports'), findsNothing);
      expect(tester.getTopLeft(footer).dy, footerTop);

      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();
      expect(find.byType(AccountProfileScreen), findsOneWidget);
      expect(find.text('My profile'), findsOneWidget);
      await tester.tap(find.byTooltip('Edit profile'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField).first,
        'Updated Worker',
      );
      await _tapVisible(tester, find.text('Update Profile'));
      expect(find.text('Updated Worker'), findsOneWidget);

      await tester.tap(addIncident);
      await tester.pumpAndSettle();
      expect(find.text('Report an incident'), findsOneWidget);
      expect(find.text('Reported priority'), findsNothing);
      await _tapVisible(tester, find.text('Add photo or video'));
      expect(find.text('Choose a photo'), findsOneWidget);
      expect(find.text('Choose a video'), findsOneWidget);
      expect(find.textContaining('Up to 30 seconds'), findsWidgets);
      await tester.tapAt(const Offset(20, 100));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Assigned'));
      await tester.pumpAndSettle();
      expect(find.text('Assigned incidents'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await _tapVisible(tester, find.text('Preventive Maintenance'));
      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();
      expect(find.text('Updated Worker'), findsOneWidget);
    },
  );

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
      expect(find.text('Current stage: Repair'), findsOneWidget);
      expect(find.text('What happens next'), findsNothing);
      await _tapVisible(tester, find.text('Acknowledge assignment'));
      expect(repository.actions, ['acknowledge']);
      expect(find.text('Scan facility QR and check in'), findsOneWidget);
      repository.status = 'checked_in';
      await tester.tap(find.byTooltip('Refresh incident'));
      await tester.pumpAndSettle();
      expect(find.text('Start work timer'), findsNothing);
      expect(repository.actions, ['acknowledge', 'start']);
      expect(find.text('Repair evidence'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Completed work keeps a case visible after approval and resolution',
    (tester) async {
      final accounts = TestAccounts(role: AccountRole.administrator);
      final repository = _CorrectiveFixture(
        accounts.profile.id,
        status: 'submitted',
      );
      repository.extraIncidents.addAll([
        for (final (reference, title, status, archived) in [
          (2, 'Earlier resolved repair', 'resolved', false),
          (3, 'Archived repair', 'resolved', true),
          (4, 'Repair in progress', 'in_progress', false),
        ])
          CorrectiveIncident({
            ...repository.incident.data,
            'id': 'case-$reference',
            'reference': reference,
            'title': title,
            'status': status,
            if (archived) 'archived_at': '2026-11-13T04:00:00Z',
          }),
      ]);
      await _openAdminQueue(
        tester,
        repository,
        page: CorrectiveAdminPage.evidence,
      );
      expect(find.text('Check completed work'), findsOneWidget);
      expect(find.text('Earlier resolved repair'), findsOneWidget);
      expect(find.text('Archived repair'), findsNothing);
      expect(find.text('Repair in progress'), findsNothing);
      expect(
        tester.getTopLeft(find.text('Burst pipe')).dy,
        lessThan(tester.getTopLeft(find.text('Earlier resolved repair')).dy),
      );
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
      await _tapVisible(tester, find.text('Back to incidents'));
      await tester.enterText(find.byType(TextField), 'CM-0001');
      await tester.pumpAndSettle();
      expect(find.text('Burst pipe'), findsOneWidget);
      expect(find.text('Resolved'), findsOneWidget);
      expect(find.text('Earlier resolved repair'), findsNothing);
      await _tapVisible(tester, find.text('Burst pipe'));
      expect(find.text('No site visits have been recorded.'), findsOneWidget);
      expect(find.text('Approve and resolve'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
