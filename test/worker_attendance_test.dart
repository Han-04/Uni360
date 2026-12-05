import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uni360/core/theme/neomorphic_theme.dart';
import 'package:uni360/core/utils/formatters.dart';
import 'package:uni360/features/preventive/data/assigned_work_repository.dart';
import 'package:uni360/features/preventive/data/campus_position.dart';
import 'package:uni360/features/workforce/worker_attendance_screen.dart';
import 'package:uni360/features/workforce/worker_attendance_month.dart';
import 'package:uni360/features/workforce/worker_leave_repository.dart';
import 'package:uni360/features/workforce/worker_leave_screen.dart';

class _WorkerAuth extends Fake implements GoTrueClient {
  @override
  User get currentUser => const User(
    id: 'worker',
    appMetadata: {},
    userMetadata: {},
    aud: 'authenticated',
    createdAt: '2026-12-01',
  );
}

class _Response<T> extends Fake implements PostgrestFilterBuilder<T> {
  _Response(this.result);

  final T result;

  @override
  Future<U> then<U>(FutureOr<U> Function(T) onValue, {Function? onError}) =>
      Future.value(result).then(onValue, onError: onError);
}

class _AttendanceClient extends Fake implements SupabaseClient {
  @override
  GoTrueClient get auth => _WorkerAuth();

  final actions = <String>[];
  String? clockIn, clockOut;
  final today = malaysiaToday();

  String dateOf(DateTime date) => date.toIso8601String().split('T').first;

  @override
  PostgrestFilterBuilder<T> rpc<T>(
    String fn, {
    Map<String, dynamic>? params,
    get = false,
  }) {
    final action = params?['action'];
    if (action is String) actions.add(action);
    switch (fn) {
      case 'staff_campus_clock':
        if (params?['latitude'] == 3.13) {
          throw const PostgrestException(
            code: '23514',
            message: 'Your GPS reading is outside TAR UMT.',
          );
        }
        expect(params?['latitude'], 3.2162);
        if (action == 'in') clockIn = '${dateOf(today)}T00:00:00Z';
        if (action == 'out') clockOut = '${dateOf(today)}T09:00:00Z';
      case 'staff_clock':
        expect(action, isNull);
      case 'staff_performance':
        return _Response(
          <dynamic>[
            {'score': 100},
          ] as T,
        );
      case 'staff_attendance_overview':
        final month = DateTime.parse(params!['month_start'] as String);
        final offset =
            (today.year - month.year) * 12 + today.month - month.month;
        return _Response(
          <String, dynamic>{
            'scheduled_days': offset < 3 ? 20 : 0,
            'attended_days': switch (offset) {
              0 => 19,
              1 => 16,
              2 => 15,
              _ => 0,
            },
            'days': [
              if (offset == 0 && clockIn != null)
                <String, dynamic>{
                  'work_day': dateOf(today),
                  'clock_in': clockIn,
                  'clock_out': clockOut,
                  'status': 'present',
                },
              if (offset == 0) ...[
                {'work_day': dateOf(month), 'status': 'absent'},
                {
                  'work_day': dateOf(month.add(const Duration(days: 1))),
                  'status': 'leave',
                },
              ],
            ],
          } as T,
        );
      default:
        fail('Unexpected attendance RPC $fn');
    }
    return _Response(
      <String, dynamic>{'clock_in': clockIn, 'clock_out': clockOut} as T,
    );
  }
}

