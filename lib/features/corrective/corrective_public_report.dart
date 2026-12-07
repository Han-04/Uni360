import 'package:flutter/material.dart';

import '../../core/theme/neomorphic_theme.dart';
import 'corrective_report_location.dart';
import 'corrective_repository.dart';
import 'corrective_widgets.dart';

class CorrectivePublicReport extends StatefulWidget {
  const CorrectivePublicReport({
    super.key,
    required this.repository,
    required this.facility,
    this.darkAppearance,
  });

  final CorrectiveRepository repository;
  final String facility;
  final ValueNotifier<bool>? darkAppearance;

  @override
  State<CorrectivePublicReport> createState() => _CorrectivePublicReportState();
}

class _CorrectivePublicReportState extends State<CorrectivePublicReport> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _place = TextEditingController();
  late final _id = widget.repository.newId();
  late final _facility = widget.repository.client.rpc<String?>(
    'corrective_public_location',
    params: {'facility': widget.facility},
  );
  bool _busy = false, _shareLocation = false;
  String? _error;
  CorrectiveRow? _receipt;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _place.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final position = _shareLocation
          ? await captureCorrectiveReportLocation()
          : null;
      if (!mounted) return;
      final receipt = await widget.repository.client.rpc<CorrectiveRow>(
        'corrective_submit_public_report',
        params: {
          'payload': {
            'id': _id,
            'facility_id': widget.facility,
            'title': _title.text.trim(),
            'description': _description.text.trim(),
            'location_detail': _place.text.trim(),
            'position': ?position,
          },
        },
      );
      if (mounted) setState(() => _receipt = receipt);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = _shareLocation
              ? 'Could not submit. Check location permission or try again without sharing.'
              : 'Could not submit the report. Try again in a minute.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(
    TextEditingController controller,
    String label,
    int min,
    int max, {
    int lines = 1,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      controller: controller,
      enabled: !_busy,
      minLines: lines,
      maxLines: lines + 2,
      maxLength: max,
      decoration: InputDecoration(labelText: label),
      validator: (value) => (value?.trim().length ?? 0) < min
          ? 'Enter at least $min characters.'
          : null,
    ),
  );

  @override
  Widget build(BuildContext context) => NeomorphicPage(
    darkAppearance: widget.darkAppearance,
    title: 'Public incident report',
    builder: (_, _) => FutureBuilder<String?>(
      future: _facility,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        final facility = snapshot.data;
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if (facility == null)
              const CorrectiveMessage('Scan an active Uni360 facility QR code.')
            else if (_receipt case final receipt?) ...[
              CorrectiveMessage(
                'Report CM-${receipt['reference'].toString().padLeft(4, '0')} received.',
              ),
              const SizedBox(height: 12),
              CorrectivePanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('AI-estimated priority: ${receipt['estimate']}'),
                    if (receipt['category'] case final String category)
                      Text('Suggested category: $category'),
                    Text(
                      receipt['linked'] == true
                          ? 'Your report was linked to an open incident.'
                          : 'An administrator will review the report before assignment.',
                    ),
                  ],
                ),
              ),
            ] else
              Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Campus location',
                      ),
                      child: Text(facility),
                    ),
                    const SizedBox(height: 16),
                    _field(_place, 'Exact location within this area', 3, 160),
                    _field(_title, 'Short title', 5, 100),
                    _field(_description, 'What happened?', 10, 2000, lines: 3),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Share my current location with campus operations',
                      ),
                      value: _shareLocation,
                      onChanged: _busy
                          ? null
                          : (value) =>
                                setState(() => _shareLocation = value ?? false),
                    ),
                    if (_error case final error?) CorrectiveMessage(error),
                    FilledButton(
                      onPressed: _busy ? null : _submit,
                      child: Text(
                        _busy ? 'Submitting…' : 'Submit public report',
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    ),
  );
}
