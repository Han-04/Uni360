import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'core/theme/app_theme.dart';
import 'features/preventive/data/assigned_work_repository.dart';
import 'features/preventive/data/campus_position.dart';
import 'features/preventive/presentation/screens/assigned_work_details.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(MaterialApp(home: const _WorkerDemo(), theme: buildAppTheme()));
}

class _WorkerDemo extends StatefulWidget {
  const _WorkerDemo();

  @override
  State<_WorkerDemo> createState() => _WorkerDemoState();
}

class _WorkerDemoState extends State<_WorkerDemo> {
  final appearance = ValueNotifier(false);

  @override
  void dispose() {
    appearance.dispose();
    super.dispose();
  }

  void openTask() {
    final demo = _DemoWorkActions();
    Navigator.of(context)
        .push(
          MaterialPageRoute<void>(
            builder: (_) => AssignedWorkDetails(
              initial: demo.order,
              workerId: 'demo-worker',
              actions: demo,
              darkAppearance: appearance,
              readPosition: () async =>
                  CampusPosition(3.2161, 101.7291, 5, DateTime.now()),
              openFacilityScanner: (context) => showDialog<String>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('Demo facility QR'),
                  content: const Text(
                    'Use a sample QR scan for this test task.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(context, 'demo-facility'),
                      child: const Text('Use demo QR'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        )
        .whenComplete(demo.disposeEvidence);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Uni360 Worker Demo')),
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Practice with a sample task. Campus GPS and QR are simulated. '
              'The demo uses no live worker records.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: openTask,
              child: const Text('Open sample cleaning task'),
            ),
          ],
        ),
      ),
    ),
  );
}

class _DemoWorkActions implements AssignedWorkActions {
  static const _facility = 'TAR UMT KL Campus / Demo restroom';
  final _day = malaysiaToday();
  final _checked = <int>{};
  final _evidence = <AssignedWorkEvidence>[];
  DateTime? _scannedAt, _startedAt, _submittedAt;
  String _notes = '';
  Directory? _directory;
  int _attachmentNumber = 0;

  AssignedWork get order => AssignedWork(
    id: 'demo-cleaning-task',
    title: 'Demo · Toilet Cleaning',
    instructions: 'Complete the checklist and capture evidence for each item.',
    starts: _day.add(const Duration(hours: 8)),
    ends: _day.add(const Duration(hours: 22)),
    locations: const [_facility],
    checklist: const ['Clean the sink', 'Wipe the counter'],
    status: _submittedAt != null
        ? AssignedWorkStatus.submitted
        : _startedAt != null
        ? AssignedWorkStatus.inProgress
        : AssignedWorkStatus.assigned,
    checkedItems: Set.of(_checked),
    evidence: List.of(_evidence),
    notes: _notes,
    startedAt: _startedAt,
    submittedAt: _submittedAt,
  );

  @override
  Future<AssignedWork> loadOrder(String workerId, String orderId) async =>
      order;

  @override
  Future<List<FacilityCheck>> facilityChecks(String orderId) async => [
    (
      path: _facility,
      position: 1,
      sequence: _scannedAt == null ? null : 1,
      scannedAt: _scannedAt,
    ),
  ];

  @override
  Future<List<FacilityCheck>> scanFacility(
    String orderId,
    String code,
    CampusPosition position,
  ) async {
    _scannedAt = DateTime.now();
    return facilityChecks(orderId);
  }

  @override
  Future<void> start(String orderId, CampusPosition position) async {
    _startedAt = position.timestamp;
  }

  @override
  Future<void> checkItem(String orderId, int index, bool checked) async {
    if (checked) {
      _checked.add(index);
    } else {
      _checked.remove(index);
    }
  }

  Future<void> _attach(
    Uint8List bytes,
    int? checklistIndex,
    String? replacesPath,
    String extension,
  ) async {
    final directory = _directory ??= await (await getTemporaryDirectory())
        .createTemp('uni360-demo-');
    final file = File(
      '${directory.path}${Platform.pathSeparator}camera-${++_attachmentNumber}.$extension',
    );
    await file.writeAsBytes(bytes);
    if (replacesPath != null) {
      _evidence.removeWhere((entry) => entry.path == replacesPath);
      await File(replacesPath).delete();
    }
    _evidence.add((path: file.path, checklistIndex: checklistIndex));
  }

  @override
  Future<void> attachPhoto(
    String workerId,
    String orderId,
    Uint8List bytes, {
    required int? checklistIndex,
    String? replacesPath,
  }) => _attach(bytes, checklistIndex, replacesPath, 'jpg');

  @override
  Future<void> attachVideo(
    String workerId,
    String orderId,
    Uint8List bytes, {
    required int? checklistIndex,
    String? replacesPath,
  }) => _attach(bytes, checklistIndex, replacesPath, 'mp4');

  @override
  Future<void> removeEvidence(
    String workerId,
    String orderId,
    String path,
  ) async {
    final checklistIndex = _evidence
        .singleWhere((entry) => entry.path == path)
        .checklistIndex;
    await File(path).delete();
    _evidence.removeWhere((entry) => entry.path == path);
    if (!_evidence.any((entry) => entry.checklistIndex == checklistIndex)) {
      _checked.remove(checklistIndex);
    }
  }

  @override
  Future<void> submit(
    String orderId,
    String notes,
    CampusPosition position,
  ) async {
    _notes = notes;
    _submittedAt = position.timestamp;
  }

  @override
  Future<String> evidenceUrl(String path) async => Uri.file(path).toString();

  Future<void> disposeEvidence() async {
    final directory = _directory;
    if (directory == null) return;
    for (final entry in _evidence) {
      await File(entry.path).delete();
    }
    await directory.delete();
  }
}
