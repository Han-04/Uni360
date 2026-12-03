import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show CachingAssetBundle, MethodChannel, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:uni360/app/uni360_app.dart';
import 'package:uni360/core/theme/app_theme.dart';
import 'package:uni360/core/utils/formatters.dart';
import 'package:uni360/features/preventive/application/preventive_controller.dart';
import 'package:uni360/features/preventive/data/assigned_work_repository.dart';
import 'package:uni360/features/preventive/data/campus_position.dart';
import 'package:uni360/features/preventive/data/mock_preventive_repository.dart';
import 'package:uni360/features/preventive/data/mock_verification_service.dart';
import 'package:uni360/features/preventive/presentation/screens/assigned_work_details.dart';
import 'package:uni360/features/preventive/presentation/screens/worker_shell.dart';
import 'package:uni360/features/preventive/presentation/widgets/campus_map.dart';
import 'package:uni360/features/workforce/worker_profile_repository.dart';
import 'package:uni360/shared/account/account.dart';
import 'package:uni360/shared/account/account_controller.dart';
import 'package:url_launcher/link.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'support/test_accounts.dart';

Future<void> reveal(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(
    target,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await Scrollable.ensureVisible(tester.element(target), alignment: .3);
  await tester.pumpAndSettle();
}

Future<List<AssignedWork>> noWork(String worker, DateTime? date) async => [];

AssignedWork cleaningOn(DateTime date) => AssignedWork(
  id: 'approved-work-order',
  title: 'Approved toilet cleaning',
  instructions: 'Clean the assigned washroom.',
  starts: DateTime(date.year, date.month, date.day, 11),
  ends: DateTime(date.year, date.month, date.day, 12, 30),
  locations: const ['Block D / Level 1 / Female Toilet'],
  checklist: const ['Clean fixtures'],
);

class TestWorkActions implements AssignedWorkActions {
  TestWorkActions([DateTime? day])
    : initial = cleaningOn(day ?? malaysiaToday());

  final AssignedWork initial;
  AssignedWorkStatus status = AssignedWorkStatus.assigned;
  final checkedItems = <int>{};
  final evidencePaths = <String>[];
  Future<String> Function(String)? loadPhotoUrl;
  String notes = '';
  DateTime? location;

  @override
  Future<AssignedWork> loadOrder(String workerId, String orderId) async {
    expect(workerId, 'assigned-worker');
    expect(orderId, initial.id);
    return AssignedWork(
      id: initial.id,
      title: initial.title,
      instructions: initial.instructions,
      starts: initial.starts,
      ends: initial.ends,
      locations: initial.locations,
      checklist: initial.checklist,
      status: status,
      checkedItems: Set.of(checkedItems),
      evidencePaths: List.of(evidencePaths),
      notes: notes,
      locationVerifiedAt: location,
    );
  }

  @override
  Future<void> start(String orderId) async {
    status = AssignedWorkStatus.inProgress;
  }

  @override
  Future<void> checkItem(String orderId, int index, bool checked) async {
    expect(index, 0);
    if (checked) {
      checkedItems.add(index);
    } else {
      checkedItems.remove(index);
    }
  }

  @override
  Future<void> submit(
    String orderId,
    String notes,
    CampusPosition position,
  ) async {
    this.notes = notes;
    status = AssignedWorkStatus.submitted;
  }

  @override
  Future<void> verifyLocation(String orderId, CampusPosition position) async {
    if (position.latitude < 3.2) {
      throw const PostgrestException(
        code: '23514',
        message: 'Your GPS reading is outside the TAR UMT Kuala Lumpur campus.',
      );
    }
    location = position.timestamp;
  }

  @override
  Future<void> attachPhoto(
    String workerId,
    String orderId,
    Uint8List bytes,
  ) async {
    expect(workerId, 'assigned-worker');
    expect(orderId, initial.id);
    expect(bytes, [7, 8, 9]);
    evidencePaths.add('camera-photo.jpg');
  }

  @override
  Future<void> attachVideo(
    String workerId,
    String orderId,
    Uint8List bytes,
  ) async {
    expect(workerId, 'assigned-worker');
    expect(orderId, initial.id);
    expect(bytes, [1, 2, 3]);
    evidencePaths.add('camera-clip.mp4');
  }

  @override
  Future<String> evidenceUrl(String path) =>
      loadPhotoUrl?.call(path) ?? Future.error(UnimplementedError());
}

class _CapturedFile extends Fake implements File {
  _CapturedFile(this.path, this.bytes);

  @override
  final String path;
  final List<int> bytes;
  bool discarded = false;

  @override
  File get absolute => this;

  @override
  Future<Uint8List> readAsBytes() async => Uint8List.fromList(bytes);

  @override
  Future<FileSystemEntity> delete({bool recursive = false}) async {
    discarded = true;
    return this;
  }
}

class _CampusMapBundle extends CachingAssetBundle {
  static const _path = 'assets/tasks/tar-umt-campus.geojson';
  final _source = File(_path).readAsStringSync();

  @override
  Future<ByteData> load(String key) => rootBundle.load(key);

  @override
  Future<String> loadString(String key, {bool cache = true}) => key == _path
      ? Future.value(_source)
      : rootBundle.loadString(key, cache: cache);
}

class _PreviewPlayer extends VideoPlayerPlatform {
  final sources = <DataSource>[];

  @override
  Future<void> init() async {}

  @override
  Future<int> createWithOptions(VideoCreationOptions options) async {
    sources.add(options.dataSource);
    return sources.length;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => Stream.value(
    VideoEvent(
      eventType: VideoEventType.initialized,
      size: const Size(320, 240),
      duration: const Duration(seconds: 5),
    ),
  );

  @override
  Widget buildViewWithOptions(VideoViewOptions options) => const SizedBox();

  @override
  Future<void> setLooping(int playerId, bool looping) async {}

  @override
  Future<void> setVolume(int playerId, double volume) async {}

  @override
  Future<void> play(int playerId) async {}

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}

  @override
  Future<void> pause(int playerId) async {}

  @override
  Future<Duration> getPosition(int playerId) async => Duration.zero;

  @override
  Future<void> dispose(int playerId) async {}
}

void main() {
  testWidgets('Assigned work remains editable until it is submitted', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final actions = TestWorkActions();
    final appearance = ValueNotifier(false);
    final mapBundle = _CampusMapBundle();
    var gpsReads = 0;
    addTearDown(appearance.dispose);
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) =>
            DefaultAssetBundle(bundle: mapBundle, child: child!),
        home: AssignedWorkDetails(
          initial: actions.initial,
          workerId: 'assigned-worker',
          darkAppearance: appearance,
          actions: actions,
          readPosition: () async {
            gpsReads++;
            if (gpsReads == 1) {
              return CampusPosition(
                3.13,
                101.65,
                12,
                DateTime.utc(2026, 11, 17),
              );
            }
            return CampusPosition(
              3.216,
              101.729,
              10,
              DateTime.utc(2026, 11, 17),
            );
          },
        ),
      ),
    );
    final checklist = find.byType(CheckboxListTile);
    final submit = find.widgetWithText(FilledButton, 'Submit for approval');
    final camera = find.widgetWithText(OutlinedButton, 'Take photo');
    expect(tester.widget<CheckboxListTile>(checklist).onChanged, isNull);
    expect(find.text('0/1 completed'), findsOneWidget);
    await reveal(tester, find.text('Start task'));
    await tester.tap(find.text('Start task'));
    await tester.pumpAndSettle();
    expect(find.text('In progress'), findsOneWidget);
    await reveal(tester, checklist);
    await tester.tap(checklist);
    await tester.pumpAndSettle();
    expect(actions.checkedItems, {0});
    expect(find.text('1/1 completed'), findsOneWidget);
    expect(
      tester.widget<Text>(find.text('Clean fixtures')).style?.decoration,
      TextDecoration.none,
    );
    await tester.tap(find.byTooltip('Use dark appearance'));
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.text('Work order'))).brightness,
      Brightness.dark,
    );
    expect(tester.widget<CheckboxListTile>(checklist).value, isTrue);
    await reveal(tester, submit);
    expect(tester.widget<FilledButton>(submit).onPressed, isNull);

    expect(find.text('Upload photo'), findsNothing);
    await reveal(tester, camera);
    expect(tester.widget<OutlinedButton>(camera).onPressed, isNotNull);

    const cameraChannel = MethodChannel('plugins.flutter.io/camera');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var cameraRequests = 0;
    messenger.setMockMethodCallHandler(cameraChannel, (call) async {
      expect(call.method, 'availableCameras');
      cameraRequests++;
      return <Map<String, Object?>>[];
    });
    addTearDown(() => messenger.setMockMethodCallHandler(cameraChannel, null));

    await tester.tap(camera);
    await tester.pumpAndSettle();
    final cameraPage = find.text('Take evidence photo');
    expect(Theme.of(tester.element(cameraPage)).brightness, Brightness.dark);
    expect(find.text('This device has no available camera.'), findsOneWidget);
    await tester.tap(find.text('Retry camera'));
    await tester.pumpAndSettle();
    expect(cameraRequests, 2);
    await tester.tap(find.byTooltip('Use light appearance'));
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(cameraPage)).brightness, Brightness.light);
    final photo = _CapturedFile('/recordings/photo.jpg', [7, 8, 9]);
    Navigator.of(tester.element(cameraPage)).pop<File>(photo);
    await tester.pumpAndSettle();
    expect(actions.evidencePaths, contains('camera-photo.jpg'));
    expect(gpsReads, 0);
    final workOrder = find.text('Work order');
    expect(Theme.of(tester.element(workOrder)).brightness, Brightness.light);

    final photoUrl = Completer<String>();
    var photoRequests = 0;
    actions.loadPhotoUrl = (path) {
      expect(path, 'camera-photo.jpg');
      photoRequests++;
      return photoUrl.future;
    };
    final photoRow = find.text('Photo 1');
    await reveal(tester, photoRow);
    await tester.tap(photoRow);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final evidencePhoto = find.text('Evidence photo');
    expect(
      Theme.of(tester.element(evidencePhoto)).brightness,
      Brightness.light,
    );
    expect(find.bySemanticsLabel('Loading evidence photo'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.widgetWithText(AppBar, 'Evidence photo'),
        matching: find.byTooltip('Use dark appearance'),
      ),
    );
    await tester.pump();
    expect(Theme.of(tester.element(evidencePhoto)).brightness, Brightness.dark);
    expect(photoRequests, 1);
    photoUrl.completeError(StateError('test photo unavailable'));
    await tester.pumpAndSettle();
    expect(find.text('Could not open the photo.'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(workOrder)).brightness, Brightness.dark);

    final video = find.widgetWithText(OutlinedButton, 'Record video');
    await reveal(tester, video);
    expect(tester.widget<OutlinedButton>(video).onPressed, isNotNull);
    final previousPlayer = VideoPlayerPlatform.instance;
    final player = _PreviewPlayer();
    VideoPlayerPlatform.instance = player;
    addTearDown(() => VideoPlayerPlatform.instance = previousPlayer);
    await tester.tap(video);
    await tester.pumpAndSettle();
    final videoCamera = find.text('Record evidence video');
    expect(Theme.of(tester.element(videoCamera)).brightness, Brightness.dark);
    final firstClip = _CapturedFile('/recordings/first.mp4', [4, 5, 6]);
    Navigator.of(tester.element(videoCamera)).pop<File>(firstClip);
    await tester.pumpAndSettle();
    final review = find.text('Review video');
    expect(Theme.of(tester.element(review)).brightness, Brightness.dark);
    expect(player.sources.single.sourceType, DataSourceType.file);
    expect(player.sources.single.uri, Uri.file(firstClip.path).toString());
    expect(actions.evidencePaths, isNot(contains('camera-clip.mp4')));
    await tester.tap(find.byTooltip('Play video'));
    await tester.pump();
    expect(find.byTooltip('Pause video'), findsOneWidget);
    await tester.tap(find.byTooltip('Use light appearance'));
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(review)).brightness, Brightness.light);
    expect(player.sources, hasLength(1));
    await tester.tap(find.text('Retake video'));
    await tester.pumpAndSettle();
    expect(firstClip.discarded, isTrue);
    expect(Theme.of(tester.element(videoCamera)).brightness, Brightness.light);
    expect(actions.evidencePaths, isNot(contains('camera-clip.mp4')));

    final secondClip = _CapturedFile('/recordings/second.mp4', [1, 2, 3]);
    Navigator.of(tester.element(videoCamera)).pop<File>(secondClip);
    await tester.pumpAndSettle();
    expect(player.sources.last.uri, Uri.file(secondClip.path).toString());
    expect(actions.evidencePaths, isNot(contains('camera-clip.mp4')));
    await tester.tap(find.byTooltip('Use dark appearance'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Upload video'));
    await tester.pumpAndSettle();
    expect(actions.evidencePaths, contains('camera-clip.mp4'));
    expect(secondClip.discarded, isTrue);
    expect(gpsReads, 0);
    expect(actions.location, isNull);
    actions.evidencePaths.remove('camera-photo.jpg');
    actions.loadPhotoUrl = (path) {
      expect(path, 'camera-clip.mp4');
      return Future.error(StateError(path));
    };
    await tester.tap(find.byTooltip('Refresh work order'));
    await tester.pumpAndSettle();
    final videoRow = find.text('Video 1');
    await reveal(tester, videoRow);
    await tester.tap(videoRow);
    await tester.pumpAndSettle();
    expect(find.text('Evidence video'), findsOneWidget);
    expect(find.text('Could not open the video.'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    await reveal(tester, submit);
    expect(tester.widget<FilledButton>(submit).onPressed, isNull);
    final verify = find.text('Verify location');
    await reveal(tester, verify);
    await tester.tap(verify);
    await tester.pumpAndSettle();
    expect(gpsReads, 1);
    final map = find.byType(CampusMap);
    expect(tester.widget<CampusMap>(map).position?.latitude, 3.13);
    expect(tester.widget<CampusMap>(map).showVerificationBoundary, isTrue);
    expect(tester.widget<CampusMap>(map).dark, isTrue);
    expect(
      find.descendant(of: map, matching: find.byType(InteractiveViewer)),
      findsOneWidget,
    );
    expect(find.text('Location not verified'), findsOneWidget);
    expect(
      find.text('Your GPS reading is outside the TAR UMT Kuala Lumpur campus.'),
      findsOneWidget,
    );
    await reveal(tester, find.text('Focus on campus'));
    await tester.tap(find.text('Focus on campus'));
    await tester.pumpAndSettle();
    expect(tester.widget<CampusMap>(map).position, isNull);
    await tester.tap(find.text('Show both locations'));
    await tester.pumpAndSettle();
    expect(tester.widget<CampusMap>(map).position?.latitude, 3.13);
    final retry = find.text('Verify again');
    await reveal(tester, retry);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(gpsReads, 2);
    expect(tester.widget<CampusMap>(map).position?.latitude, 3.216);
    expect(find.text('Location verified'), findsOneWidget);
    await reveal(tester, find.text('Done'));
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await reveal(tester, submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.byType(AlertDialog))).brightness,
      Brightness.dark,
    );
    await tester.tap(find.text('Submit'));
    await tester.pumpAndSettle();
    expect(gpsReads, 3);
    expect(find.text('Awaiting approval'), findsOneWidget);
    expect(tester.widget<CheckboxListTile>(checklist).onChanged, isNull);
    expect(find.text('Upload photo'), findsNothing);
  });

  testWidgets(
    'Desktop work order shows the phone-only actions and the app requirement',
    (tester) async {
      final actions = TestWorkActions()..status = AssignedWorkStatus.inProgress;
      final order = await actions.loadOrder(
        'assigned-worker',
        actions.initial.id,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: AssignedWorkDetails(
            initial: order,
            workerId: 'assigned-worker',
            actions: actions,
          ),
        ),
      );

      final verify = find.widgetWithText(OutlinedButton, 'Verify location');
      final camera = find.widgetWithText(OutlinedButton, 'Take photo');
      await reveal(tester, verify);
      expect(tester.widget<OutlinedButton>(verify).onPressed, isNull);
      expect(
        find.text('GPS verification requires the Uni360 Android or iOS app.'),
        findsOneWidget,
      );
      await reveal(tester, camera);
      expect(tester.widget<OutlinedButton>(camera).onPressed, isNull);
      final video = find.widgetWithText(OutlinedButton, 'Record video');
      await reveal(tester, video);
      expect(tester.widget<OutlinedButton>(video).onPressed, isNull);
      expect(
        find.text(
          'Capture photos and videos in the Uni360 Android or iOS app.',
        ),
        findsOneWidget,
      );
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows}),
  );

  testWidgets('Live worker task list requests the signed-in worker and date', (
    tester,
  ) async {
    final accounts = TestAccounts();
    final today = malaysiaToday();
    final tomorrow = DateTime(today.year, today.month, today.day + 1);
    final dates = <DateTime?>[];
    await tester.pumpWidget(
      Uni360App(
        accounts: accounts,
        loadAssignedWork: (workerId, date) async {
          expect(workerId, accounts.profile.id);
          dates.add(date);
          return date == null || date == tomorrow ? [cleaningOn(tomorrow)] : [];
        },
      ),
    );
    await signIn(tester);
    expect(find.text('No assigned tasks'), findsOneWidget);
    expect(find.text('Air-conditioner service'), findsNothing);
    await tester.tap(find.byTooltip('Use dark appearance'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('My tasks'));
    await tester.pumpAndSettle();
    final tasksHeading = find.text('My work orders');
    expect(Theme.of(tester.element(tasksHeading)).brightness, Brightness.dark);
    expect(dates.last, isNull);
    expect(find.text('Approved toilet cleaning'), findsOneWidget);
    await tester.tap(find.byTooltip('Next day'));
    await tester.pumpAndSettle();
    expect(dates.last, tomorrow);
    expect(find.text('Approved toilet cleaning'), findsOneWidget);
    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();
    expect(find.text('No assigned tasks'), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, dateLabel(today)));
    await tester.pumpAndSettle();
    final calendarHeading = find.text('Task calendar');
    expect(calendarHeading, findsOneWidget);
    expect(
      Theme.of(tester.element(calendarHeading)).brightness,
      Brightness.dark,
    );
    if (today.month != tomorrow.month) {
      await tester.tap(find.byTooltip('Next month'));
      await tester.pumpAndSettle();
    }
    final tomorrowLabel = MaterialLocalizations.of(
      tester.element(find.text('Task calendar')),
    ).formatFullDate(tomorrow);
    await tester.tap(find.byTooltip('$tomorrowLabel · Has tasks'));
    await tester.pumpAndSettle();
    expect(dates.last, tomorrow);
    final requestsBeforeAppearanceChange = dates.length;
    await tester.tap(find.byTooltip('Use light appearance'));
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(tasksHeading)).brightness, Brightness.light);
    expect(dates.length, requestsBeforeAppearanceChange);
    expect(
      find.widgetWithText(OutlinedButton, dateLabel(tomorrow)),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Show all dates'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Approved toilet cleaning'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.reply_rounded), findsOneWidget);
    expect(find.text('Clean the assigned washroom.'), findsOneWidget);
    expect(find.text('Clean fixtures'), findsOneWidget);
    final workOrder = find.text('Work order');
    expect(Theme.of(tester.element(workOrder)).brightness, Brightness.light);
    await tester.tap(find.byTooltip('Use dark appearance'));
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(workOrder)).brightness, Brightness.dark);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(tasksHeading)).brightness, Brightness.dark);
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    final progress = find.text('Today’s progress');
    expect(Theme.of(tester.element(progress)).brightness, Brightness.dark);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('An unfinished work order from yesterday is read-only', (
    tester,
  ) async {
    final today = malaysiaToday();
    final actions = TestWorkActions(
      DateTime(today.year, today.month, today.day - 1),
    );
    for (final status in [
      AssignedWorkStatus.assigned,
      AssignedWorkStatus.inProgress,
    ]) {
      actions.status = status;
      await tester.pumpWidget(
        MaterialApp(
          home: AssignedWorkDetails(
            key: ValueKey(status),
            initial: await actions.loadOrder(
              'assigned-worker',
              actions.initial.id,
            ),
            workerId: 'assigned-worker',
            actions: actions,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Overdue'), findsOneWidget);
      expect(find.text('Start task'), findsNothing);
      expect(find.text('Submit for approval'), findsNothing);
      expect(
        tester
            .widget<CheckboxListTile>(find.byType(CheckboxListTile))
            .onChanged,
        isNull,
      );
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final role in [
    AccountRole.superAdministrator,
    AccountRole.administrator,
  ]) {
    testWidgets(
      '${role.label} signs in to their account without worker navigation',
      (tester) async {
        await tester.pumpWidget(
          Uni360App(
            accounts: TestAccounts(role: role),
            loadAssignedWork: noWork,
          ),
        );
        await signIn(tester);
        expect(find.text(role.label), findsWidgets);
        expect(find.byType(NavigationBar), findsNothing);
        await reveal(tester, find.text('Sign out'));
        await tester.tap(find.text('Sign out'));
        await tester.pumpAndSettle();
        expect(find.text('Welcome Back'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
  testWidgets('Wide displays keep every route inside a portrait phone screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      Uni360App(
        accounts: TestAccounts(),
        loadAssignedWork: (_, _) async => [cleaningOn(malaysiaToday())],
      ),
    );
    expect(tester.getSize(find.byType(Scaffold)), const Size(430, 932));
    await tester.tap(find.byTooltip('Use dark appearance'));
    await tester.pumpAndSettle();
    await signIn(tester);
    expect(tester.getSize(find.byType(Scaffold)), const Size(430, 932));
    final progress = find.text('Today’s progress');
    expect(Theme.of(tester.element(progress)).brightness, Brightness.dark);
    await tester.tap(find.byTooltip('Use light appearance'));
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(progress)).brightness, Brightness.light);
    expect(
      tester.getSize(find.byKey(const ValueKey('worker-footer'))).width,
      430,
    );
    await tester.tap(find.text('Approved toilet cleaning'));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(Scaffold)), const Size(430, 932));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  for (final width in [320.0, 390.0, 600.0]) {
    testWidgets('Worker navigation fits a $width logical-pixel screen', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var certificateLoads = 0;
      const documentUrl = 'https://example.com/test-certificate.pdf';
      await tester.pumpWidget(
        Uni360App(
          accounts: TestAccounts(),
          loadAssignedWork: noWork,
          loadWorkerProfile: (_) async => WorkerProfile(
            jobRole: 'Cleaner',
            workload: 0,
            employmentStatus: 'active',
            skills: [
              if (width != 320) const WorkerSkill(name: 'Facility cleaning'),
            ],
            certifications: [
              if (width == 600)
                WorkerCertification(
                  name: 'Workplace safety',
                  number: 'WS-01',
                  loadDocumentUrl: () async {
                    certificateLoads++;
                    return documentUrl;
                  },
                ),
              if (width == 600)
                const WorkerCertification(name: 'First aid', number: 'FA-02'),
            ],
          ),
        ),
      );
      await signIn(tester);
      expect(find.text('Today’s assignments'), findsOneWidget);
      expect(tester.takeException(), isNull);
      final tasksLabel = find.text('My tasks');
      final before = tester.getCenter(tasksLabel).dy;
      await tester.tap(find.text('My tasks'));
      await tester.pumpAndSettle();
      expect(tester.getCenter(tasksLabel).dy, closeTo(before, 0.01));
      expect(find.text('My work orders'), findsOneWidget);
      expect(find.text('No assigned tasks'), findsOneWidget);
      await tester.tap(find.text('Notifications'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.reply_rounded), findsOneWidget);
      expect(find.text('No notifications yet'), findsOneWidget);
      await tester.tap(find.byTooltip('Use dark appearance'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();
      expect(
        Theme.of(tester.element(find.text('My profile'))).brightness,
        Brightness.dark,
      );
      expect(find.text('Personal details'), findsNothing);
      expect(find.text('Job role'), findsOneWidget);
      expect(find.text('Cleaner'), findsOneWidget);
      expect(find.text('Facility cleaning'), findsNothing);
      await tester.tap(find.text('Skills'));
      await tester.pumpAndSettle();
      expect(
        Theme.of(tester.element(find.widgetWithText(AppBar, 'Skills')))
            .brightness,
        Brightness.dark,
      );
      expect(find.byIcon(Icons.reply_rounded), findsOneWidget);
      expect(
        find.text(width == 320 ? 'No skills yet' : 'Facility cleaning'),
        findsOneWidget,
      );
      expect(find.text('Job role'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Certifications'));
      await tester.pumpAndSettle();
      expect(find.text('Facility cleaning'), findsNothing);
      expect(
        find.text(width == 600 ? 'Workplace safety' : 'No certifications yet'),
        findsOneWidget,
      );
      if (width == 600) {
        expect(find.text('Certificate ID · WS-01'), findsOneWidget);
        expect(find.text('Certificate ID · FA-02'), findsOneWidget);
        final documentIcon = find.byTooltip('View certificate document');
        expect(documentIcon, findsOneWidget);
        expect(certificateLoads, 0);
        await tester.tap(documentIcon);
        await tester.pumpAndSettle();
        expect(certificateLoads, 1);
        expect(find.text('Open certificate document'), findsOneWidget);
        expect(
          tester.widget<Link>(find.byType(Link)).uri,
          Uri.parse(documentUrl),
        );
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
  testWidgets('Worker can check in, capture evidence and submit for review', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final accounts = AccountController(TestAccounts());
    await accounts.signIn(TestAccounts.email, TestAccounts.password);
    final controller = PreventiveController(
      MockPreventiveRepository(workerId: accounts.account!.id),
      MockVerificationService(),
      accounts,
    );
    addTearDown(accounts.dispose);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: WorkerShell(controller: controller),
      ),
    );
    await reveal(tester, find.text('Air-conditioner service').first);
    await tester.tap(find.text('Air-conditioner service').first);
    await tester.pumpAndSettle();
    await reveal(tester, find.text('Verify location & check in'));
    await tester.tap(find.text('Verify location & check in'));
    await tester.pumpAndSettle();
    await reveal(tester, find.text('Verify demo location'));
    await tester.tap(find.text('Verify demo location'));
    await tester.pumpAndSettle();
    await reveal(tester, find.text('Simulate matching QR scan'));
    await tester.tap(find.text('Simulate matching QR scan'));
    await tester.pumpAndSettle();
    await reveal(tester, find.text('Check in & start work timer'));
    await tester.tap(find.text('Check in & start work timer'));
    await tester.pumpAndSettle();
    final scrollable = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    scrollable.position.jumpTo(0);
    await tester.pump();
    expect(find.text('In progress'), findsWidgets);
    expect(controller.orders.first.startedAt, isNotNull);
    for (final item in controller.orders.first.checklist) {
      await reveal(tester, find.text(item.label));
      await tester.tap(find.text(item.label));
      await tester.pump();
    }
    await reveal(tester, find.text('Capture evidence'));
    await tester.tap(find.text('Capture evidence'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 2; i++) {
      await reveal(tester, find.text('Capture sample evidence'));
      await tester.tap(find.text('Capture sample evidence'));
      await tester.pumpAndSettle();
    }
    await reveal(tester, find.text('Done · Return to checklist'));
    await tester.tap(find.text('Done · Return to checklist'));
    await tester.pumpAndSettle();
    await reveal(tester, find.byType(TextField));
    await tester.enterText(
      find.byType(TextField),
      'Unit serviced. Readings normal.',
    );
    await reveal(
      tester,
      find.text('I confirm all checklist items were completed correctly.'),
    );
    await tester.tap(
      find.text('I confirm all checklist items were completed correctly.'),
    );
    await tester.pump();
    await reveal(tester, find.text('Submit for review'));
    await tester.tap(find.text('Submit for review'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Submit evidence'));
    await tester.pumpAndSettle();
    tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .jumpTo(0);
    await tester.pump();
    expect(find.text('Under review'), findsOneWidget);
    expect(controller.orders.first.evidence, hasLength(2));
    expect(controller.orders.first.notes, 'Unit serviced. Readings normal.');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

Future<void> signIn(WidgetTester tester) async {
  await tester.enterText(find.byType(TextFormField).first, TestAccounts.email);
  await tester.enterText(
    find.byType(TextFormField).last,
    TestAccounts.password,
  );
  await reveal(tester, find.text('Login'));
  await tester.tap(find.text('Login'));
  await tester.pumpAndSettle();
}
