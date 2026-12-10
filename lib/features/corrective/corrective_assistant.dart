import 'dart:async';

import 'package:flutter/material.dart';

import 'corrective_assistant_avatar.dart';
import 'corrective_repository.dart';
import 'corrective_widgets.dart';

enum CorrectiveHelpTopic {
  report(
    'report',
    'Report a fault',
    Icons.add_task_outlined,
    'Choose the facility or scan its QR code. Start with a common fault, add what you observed, and attach a clear photo or short video. Review the details before sending.',
  ),
  tracking(
    'tracking',
    'Track my report',
    Icons.route_outlined,
    'Open My reports and select your incident. Its progress card shows the current step and who acts next. A resolved case shows the outcome when the reviewer has left one.',
  ),
  updates(
    'updates',
    'Check updates',
    Icons.notifications_outlined,
    'Open Updates for decisions about your reports and assignments. An unread marker appears on the navigation tab when new updates arrive.',
  ),
  assignment(
    'assignment',
    'How work is assigned',
    Icons.assignment_ind_outlined,
    'Uni360 assesses the report and checks for an eligible worker using skills, shifts, and scheduled work. Some reports need an administrator’s review. If no worker qualifies, the case can be escalated.',
  ),
  review(
    'review',
    'Review reports',
    Icons.fact_check_outlined,
    'Check the location, description and evidence. Confirm the category and priority before approving. Request more details or an inspection when the evidence is unclear.',
  ),
  dispatch(
    'dispatch',
    'Assign work',
    Icons.assignment_ind_outlined,
    'Check the recommended workers for approved or escalated cases. Select an eligible worker, retry automatic assignment, or record external assistance.',
  ),
  completion(
    'completion',
    'Check completed work',
    Icons.verified_outlined,
    'Read the worker’s checklist and notes and open the submitted evidence. Resolve the case when the repair is verified, or request rework with a clear reason.',
  );

  const CorrectiveHelpTopic(this.id, this.label, this.icon, this.answer);
  final String id, label, answer;
  final IconData icon;
}

typedef CorrectiveAssistantAction = ({
  CorrectiveHelpTopic? topic,
  String? incidentId,
});
typedef _Reply = ({
  String text,
  CorrectiveHelpTopic? topic,
  String? incidentId,
});

Future<CorrectiveAssistantAction?> showCorrectiveAssistant(
  BuildContext context, {
  required CorrectiveRepository repository,
  required Map<CorrectiveHelpTopic, String?> topics,
  required Future<List<CorrectiveIncident>> Function() loadIncidents,
  String? actorId,
}) => showDialog<CorrectiveAssistantAction>(
  context: context,
  builder: (_) => _CorrectiveAssistant(
    repository: repository,
    topics: topics,
    loadIncidents: loadIncidents,
    actorId: actorId,
  ),
);

class _CorrectiveAssistant extends StatefulWidget {
  const _CorrectiveAssistant({
    required this.repository,
    required this.topics,
    required this.loadIncidents,
    this.actorId,
  });

  final CorrectiveRepository repository;
  final Map<CorrectiveHelpTopic, String?> topics;
  final Future<List<CorrectiveIncident>> Function() loadIncidents;
  final String? actorId;

  @override
  State<_CorrectiveAssistant> createState() => _CorrectiveAssistantState();
}

class _CorrectiveAssistantState extends State<_CorrectiveAssistant> {
  final _question = TextEditingController();
  final _scroll = ScrollController();
  final _messages = <({String? question, _Reply? reply})>[];
  bool _busy = false;
  CorrectiveHelpTopic? _lastTopic;
  int? _lastReference;

  String get _welcome => widget.actorId == null
      ? 'Hi, I’m Uni. I can look up an incident by reference, count open cases, or guide you through the admin queues.'
      : 'Hi, I’m Uni. I can help you report a fault, check your latest report, or find an update.';

