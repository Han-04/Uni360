import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/theme/neomorphic_theme.dart';
import '../corrective/corrective_repository.dart';
import '../corrective/corrective_widgets.dart';
import '../preventive/admin/admin_widgets.dart';

class StaffAttendanceScreen extends StatefulWidget {
  const StaffAttendanceScreen(
    this.client, {
    super.key,
    this.administrator = false,
  });
  final SupabaseClient client;
  final bool administrator;

  @override
  State<StaffAttendanceScreen> createState() => _StaffAttendanceScreenState();
}

class _StaffAttendanceScreenState extends State<StaffAttendanceScreen> {
  late var _data = _load();
  bool _busy = false;
  String? _error;

  Future<(CorrectiveRow, List<CorrectiveRow>)> _load() async {
    final clock = await widget.client.rpc<CorrectiveRow>('staff_clock');
    final scores = await widget.client.rpc<List<dynamic>>('staff_performance');
    return (clock, correctiveRows(scores));
  }

  Future<void> _clock(String action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.client.rpc('staff_clock', params: {'action': action});
      if (mounted) setState(() => _data = _load());
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Attendance could not be saved. Try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => widget.administrator
      ? Scaffold(
          appBar: AppBar(title: const Text('Staff attendance and performance')),
          body: _body(),
        )
      : NeomorphicPage(title: 'Attendance', builder: (_, _) => _body());

  Widget _body() => FutureBuilder(
    future: _data,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      final data = snapshot.data;
      if (data == null) {
        return Padding(
          padding: const EdgeInsets.all(20),
          child: CorrectiveMessage(
            'Attendance could not be loaded.',
            onRetry: () => setState(() => _data = _load()),
          ),
        );
      }
      final (clock, scores) = data;
      final clockIn = DateTime.tryParse(clock['clock_in']?.toString() ?? '');
      final clockOut = DateTime.tryParse(clock['clock_out']?.toString() ?? '');
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          CorrectivePanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const CorrectiveHeading('Today’s attendance'),
                Text(
                  clockIn == null
                      ? 'Waiting for clock-in'
                      : 'Clocked in ${correctiveTime(clockIn)}',
                ),
                if (clockOut != null)
                  Text('Clocked out ${correctiveTime(clockOut)}'),
                if (_error case final error?) CorrectiveMessage(error),
                if (clockOut == null)
                  FilledButton(
                    onPressed: _busy
                        ? null
                        : () => _clock(clockIn == null ? 'in' : 'out'),
                    child: Text(clockIn == null ? 'Clock in' : 'Clock out'),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const CorrectiveHeading('Monthly performance score'),
          const Text(
            '−5 per overdue task or absence. −2 per clock-in up to one hour late or recorded attitude penalty.',
          ),
          const SizedBox(height: 12),
          if (widget.administrator)
            AdminTable(
              const [
                'Staff member',
                'Attendance',
                'Performance Score',
                'Absences',
                'Overdue tasks',
                'Late clock-ins',
                'Attitude penalties',
              ],
              [
                for (final row in scores)
                  [
                    Text('${row['name']}'),
                    Text(row['on_duty'] == true ? 'On duty' : 'Off duty'),
                    Text('${row['score']} / 100'),
                    Text('${row['absences']}'),
                    Text('${row['late']}'),
                    Text('${row['late_clock_ins']}'),
                    Text('${row['attitude_penalties']}'),
                  ],
              ],
              empty: 'No staff records.',
            )
          else
            for (final row in scores)
              CorrectivePanel(child: Text('${row['score']} / 100')),
        ],
      );
    },
  );
}
