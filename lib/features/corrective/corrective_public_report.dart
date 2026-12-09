import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/theme/neomorphic_theme.dart';
import 'corrective_access.dart';
import 'corrective_facility_scanner.dart';
import 'corrective_report_location.dart';
import 'corrective_repository.dart';
import 'corrective_widgets.dart';

class CorrectivePublicReport extends StatefulWidget {
  const CorrectivePublicReport({
    super.key,
    required this.repository,
    this.darkAppearance,
    this.onRegister,
  });

  final CorrectiveRepository repository;
  final ValueNotifier<bool>? darkAppearance;
  final ValueChanged<String>? onRegister;

  @override
  State<CorrectivePublicReport> createState() => _CorrectivePublicReportState();
}

class _CorrectivePublicReportState extends State<CorrectivePublicReport> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _place = TextEditingController();
  late final _id = widget.repository.newId();
  Future<CorrectiveRow?>? _facility;
  String? _facilityId, _guestEmail;
  bool _busy = false, _shareLocation = false;
  String? _error;
  CorrectiveRow? _receipt;

  Future<void> _scan() async {
    final code = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const CorrectiveFacilityScanner()),
    );
    if (!mounted || code == null) return;
    final id = reportingQrFacility(code);
    setState(() {
      _error = id == null ? 'Scan a Uni360 Reporting QR.' : null;
      if (id == null) return;
      _facilityId = id;
      _facility = widget.repository.client.rpc<CorrectiveRow?>(
        'corrective_reporting_qr_location',
        params: {'facility': id},
      );
    });
  }

  Future<String?> _askEmail() async {
    final form = GlobalKey<FormState>();
    var email = _guestEmail ?? '';
    return showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Enter your TAR UMT email'),
        content: Form(
          key: form,
          child: TextFormField(
            initialValue: email,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(
              labelText: 'Email address',
              helperText: 'Use this email to find your report in My Reports.',
              helperMaxLines: 2,
              errorMaxLines: 3,
            ),
            onChanged: (value) => email = value.trim().toLowerCase(),
            validator: (_) => email.isEmpty
                ? 'An email address is needed to track your report.'
                : isCorrectiveCampusEmail(email)
                ? null
                : 'Enter your TAR UMT student or staff email.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(dialog, email);
            },
            child: const Text('Confirm and submit'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _place.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    final email = await _askEmail();
    if (!mounted || email == null) return;
    _guestEmail = email;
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
            'facility_id': _facilityId,
            'email': email,
            'title': _title.text.trim(),
            'description': _description.text.trim(),
            'location_detail': _place.text.trim(),
            'position': ?position,
          },
        },
      );
      if (mounted) setState(() => _receipt = receipt);
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(correctiveGuestEmailKey, email);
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
    builder: (_, _) => FutureBuilder<CorrectiveRow?>(
      future: _facility,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        final facility = snapshot.data;
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if (facility == null) ...[
              CorrectiveMessage(
                _error ??
                    (snapshot.hasError
                        ? 'Could not read the location. Scan the Reporting QR again.'
                        : _facilityId == null
                        ? 'Scan the Reporting QR at the affected block, level, or room.'
                        : 'This Reporting QR no longer points to an active location.'),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _scan,
                icon: const Icon(Icons.qr_code_scanner),
                label: const Text('Scan Reporting QR'),
              ),
            ] else if (_receipt case final receipt?) ...[
              CorrectiveMessage(
                'Report CM-${receipt['reference'].toString().padLeft(4, '0')} received.',
              ),
              if (widget.onRegister != null)
                OutlinedButton(
                  onPressed: () => widget.onRegister!(_guestEmail!),
                  child: const Text('Create an account to track this report'),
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
                    for (final label in const ['Block', 'Level', 'Room'])
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: InputDecorator(
                          decoration: InputDecoration(
                            labelText: label,
                            suffixIcon: const Icon(Icons.lock_outline),
                          ),
                          child: Text(
                            facility[label.toLowerCase()] as String? ??
                                'Not specified by this QR',
                          ),
                        ),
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