void main() {
  testWidgets('Attendance appears above leave in the same profile card', (
    tester,
  ) async {
    final client = _AttendanceClient();
    final appearance = ValueNotifier(false);
    addTearDown(appearance.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WorkerLeaveEntry(
            workerId: 'worker',
            repository: WorkerLeaveRepository(client),
            attendance: WorkerAttendanceEntry(
              client: client,
              workerId: 'worker',
              darkAppearance: appearance,
            ),
          ),
        ),
      ),
    );
    final card = find.byType(NeomorphicPanel);
    final attendance = find.descendant(
      of: card,
      matching: find.text('Attendance'),
    );
    final leave = find.descendant(
      of: card,
      matching: find.text('Apply for leave'),
    );
    expect(
      tester.getTopLeft(attendance).dy,
      lessThan(tester.getTopLeft(leave).dy),
    );
    await tester.tap(attendance);
    await tester.pumpAndSettle();
    expect(find.text('Registration'), findsOneWidget);
    expect(find.text('Overall'), findsOneWidget);
  });

  testWidgets(
    'Both attendance actions check GPS automatically and update the monthly record',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final client = _AttendanceClient();
      var locationReads = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: WorkerAttendanceScreen(
            client: client,
            workerId: 'worker',
            readPosition: () async => CampusPosition(
              (++locationReads).isOdd ? 3.13 : 3.2162,
              101.7298,
              12,
              DateTime.now(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final clockIn = find.widgetWithText(FilledButton, 'Clock in');
      final ok = find.widgetWithText(NeomorphicPrimaryButton, 'OK');
      expect(tester.widget<FilledButton>(clockIn).onPressed, isNotNull);
      expect(find.text('Verify location'), findsNothing);
      await tester.tap(clockIn);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(Dialog, 'Could not clock in'), findsOneWidget);
      final cross = find.ancestor(
        of: find.byIcon(Icons.close_rounded),
        matching: find.byType(CircleAvatar),
      );
      expect(
        tester.widget<CircleAvatar>(cross).backgroundColor,
        const Color(0xFFB43132),
      );
      expect(find.text('Your GPS reading is outside TAR UMT.'), findsOneWidget);
      expect(client.clockIn, isNull);
      await tester.tap(ok);
      await tester.pumpAndSettle();
      await tester.tap(clockIn);
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(Dialog, 'Registered successfully'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      expect(find.text('Time · 8:00 AM'), findsOneWidget);
      await tester.tap(ok);
      await tester.pumpAndSettle();
      expect(find.text('Clocked in at 8:00 AM'), findsOneWidget);
      await tester.tap(find.text('Clock out'));
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(Dialog, 'Could not clock out'),
        findsOneWidget,
      );
      expect(
        tester.widget<CircleAvatar>(cross).backgroundColor,
        const Color(0xFFB43132),
      );
      expect(find.text('Your GPS reading is outside TAR UMT.'), findsOneWidget);
      expect(client.clockOut, isNull);
      await tester.tap(ok);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clock out'));
      await tester.pumpAndSettle();
      final clockOutDialog = find.widgetWithText(
        Dialog,
        'Clocked out successfully',
      );
      expect(clockOutDialog, findsOneWidget);
      expect(
        find.descendant(
          of: clockOutDialog,
          matching: find.byIcon(Icons.check_rounded),
        ),
        findsOneWidget,
      );
      expect(find.text('Date · ${dateLabel(client.today)}'), findsOneWidget);
      expect(find.text('Time · 5:00 PM'), findsOneWidget);
      await tester.tap(ok);
      await tester.pumpAndSettle();
      expect(find.text('Clocked out at 5:00 PM'), findsOneWidget);
      expect(client.actions, ['in', 'in', 'out', 'out']);
      expect(locationReads, 4);

      await tester.tap(find.text('Overall'));
      await tester.pumpAndSettle();
      Color? ringColor() => tester
          .widget<CircularProgressIndicator>(
            find.byType(CircularProgressIndicator),
          )
          .color;
      expect(find.text('95%'), findsOneWidget);
      expect(ringColor(), const Color(0xFF23824D));
      await tester.tap(
        find.ancestor(of: find.text('95%'), matching: find.byType(ListTile)),
      );
      await tester.pumpAndSettle();
      expect(find.byType(WorkerAttendanceMonth), findsOneWidget);
      expect(find.text('Status meaning'), findsOneWidget);
      expect(find.text('95%'), findsOneWidget);
      expect(find.text('8:00 AM – 5:00 PM'), findsOneWidget);
      expect(find.text('Present'), findsOneWidget);
      expect(find.text('Absent'), findsOneWidget);
      expect(find.text('Leave'), findsOneWidget);
      expect(find.text('P'), findsNWidgets(2));
      expect(find.text('A'), findsNWidgets(2));
      expect(find.text('L'), findsNWidgets(2));
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Previous month'));
      await tester.pumpAndSettle();
      expect(find.text('80%'), findsOneWidget);
      expect(ringColor(), const Color(0xFF987000));
      await tester.tap(
        find.ancestor(of: find.text('80%'), matching: find.byType(ListTile)),
      );
      await tester.pumpAndSettle();
      expect(find.text('No attendance records this month.'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Previous month'));
      await tester.pumpAndSettle();
      expect(find.text('75%'), findsOneWidget);
      expect(ringColor(), const Color(0xFFB43132));
      await tester.tap(find.byTooltip('Previous month'));
      await tester.pumpAndSettle();
      expect(find.text('No scheduled days counted'), findsOneWidget);
      await tester.tap(find.byTooltip('Next month'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Next month'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Next month'));
      await tester.pumpAndSettle();
      expect(find.text('95%'), findsOneWidget);
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );
}