  _Reply _reply(
    String text, {
    CorrectiveHelpTopic? topic,
    String? incidentId,
  }) => (text: text, topic: topic, incidentId: incidentId);

  @override
  void dispose() {
    _question.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToReply() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && _scroll.hasClients) {
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    }
  });

  void _choose(CorrectiveHelpTopic topic) {
    if (topic == CorrectiveHelpTopic.tracking && widget.actorId != null) {
      unawaited(_ask('Show my latest report'));
      return;
    }
    setState(() => _messages.add((question: null, reply: _guide(topic))));
    _scrollToReply();
  }

  Future<void> _ask([String? shortcut]) async {
    final text = shortcut ?? _question.text.trim();
    if (_busy || text.isEmpty) return;
    setState(() {
      _busy = true;
      _messages.add((question: text, reply: null));
      _question.clear();
    });
    _scrollToReply();
    final answer = await _answer(text);
    if (!mounted) return;
    setState(() {
      _messages.add((question: null, reply: answer));
      _busy = false;
    });
    _scrollToReply();
  }

  Future<_Reply> _answer(String question) async {
    final text = question.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    final plain = text.replaceAll(RegExp(r'[!?.，。]+'), '').trim();
    if (RegExp(
      r'^(hi|hello|hey|hai|你好|嗨|can you help me|could you help me|help|help me|boleh tolong)( (uni|there))?$',
    ).hasMatch(plain)) {
      return _reply(_welcome);
    }
    if (RegExp(r'^(thank you|thanks|terima kasih|谢谢)( uni)?$')
        .hasMatch(plain)) {
      return _reply(
        'You’re welcome! Ask me if you need anything else in Corrective Maintenance.',
      );
    }
    final referenceText = RegExp(r'\bcm[\s-]*(\d{1,10})\b')
        .firstMatch(text)
        ?.group(1);
    final reference = referenceText == null
        ? null
        : int.tryParse(referenceText);
    final askingHow = RegExp(
      r'^(how (do|can|should) i|bagaimana cara|macam mana nak)\b',
    ).hasMatch(text);
    final counting =
        RegExp(r'\b(how many|number of|berapa banyak)\b').hasMatch(text) &&
        RegExp(r'\b(incidents?|reports?|cases?|assignments?|laporan)\b')
            .hasMatch(text);
    final followUp =
        RegExp(
          r'\b(what next|what happens next|why|when|who|fixed yet|is it done|what about it|outcome|remarks|how long)\b',
        ).hasMatch(text) ||
        plain == 'what’s next' ||
        plain == "what's next";
    final status = RegExp(
      r'\b(where is my|my latest|latest report|status of|status laporan|my report status|semak laporan|has my report|my assignments?|is my report)\b',
    ).hasMatch(text);
    final newCase = RegExp(
      r'\b(my latest|latest report|my assignment|where is my report)\b',
    ).hasMatch(text);
    if (reference != null ||
        counting ||
        (!askingHow &&
            (status ||
                (_lastReference != null && followUp) ||
                (followUp && text.contains('my report'))))) {
      return _caseAnswer(
        text,
        reference ?? (newCase ? null : _lastReference),
        counting: counting && reference == null,
      );
    }
    if (widget.topics.containsKey(CorrectiveHelpTopic.report) &&
        RegExp(r'\b(video|photo|picture|attachment|attach|gambar|lampiran)\b')
            .hasMatch(text)) {
      return _guide(
        CorrectiveHelpTopic.report,
        'Use Add photo or video in the report form. A photo or video can be up to 10 MB. MP4 and MOV videos can be up to 30 seconds.',
      );
    }
    if (widget.topics.containsKey(CorrectiveHelpTopic.tracking) &&
        RegExp(r'\b(edit|withdraw)\b').hasMatch(text) &&
        RegExp(r'\b(report|reports|incident)\b').hasMatch(text)) {
      return _guide(
        CorrectiveHelpTopic.tracking,
        'Open My reports and select the incident. The original reporter can edit or withdraw an eligible pending report there.',
      );
    }
    final matched = _builtInMatch(text);
    if (matched != null) return _guide(matched);
    final previous = _lastTopic;
    if (followUp && previous != null) {
      return _guide(previous, 'Here’s what to do next. ${previous.answer}');
    }
    String? id;
    try {
      id = await widget.repository.helpIntent(
        question,
        widget.topics.keys.map((topic) => topic.id).toList(),
      );
    } on Exception {
      // The app guide remains available if the model is unavailable.
    }
    final topic = widget.topics.keys
        .where((topic) => topic.id == id)
        .firstOrNull;
    return topic == null
        ? _reply(
            'Tell me what you’re trying to do. Try “check CM-0123” or choose a topic above.',
          )
        : _guide(topic);
  }

  _Reply _guide(CorrectiveHelpTopic topic, [String? answer]) {
    _lastTopic = topic;
    _lastReference = null;
    return _reply(answer ?? topic.answer, topic: topic);
  }

  Future<_Reply> _caseAnswer(
    String text,
    int? reference, {
    required bool counting,
  }) async {
    final actor = widget.actorId;
    final assignments = RegExp(r'\b(my assignments?|assigned to me)\b')
        .hasMatch(text);
    List<CorrectiveIncident> visible;
    try {
      visible = await widget.loadIncidents();
    } on Exception {
      return _reply(
        'I couldn’t load the incident list right now. Try again or open the list directly.',
      );
    }
    final relevant = visible
        .where(
          (incident) =>
              actor == null ||
              (assignments
                  ? incident.workerId == actor
                  : incident.reporterId == actor),
        )
        .toList();
    if (counting) {
      final open = relevant
          .where((incident) => !incident.closed && !incident.archived)
          .length;
      final resolved = relevant
          .where((incident) => incident.status == 'resolved')
          .length;
      return _reply(
        '${relevant.length} in total · $open open · $resolved resolved.',
        topic: CorrectiveHelpTopic.tracking,
      );
    }
    final incident = reference == null
        ? (actor == null
              ? null
              : (relevant..sort((a, b) => b.created.compareTo(a.created)))
                    .firstOrNull)
        : visible
              .where(
                (incident) =>
                    incident.data['reference'].toString() == '$reference',
              )
              .firstOrNull;
    if (incident == null) {
      _lastReference = null;
      return _reply(
        reference != null
            ? 'I couldn’t find that reference in your workspace. Check the number and try again.'
            : actor == null
            ? 'Send an incident reference such as CM-0123 so I can look up its status.'
            : 'There are no ${assignments ? 'assignments' : 'reports'} to show yet.',
        topic: CorrectiveHelpTopic.tracking,
      );
    }
    _lastReference = int.tryParse(incident.data['reference'].toString());
    _lastTopic = CorrectiveHelpTopic.tracking;
    final next = correctiveStatusExplanation(incident);
    final wantsTime = RegExp(r'\b(when|deadline|eta|how long|target)\b')
        .hasMatch(text);
    final wantsNote = RegExp(r'\b(why|remarks|note|outcome|reason)\b')
        .hasMatch(text);
    final scheduled = incident.due ?? incident.target;
    String? note;
    if (wantsNote) {
      try {
        final detail = await widget.repository.detail(incident.id);
        const decisions = {
          'Work approved',
          'More information requested',
          'Rework requested',
          'Escalated',
          'Report dismissed',
          'Evidence rejected',
        };
        final entry = detail.events.firstOrNull;
        if (entry != null && decisions.contains(entry['event'])) {
          note = entry['note'] as String?;
        }
      } on Exception {
        // Keep the case summary visible if the detailed history is unavailable.
      }
    }
    return _reply(
      [
        '${incident.reference} · ${incident.title}',
        '${incident.reporterStatusLabel} · ${incident.urgency} priority',
        next,
        if (incident.worker case final worker?) 'Assigned worker: $worker.',
        if (wantsTime && !incident.closed)
          scheduled == null
              ? 'There’s no target time recorded yet.'
              : 'Recorded target: ${correctiveTime(scheduled)}.',
        if (wantsTime && incident.resolved != null)
          'Resolved on ${correctiveTime(incident.resolved!)}.',
        if (wantsNote && note != null && note.trim().isNotEmpty)
          'Latest decision: $note',
      ].join('\n'),
      incidentId: incident.id,
    );
  }

  CorrectiveHelpTopic? _builtInMatch(String question) {
    final text = question.toLowerCase();
    final shortcuts = {
      CorrectiveHelpTopic.tracking:
          r'\b(track|status|progress|outcome|keputusan)\b',
      CorrectiveHelpTopic.updates:
          r'\b(notification|notifications|updates|notifikasi)\b',
      CorrectiveHelpTopic.completion:
          r'\b(rework|verify repair|completion evidence)\b',
      CorrectiveHelpTopic.review:
          r'\b(review reports?|approve report|set priority)\b',
      CorrectiveHelpTopic.dispatch:
          r'\b(assign work|assign a worker|dispatch)\b',
      CorrectiveHelpTopic.assignment:
          r'\b(auto.assign|automatic assignment|escalat\w*)\b',
      CorrectiveHelpTopic.report: r'\b(report a fault|report an incident|water leak|broken light|buat laporan|lapor kerosakan)\b',
    };
    for (final entry in shortcuts.entries) {
      if (widget.topics.containsKey(entry.key) &&
          RegExp(entry.value).hasMatch(text)) {
        return entry.key;
      }
    }
    return null;
  }

  Widget _message(String? question, _Reply? reply) {
    if (question != null) {
      final colors = Theme.of(context).colorScheme;
      return Align(
        alignment: Alignment.centerRight,
        child: Chip(
          label: Text(question, maxLines: 6, overflow: TextOverflow.ellipsis),
          backgroundColor: colors.secondaryContainer,
        ),
      );
    }
    final action = reply?.incidentId != null
        ? 'Open incident'
        : widget.topics[reply?.topic];
    return Semantics(
      liveRegion: true,
      child: CorrectivePanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(reply?.text ?? _welcome),
            if (action != null)
              TextButton(
                onPressed: () => Navigator.pop(context, (
                  topic: reply?.topic,
                  incidentId: reply?.incidentId,
                )),
                child: Text(action),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Dialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
    child: SizedBox(
      width: 540,
      height: 600,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const CorrectiveAssistantAvatar(size: 38),
                const SizedBox(width: 10),
                const Expanded(child: CorrectiveHeading('Ask Uni')),
                const CloseButton(),
              ],
            ),
            Expanded(
              child: ListView(
                controller: _scroll,
                padding: const EdgeInsets.only(bottom: 8),
                children: [
                  if (_messages.isEmpty) ...[
                    _message(null, null),
                    const SizedBox(height: 8),
                  ],
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final topic in widget.topics.keys)
                        ActionChip(
                          avatar: Icon(topic.icon, size: 16),
                          label: Text(topic.label),
                          onPressed: _busy ? null : () => _choose(topic),
                        ),
                    ],
                  ),
                  for (final message in _messages)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: _message(message.question, message.reply),
                    ),
                  if (_busy)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: LinearProgressIndicator(
                        semanticsLabel: 'Finding help',
                      ),
                    ),
                ],
              ),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    controller: _question,
                    maxLength: 240,
                    enabled: !_busy,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _ask(),
                    decoration: const InputDecoration(
                      labelText: 'Ask about using Uni360',
                      counterText: '',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  tooltip: 'Ask with AI',
                  onPressed: _busy ? null : _ask,
                  icon: const Icon(Icons.send_outlined),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Typed questions use OpenRouter. Keep names and incident details out.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    ),
  );
}
