import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uni360/features/preventive/admin/admin_patrol_map.dart';
import 'package:uni360/features/preventive/data/patrol_route.dart';

void main() {
  testWidgets('patrol replay loads the campus map and marks a GPS gap', (
    tester,
  ) async {
    final start = DateTime.utc(2026, 11, 29);
    const duration = Duration(minutes: 1);
    final route = PatrolRoute(start, start.add(duration), [
      PatrolPoint(start, 3.2150, 101.7280, 8),
      PatrolPoint(start.add(const Duration(seconds: 5)), 3.2151, 101.7281, 9),
      PatrolPoint(start.add(duration), 3.2155, 101.7285, 9),
    ]);

    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: AdminPatrolMap(route: route)),
          ),
        ),
      );
      final mapBuilder = tester.widget<FutureBuilder<Object?>>(
        find.byWidgetPredicate((widget) => widget is FutureBuilder<Object?>),
      );
      await mapBuilder.future!.timeout(const Duration(seconds: 10));
    });
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(find.text('3 GPS points'), findsOneWidget);
    expect(find.text('29 Nov 2026 8:01:00 AM'), findsOneWidget);

    final slider = find.byType(Slider);
    await tester.ensureVisible(slider);
    await tester.tapAt(tester.getCenter(slider));
    await tester.pumpAndSettle();
    expect(find.textContaining('08:00:30 · GPS gap'), findsOneWidget);
  });
}
