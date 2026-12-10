import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show FunctionException, PostgrestException;

import '../../core/theme/app_theme.dart';
import '../../core/theme/neomorphic_theme.dart';
import '../../core/widgets/curved_back_button.dart';
import '../preventive/admin/admin_widgets.dart';
import '../preventive/admin/modern_admin_theme.dart';
import 'corrective_access.dart';
import 'corrective_facility_scanner.dart';
import 'corrective_photo_diagnostics.dart';
import 'corrective_report_location.dart';
import 'corrective_repository.dart';
import 'corrective_voice_stub.dart'
    if (dart.library.js_interop) 'corrective_voice_web.dart';
import 'corrective_voice_recorder.dart' show CorrectiveVoiceButton;
import 'corrective_widgets.dart';

typedef IncidentReportResult = ({String id, bool openDetails});

typedef _ReportMedia = ({
  Uint8List bytes,
  bool video,
  String name,
  CorrectiveRow? diagnostics,
});

enum _FaultStarter {
  leak('Water leak', 'Water is leaking at this location.'),
  lighting('Light fault', 'The light at this location is faulty.'),
  cooling(
    'Air conditioning fault',
    'The air conditioning is not working properly.',
  ),
  furniture('Damaged furniture', 'Furniture at this location is damaged.'),
  cleaning('Cleaning issue', 'This area needs cleaning.');

  const _FaultStarter(this.title, this.description);
  final String title, description;
}

class IncidentReportScreen extends StatefulWidget {
  const IncidentReportScreen(
    this.repository, {
    super.key,
    this.darkAppearance,
    this.pending,
    this.recentLocation,
    this.administrator = false,
    this.onExit,
    this.initialFacility,
    this.fromReportingQr = false,
  }) : onGuestRegister = null,
       _publicLocation = null;

  const IncidentReportScreen.publicReport(
    this.repository, {
    super.key,
    this.darkAppearance,
    required String facilityId,
    required CorrectiveRow location,
    required ValueChanged<String> this.onGuestRegister,
  }) : initialFacility = facilityId,
       _publicLocation = location,
       pending = null,
       recentLocation = null,
       administrator = false,
       onExit = null,
       fromReportingQr = false;
  final CorrectiveRepository repository;
  final ValueNotifier<bool>? darkAppearance;
  final CorrectiveIncident? pending;
  final CorrectiveIncident? recentLocation;
  final bool administrator;
  final ValueChanged<IncidentReportResult?>? onExit;
  final String? initialFacility;
  final bool fromReportingQr;
  final ValueChanged<String>? onGuestRegister;
  final CorrectiveRow? _publicLocation;

  @override
  State<IncidentReportScreen> createState() => _IncidentReportScreenState();
}

class _IncidentReportScreenState extends State<IncidentReportScreen> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.pending?.title);
  late final _location = TextEditingController(
    text: _guest ? _publicLocationLabel : widget.pending?.location,
  );
  late final _description = TextEditingController(
    text: widget.pending?.description,
  );
  late String _id = widget.pending?.id ?? widget.repository.newId();
  late Future<CorrectiveRow> _catalog = _guest
      ? Future.value(const <String, dynamic>{'facilities': []})
      : widget.repository.catalog();
  bool get _guest => widget._publicLocation != null;
  String get _publicLocationLabel => const ['block', 'level', 'room']
      .map((part) => widget._publicLocation?[part])
      .whereType<String>()
      .join(' / ');
  String? _guestEmail, _guestTicket;
  late String? _facility = widget.pending?.facilityId ?? widget.initialFacility;
  late bool _fixedReportingLocation = widget.fromReportingQr;
  CorrectiveVoice? _voice;
  String? _voicePath;
  int _facilitySearchVersion = 0;
  _FaultStarter? _starter;
  String? _suggestedLocation;
  String? _error, _stagedPath, _qr;
  final _media = <_ReportMedia>[];
  final _uploads = <_ReportMedia, String>{};
  bool _busy = false;
  bool _submitted = false;
  bool get _canOpenForm =>
      widget.pending?.canEditReport(widget.repository.actorId) ?? true;
  bool get _nativeCamera =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  void _chooseStarter(_FaultStarter starter) => setState(() {
    final previous = _starter;
    if (_title.text.trim().isEmpty || _title.text == previous?.title) {
      _title.text = starter.title;
    }
    if (_description.text.trim().isEmpty ||
        _description.text == previous?.description) {
      _description.text = starter.description;
    }
    _starter = starter;
  });

  void _useRecentLocation(CorrectiveIncident incident) => setState(() {
    if (_facility != incident.facilityId) _clearSuggestedLocation();
    _facility = incident.facilityId;
    _qr = null;
    _facilitySearchVersion++;
    _suggestLocation(incident.location);
  });

  void _clearSuggestedLocation() {
    if (_location.text == _suggestedLocation) _location.clear();
    _suggestedLocation = null;
  }

  void _suggestLocation(String value) {
    if (_location.text.trim().isNotEmpty || value.trim().length < 3) return;
    _location.text = value;
    _suggestedLocation = value;
  }

  Widget _facilitySearch(List<CorrectiveRow> locations) {
    String label(CorrectiveRow row) => row['label'] as String;
    final selected = locations
        .where((row) => row['id'] == _facility)
        .firstOrNull;
    return Autocomplete<CorrectiveRow>(
      key: ValueKey(_facilitySearchVersion),
      initialValue: TextEditingValue(
        text: selected == null ? '' : label(selected),
      ),
      displayStringForOption: label,
      optionsMaxHeight: 220,
      optionsViewOpenDirection: OptionsViewOpenDirection.mostSpace,
      optionsBuilder: (value) {
        final query = value.text.trim().toLowerCase();
        if (query.isEmpty) return const [];
        return locations
            .where(
              (row) => matchesCampusLocation(
                '${label(row)} ${row['zone'] ?? ''}',
                query,
              ),
            )
            .take(20)
            .toList();
      },
      onSelected: (row) => setState(() {
        final facilityId = row['id'] as String;
        if (_facility != facilityId) {
          _qr = null;
          _clearSuggestedLocation();
        }
        _facility = facilityId;
      }),
      fieldViewBuilder: (context, controller, focus, submit) => TextFormField(
        controller: controller,
        focusNode: focus,
        enabled: !_busy,
        textInputAction: TextInputAction.search,
        onFieldSubmitted: (_) => submit(),
        onChanged: (_) {
          if (_facility != null) {
            setState(() {
              _facility = null;
              _qr = null;
              _clearSuggestedLocation();
            });
          }
        },
        decoration: const InputDecoration(
          labelText: 'Campus location',
          hintText: 'Search for a building, floor or room',
          prefixIcon: Icon(Icons.search),
        ),
        validator: (_) => _facility == null
            ? 'Select a facility from the search results.'
            : null,
      ),
    );
  }

  void _exit(IncidentReportResult? result) {
    if (widget.onExit case final exit?) {
      exit(result);
    } else {
      Navigator.of(context).pop(result);
    }
  }

  Future<void> _chooseEvidence() => showModalBottomSheet<void>(
    context: context,
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (kIsWeb || _nativeCamera)
            _evidenceOption(
              sheet,
              'Take a photo',
              Icons.photo_camera_outlined,
              ImageSource.camera,
            ),
          if (_nativeCamera)
            _evidenceOption(
              sheet,
              'Record a video',
              Icons.videocam_outlined,
              ImageSource.camera,
              video: true,
            ),
          _evidenceOption(
            sheet,
            'Choose a photo',
            Icons.image_outlined,
            ImageSource.gallery,
          ),
          _evidenceOption(
            sheet,
            'Choose a video',
            Icons.video_library_outlined,
            ImageSource.gallery,
            video: true,
          ),
        ],
      ),
    ),
  );

  Widget _evidenceOption(
    BuildContext sheet,
    String label,
    IconData icon,
    ImageSource source, {
    bool video = false,
  }) => ListTile(
    leading: Icon(icon),
    title: Text(label),
    subtitle: video ? const Text('Up to 30 seconds · MP4 or MOV') : null,
    onTap: () {
      Navigator.pop(sheet);
      unawaited(_pickEvidence(source, video: video));
    },
  );

  Future<void> _scan() async {
    final code = await Navigator.of(context).push(
      correctivePage<String>(
        context,
        builder: (_) => const CorrectiveFacilityScanner(showScanWindow: true),
      ),
    );
    if (!mounted || code == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final linkFacility = reportingQrFacility(code);
      final facility =
          linkFacility ?? await widget.repository.lookupFacility(code);
      final locations = correctiveRows((await _catalog)['facilities']);
      if (!locations.any(
        (row) =>
            row['id'] == facility &&
            (widget.administrator || row['type'] != 'asset'),
      )) {
        throw const CorrectiveException(
          'Scan an active building, floor or room QR.',
        );
      }
      if (mounted) {
        setState(() {
          if (_facility != facility) _clearSuggestedLocation();
          _facility = facility;
          _qr = linkFacility == null ? code : null;
          _fixedReportingLocation = linkFacility != null;
          _facilitySearchVersion++;
          if (_location.text.trim().isEmpty) {
            for (final row in locations) {
              if (row['id'] == facility) {
                _suggestLocation((row['label'] as String).split(' / ').last);
                break;
              }
            }
          }
        });
      }
    } on Exception catch (error) {
      if (mounted) setState(() => _error = correctiveError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _recordVoice() async {
    final voice = await recordCorrectiveVoice(context);
    if (!mounted || voice == null) return;
    _discardVoice();
    setState(() => _voice = voice);
  }

  void _discardVoice() {
    if (_voicePath case final path?) {
      unawaited(widget.repository.discardDraft(path));
    }
    _voicePath = null;
    _voice = null;
  }

  Widget _voiceSection() {
    final saved = widget.pending?.voicePath;
    final draft = _voice;
    return CorrectiveDetailSection(
      title: 'Voice message',
      icon: Icons.mic_outlined,
      children: [
        if (draft != null) ...[
          Text(
            saved == null ? 'New recording ready to save.' : 'This recording will replace the saved voice message when you save changes.',
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => previewCorrectiveVoice(context, draft.bytes),
                icon: const Icon(Icons.play_circle_outline),
                label: const Text('Preview recording'),
              ),
              TextButton.icon(
                onPressed: _busy ? null : () => setState(_discardVoice),
                icon: const Icon(Icons.close),
                label: const Text('Discard new recording'),
              ),
            ],
          ),
        ] else if (saved != null) ...[
          const Text('Saved with this report'),
          CorrectiveVoiceMessage(widget.repository, saved),
        ],
        if (correctiveVoiceAvailable)
          CorrectiveVoiceButton(
            onPressed: _busy ? null : _recordVoice,
            replace: draft != null || saved != null,
          ),
      ],
    );
  }

  Future<CorrectiveRow?> _confirmLocationSharing() async {
    final share = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Share your current location?'),
        content: const Text(
          'Do you want to share your current location with the admin? This sends a one-time map pin.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('No, continue'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Yes, share'),
          ),
        ],
      ),
    );
    if (share != true || !mounted) return null;
    try {
      return await captureCorrectiveReportLocation();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('GPS was unavailable. Submitting without a map pin.'),
          ),
        );
      }
      return null;
    }
  }

  @override
  void dispose() {
    if (!_submitted && !_busy) {
      _discardVoice();
      for (final path in _uploads.values) {
        unawaited(widget.repository.discardDraft(path));
      }
    }
    _title.dispose();
    _location.dispose();
    _description.dispose();
    super.dispose();
  }

  void _removeMedia(_ReportMedia media) {
    _media.remove(media);
    if (_uploads.remove(media) case final path?) {
      unawaited(widget.repository.discardDraft(path));
    }
  }

  Future<void> _pickEvidence(ImageSource source, {required bool video}) async {
    final count =
        _media.where((item) => item.video == video).length +
        (widget.pending?.reportAttachments
                .where((path) => correctiveIsVideo(path) == video)
                .length ??
            0);
    if (count >= (video ? 2 : 5)) {
      setState(
        () => _error = video
            ? 'Up to 2 videos per report.'
            : 'Up to 5 photos per report.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final picker = ImagePicker();
      final file = video
          ? await picker.pickVideo(
              source: source,
              maxDuration: const Duration(seconds: 30),
            )
          : await picker.pickImage(
              source: source,
              maxWidth: 1600,
              imageQuality: 82,
            );
      if (file == null) return;
      if (await file.length() > 10 * 1024 * 1024) {
        throw const CorrectiveException(
          'Choose an attachment of 10 MB or smaller.',
        );
      }
      final bytes = await file.readAsBytes();
      final diagnostics = video ? null : await inspectCorrectivePhoto(bytes);
      if (!mounted) return;
      setState(
        () => _media.add((
          bytes: bytes,
          video: video,
          name: file.name,
          diagnostics: diagnostics,
        )),
      );
    } on CorrectiveException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on Exception {
      if (mounted) {
        setState(
          () => _error = 'The attachment could not be opened. Check permissions or choose another file.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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
              helperText: 'This email is to track your report',
              helperMaxLines: 2,
              errorMaxLines: 3,
            ),
            onChanged: (value) => email = value.trim().toLowerCase(),
            validator: (_) => email.isEmpty
                ? 'An email address is needed to track your report.'
                : isCorrectiveCampusEmail(email)
                ? null
                : 'Use @student.tarc.edu.my or @tarc.edu.my.',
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

  String _guestExtension(_ReportMedia media) => switch (media.bytes) {
    [_, _, _, _, 0x66, 0x74, 0x79, 0x70, 0x71, 0x74, 0x20, 0x20, ...]
        when media.video =>
      'mov',
    [_, _, _, _, 0x66, 0x74, 0x79, 0x70, ...] when media.video => 'mp4',
    [0xff, 0xd8, 0xff, ...] when !media.video => 'jpg',
    [0x89, 0x50, 0x4e, 0x47, ...] when !media.video => 'png',
    [0x52, 0x49, 0x46, 0x46, _, _, _, _, 0x57, 0x45, 0x42, 0x50, ...]
        when !media.video =>
      'webp',
    _ => throw const CorrectiveException(
      'Use JPEG, PNG or WebP photos and MP4 or MOV videos.',
    ),
  };

  Future<String> _guestUpload(
    int slot,
    Uint8List bytes,
    String extension,
  ) async {
    try {
      final response = await widget.repository.client.functions.invoke(
        'uni360-reporting',
        body: {
          'id': _id,
          'ticket': _guestTicket,
          'slot': slot,
          'extension': extension,
          'data': base64Encode(bytes),
        },
      );
      return (response.data as CorrectiveRow)['path'] as String;
    } on FunctionException catch (error) {
      final details = error.details;
      throw CorrectiveException(
        details is Map && details['error'] is String
            ? details['error'] as String
            : 'Could not upload the attachment. Try again.',
      );
    }
  }

  Future<void> _submitGuest() async {
    final email = await _askEmail();
    if (!mounted || email == null) return;
    if (_guestTicket != null && _guestEmail != email) {
      _id = widget.repository.newId();
      _guestTicket = null;
    }
    _guestEmail = email;
    final position = await _confirmLocationSharing();
    if (!mounted) return;
    _guestTicket ??= await widget.repository.client.rpc<String>(
      'corrective_begin_guest_upload',
      params: {'report_id': _id, 'facility_id': _facility, 'email': email},
    );
    final paths = <String>[
      for (final (slot, media) in _media.indexed)
        await _guestUpload(slot, media.bytes, _guestExtension(media)),
    ];
    final voice = _voice;
    final voicePath = voice == null
        ? null
        : await _guestUpload(7, voice.bytes, kIsWeb ? 'webm' : 'm4a');
    final receipt = await widget.repository.client.rpc<CorrectiveRow>(
      'corrective_submit_guest_with_evidence',
      params: {
        'ticket': _guestTicket,
        'payload': {
          'id': _id,
          'facility_id': _facility,
          'email': email,
          'title': _title.text.trim(),
          'description': _description.text.trim(),
          'location_detail': _location.text.trim(),
          'position': ?position,
          'attachments': paths,
          'voice_path': ?voicePath,
        },
      },
    );
    _submitted = true;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(correctiveGuestEmailKey, email);
    if (!mounted) return;
    final reference = receipt['reference'].toString().padLeft(4, '0');
    final signup = await showDialog<bool>(
      context: context,
      builder: (dialog) => _ReportDialog(
        title: 'Report received',
        icon: Icons.check_circle_outline,
        content: _ReportReceipt(
          reference: 'CM-$reference',
          details: const ['Awaiting review'],
          nextStep: 'Create an account to track this report.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Done'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Create an account'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    _exit(null);
    if (signup == true) widget.onGuestRegister!(email);
  }

  Future<void> _submit() async {
    if (_guest && _facility == null) {
      setState(() => _error = 'Scan a Reporting QR to set the location first.');
      return;
    }
    if (!_canOpenForm ||
        !_form.currentState!.validate() ||
        _facility == null ||
        _busy) {
      return;
    }
    final savedEvidence = [
      for (final path in widget.pending?.reportAttachments ?? const <String>[])
        if (!correctiveIsVoice(path)) path,
    ];
    if (!widget.administrator && _media.isEmpty && savedEvidence.isEmpty) {
      setState(
        () => _error =
            'Attach a photo or a video of the fault before continuing.',
      );
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final facilities = correctiveRows((await _catalog)['facilities']);
      final facilityName =
          widget.pending?.facility ??
          (_guest ? _publicLocationLabel : null) ??
          facilities.firstWhere((row) => row['id'] == _facility)['label']
              as String;
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => _ReportDialog(
          title: 'Review your report',
          icon: Icons.fact_check_outlined,
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              CorrectiveDetailSection(
                title: 'Location',
                icon: Icons.place_outlined,
                children: [Text(facilityName), Text(_location.text.trim())],
              ),
              CorrectiveDetailSection(
                title: 'Incident details',
                icon: Icons.description_outlined,
                children: [
                  Text(
                    _title.text.trim(),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  Text(_description.text.trim()),
                ],
              ),
              if (_media.isNotEmpty ||
                  (widget.pending?.reportAttachments.isNotEmpty ?? false) ||
                  _voice != null ||
                  widget.pending?.voicePath != null)
                CorrectiveDetailSection(
                  title: 'Attachments',
                  icon: Icons.attach_file,
                  children: [
                    if (widget.pending?.reportAttachments case final saved?
                        when saved.isNotEmpty)
                      Text('Saved photos and videos: ${saved.length}'),
                    for (final media in _media)
                      Text(
                        '${media.video ? 'Video' : 'Photo'} · ${media.name}',
                      ),
                    if (_voice != null || widget.pending?.voicePath != null)
                      Text(
                        _voice == null
                            ? 'Saved voice message'
                            : 'New voice message',
                      ),
                  ],
                ),
              const Text(
                'Uni360 assesses category and priority when you submit.',
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Edit report'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(
                widget.pending == null ? 'Submit report' : 'Save changes',
              ),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      if (_guest) {
        await _submitGuest();
        return;
      }
      final issue = {
        'facility_id': _facility,
        'title': _title.text.trim(),
        'description': _description.text.trim(),
        'location_detail': _location.text.trim(),
      };
      Future<bool> confirmUpdate() async =>
          mounted &&
          await showDialog<bool>(
                context: context,
                builder: (dialog) => AlertDialog(
                  title: const Text('You already reported this incident'),
                  content: const Text(
                    'Do you want to submit it again? Your existing report will be updated and this submission will be saved in its history.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialog, false),
                      child: const Text('Go back'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(dialog, true),
                      child: const Text('Update existing report'),
                    ),
                  ],
                ),
              ) ==
              true;
      var repeat = widget.pending == null
          ? await widget.repository.repeatCandidate(issue)
          : null;
      if (repeat != null && !await confirmUpdate()) return;
      if (!mounted) return;
      final paths = [...?widget.pending?.reportAttachments];
      String? primary;
      CorrectiveRow? diagnostics;
      var best = -1;
      for (final media in _media) {
        final path = _uploads[media] ??= await widget.repository.upload(
          _id,
          media.bytes,
          report: true,
          video: media.video,
        );
        paths.add(path);
        CorrectiveRow? finding;
        try {
          finding = await widget.repository.inspectReportEvidence(path);
        } on Exception {
          if (media.video) rethrow;
        }
        final rank = switch (finding?['priority']) {
          'Critical' => 5,
          'High' => 4,
          'Medium' => 3,
          'Low' => 2,
          _ => media.video ? 0 : 1,
        };
        if (rank > best) {
          best = rank;
          primary = path;
          diagnostics = media.diagnostics;
        }
        if (!mounted) return;
      }
      _stagedPath = primary;
      if (_voice case final voice?) {
        _voicePath ??= await widget.repository.uploadVoice(_id, voice.bytes);
      }
      if (!mounted) return;
      final position = widget.pending == null
          ? await _confirmLocationSharing()
          : null;
      if (!mounted) return;
      final report = {
        ...issue,
        'id': _id,
        'qr': _qr,
        'position': ?position,
        if (_voicePath != null) 'voice_path': _voicePath,
        if (paths.isNotEmpty) 'attachments': paths,
        'photo_diagnostics': ?diagnostics,
      };
      if (widget.pending != null) {
        await widget.repository.reporterAction(_id, 'edit', {
          ...report,
          'photo':
              _stagedPath ??
              (widget.pending!.reportPhoto == null
                  ? savedEvidence.firstOrNull
                  : null),
        });
        _submitted = true;
        if (mounted) _exit((id: _id, openDetails: false));
        return;
      }
      Future<String> save() => widget.repository.report({
        ...report,
        'repeat_of': ?repeat,
      }, photo: _stagedPath);
      String savedId;
      try {
        savedId = await save();
      } on PostgrestException catch (error) {
        if (error.code != 'P0360') rethrow;
        repeat = await widget.repository.repeatCandidate(issue);
        if (repeat == null || !await confirmUpdate() || !mounted) return;
        savedId = await save();
      }
      _submitted = true;
      if (!mounted) return;
      final receipt = widget.repository.reportReceipt(savedId);
      final track = await showDialog<bool>(
        context: context,
        builder: (dialog) => _ReportDialog(
          title: repeat == null ? 'Report received' : 'Report updated',
          icon: Icons.check_circle_outline,
          content: FutureBuilder(
            future: receipt,
            builder: (context, snapshot) {
              final lines = snapshot.data?.split('\n');
              final summary = lines?.first.split(' · ');
              return _ReportReceipt(
                reference: summary?.first,
                details: [
                  if (summary != null) ...summary.skip(1),
                  if (lines != null) ...lines.skip(1),
                ],
                nextStep: 'Open the report to track its progress.',
              );
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Done'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Track report'),
            ),
          ],
        ),
      );
      if (mounted) {
        _exit((id: savedId, openDetails: track == true));
      }
    } on Exception catch (error) {
      if (mounted) {
        final message = correctiveError(error);
        setState(() {
          _error = message;
          if (!_guest &&
              widget.pending == null &&
              const {
                'This campus location is inactive. Select another facility.',
                'Select an existing campus facility.',
              }.contains(message)) {
            _facility = null;
            _facilitySearchVersion++;
            _clearSuggestedLocation();
            _qr = null;
            _catalog = widget.repository.catalog();
            _error = 'This location is no longer available. Select another facility to continue.';
          }
        });
      } else if (_stagedPath case final path?) {
        unawaited(widget.repository.discardDraft(path));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final appearance = widget.darkAppearance;
    if (appearance == null) return _page(null);
    final base = buildWorkerTheme(Theme.of(context));
    return ValueListenableBuilder<bool>(
      valueListenable: appearance,
      builder: (_, dark, _) {
        final palette = NeomorphicPalette(dark);
        final theme = palette.applyTo(base);
        return Theme(
          data: dark
              ? theme.copyWith(
                  scaffoldBackgroundColor: theme.colorScheme.surface,
                  appBarTheme: theme.appBarTheme.copyWith(
                    backgroundColor: theme.colorScheme.surface,
                    foregroundColor: theme.colorScheme.onSurface,
                  ),
                  inputDecorationTheme: theme.inputDecorationTheme.copyWith(
                    fillColor: theme.colorScheme.surfaceContainerHigh,
                  ),
                )
              : theme,
          child: _page(
            NeomorphicAppearanceButton(
              darkAppearance: appearance,
              palette: palette,
            ),
          ),
        );
      },
    );
  }

  Widget _page(Widget? themeSwitch) => Scaffold(
    appBar: AppBar(
      actions: [
        if (themeSwitch != null)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 12),
            child: themeSwitch,
          ),
      ],
      leading: widget.onExit == null
          ? CurvedBackButton.forRoute(context)
          : IconButton(
              icon: CurvedBackButton.icon,
              tooltip: 'Back to incidents',
              onPressed: _busy ? null : () => _exit(null),
            ),
      title: Text(
        _guest
            ? 'Public incident report'
            : widget.pending == null
            ? 'Report an incident'
            : 'Edit pending report',
      ),
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: FutureBuilder(
            future: _canOpenForm ? _catalog : null,
            builder: (context, snapshot) {
              if (!_canOpenForm) {
                return const Padding(
                  padding: EdgeInsets.all(20),
                  child: CorrectiveMessage(
                    'Only the original reporter can edit a report awaiting review.',
                  ),
                );
              }
              if (snapshot.hasError) {
                return Padding(
                  padding: const EdgeInsets.all(20),
                  child: CorrectiveMessage(
                    correctiveError(snapshot.error!),
                    onRetry: () => setState(() {
                      _catalog = widget.repository.catalog();
                    }),
                  ),
                );
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final locations = correctiveRows(snapshot.data!['facilities'])
                  .where(
                    (row) => widget.administrator
                        ? row['can_manage'] == true
                        : row['type'] != 'asset',
                  )
                  .toList();
              final qrLocation = _fixedReportingLocation
                  ? locations.where((row) => row['id'] == _facility).firstOrNull
                  : null;
              if (_fixedReportingLocation && qrLocation == null) {
                return const Padding(
                  padding: EdgeInsets.all(20),
                  child: CorrectiveMessage(
                    'This reporting QR points to an unavailable location.',
                  ),
                );
              }
              return Form(
                key: _form,
                child: ListView(
                  padding: widget.administrator
                      ? modernAdminPagePadding(context)
                      : const EdgeInsets.fromLTRB(20, 8, 20, 28),
                  children: [
                    if (widget.administrator)
                      AdminHeading(
                        widget.pending == null
                            ? 'Report a facility fault'
                            : 'Edit pending report',
                      )
                    else ...[
                      CorrectiveHero(
                        title: widget.pending == null
                            ? 'Report a facility fault'
                            : 'Update your report',
                        subtitle: widget.pending == null
                            ? 'Give campus operations the location and details they need to respond.'
                            : 'Update the details or add evidence while your report awaits review.',
                        icon: widget.pending == null
                            ? Icons.add_alert_outlined
                            : Icons.edit_note_outlined,
                        gradientColors: const [
                          WorkerColors.blue,
                          WorkerColors.deepBlue,
                        ],
                      ),
                      correctiveGap(20),
                    ],
                    if (!_guest && locations.isEmpty && widget.pending == null)
                      const CorrectiveMessage(
                        'No active facilities are available. Ask an administrator to check the campus catalog.',
                      ),
                    if (_guest ||
                        locations.isNotEmpty ||
                        widget.pending != null) ...[
                      if (widget.pending == null) ...[
                        const CorrectiveHeading('Start with a common fault'),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            for (final starter in _FaultStarter.values)
                              ChoiceChip(
                                label: Text(starter.title),
                                selected: _starter == starter,
                                onSelected: _busy
                                    ? null
                                    : (_) => _chooseStarter(starter),
                              ),
                          ],
                        ),
                        correctiveGap(),
                        if (widget.recentLocation case final recent?
                            when !_fixedReportingLocation &&
                                widget.repository.actorId != null &&
                                recent.reporterId ==
                                    widget.repository.actorId &&
                                !recent.withdrawn &&
                                locations.any(
                                  (row) => row['id'] == recent.facilityId,
                                )) ...[
                          OutlinedButton.icon(
                            onPressed: _busy
                                ? null
                                : () => _useRecentLocation(recent),
                            icon: const Icon(Icons.history),
                            label: Text(
                              'Use last location: ${recent.facility}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          correctiveGap(),
                        ],
                      ],
                      if (!_guest &&
                          (kIsWeb || _nativeCamera) &&
                          widget.pending == null &&
                          !widget.fromReportingQr) ...[
                        FilledButton.tonalIcon(
                          onPressed: _busy ? null : _scan,
                          icon: const Icon(Icons.qr_code_scanner),
                          label: Text(
                            _qr != null || _fixedReportingLocation
                                ? 'Scan another facility QR'
                                : 'Scan facility QR',
                          ),
                        ),
                        if (_qr != null)
                          const Text(
                            'Location matched to a registered Uni360 QR.',
                          ),
                        correctiveGap(),
                      ],
                      if (widget.pending case final report?)
                        Text(report.facility)
                      else if (qrLocation != null)
                        InputDecorator(
                          decoration: const InputDecoration(
                            labelText: 'Campus location',
                          ),
                          child: Text(qrLocation['label'] as String),
                        )
                      else if (_guest)
                        for (final label in const ['Block', 'Level', 'Room'])
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: InputDecorator(
                              decoration: InputDecoration(
                                labelText: label,
                                suffixIcon: const Icon(Icons.lock_outline),
                              ),
                              child: Text(
                                widget._publicLocation?[label.toLowerCase()]
                                        as String? ??
                                    'Not specified by QR',
                              ),
                            ),
                          )
                      else
                        _facilitySearch(locations),
                      correctiveGap(),
                      TextFormField(
                        controller: _location,
                        enabled: !_busy,
                        maxLength: 160,
                        decoration: const InputDecoration(
                          labelText: 'Exact location',
                          hintText: 'Example: beside the main entrance',
                        ),
                        validator: (value) => (value?.trim().length ?? 0) < 3
                            ? 'Enter a more precise location.'
                            : null,
                      ),
                      TextFormField(
                        controller: _title,
                        enabled: !_busy,
                        maxLength: 100,
                        decoration: const InputDecoration(
                          labelText: 'Short title',
                          hintText: 'Example: Burst pipe in washroom',
                        ),
                        validator: (value) => (value?.trim().length ?? 0) < 5
                            ? 'Enter a title of at least five characters.'
                            : null,
                      ),
                      TextFormField(
                        controller: _description,
                        enabled: !_busy,
                        maxLength: 2000,
                        minLines: 3,
                        maxLines: 6,
                        decoration: const InputDecoration(
                          labelText: 'What happened?',
                          alignLabelWithHint: true,
                        ),
                        validator: (value) => (value?.trim().length ?? 0) < 10
                            ? 'Describe the fault in at least ten characters.'
                            : null,
                      ),
                      if (correctiveVoiceAvailable ||
                          widget.pending?.voicePath != null) ...[
                        correctiveGap(14),
                        _voiceSection(),
                      ],
                      correctiveGap(16),
                      if (widget.pending?.reportAttachments.isNotEmpty ==
                          true) ...[
                        const CorrectiveHeading('Saved attachments'),
                        correctiveGap(8),
                        CorrectiveEvidenceGallery(
                          repository: widget.repository,
                          paths: widget.pending!.reportAttachments,
                        ),
                      ],
                      if (_media.isNotEmpty) ...[
                        correctiveGap(),
                        const CorrectiveHeading('New attachments'),
                        correctiveGap(8),
                        Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            for (final media in _media)
                              SizedBox(
                                width: 140,
                                child: Card.outlined(
                                  margin: EdgeInsets.zero,
                                  clipBehavior: Clip.antiAlias,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      SizedBox(
                                        height: 92,
                                        child: media.video
                                            ? const Icon(
                                                Icons.videocam_outlined,
                                                size: 30,
                                              )
                                            : Image.memory(
                                                media.bytes,
                                                fit: BoxFit.cover,
                                              ),
                                      ),
                                      ListTile(
                                        dense: true,
                                        title: Text(
                                          media.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        trailing: IconButton(
                                          tooltip: 'Remove attachment',
                                          icon: const Icon(Icons.close),
                                          onPressed: _busy
                                              ? null
                                              : () => setState(
                                                  () => _removeMedia(media),
                                                ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                        correctiveGap(12),
                      ],
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _chooseEvidence,
                        icon: const Icon(Icons.photo_camera_outlined),
                        label: const Text('Add photo or video'),
                      ),
                      correctiveGap(8),
                      const Text(
                        'Up to 5 photos and 2 videos, 10 MB each. MP4 or MOV videos can be up to 30 seconds.',
                      ),
                      if (_error case final error?) ...[
                        correctiveGap(),
                        CorrectiveMessage(error),
                      ],
                      correctiveGap(20),
                      FilledButton.icon(
                        onPressed: _busy ? null : _submit,
                        icon: const Icon(Icons.send_outlined),
                        label: Text(
                          _busy
                              ? 'Please wait'
                              : widget.pending == null
                              ? 'Review and submit'
                              : 'Review changes',
                        ),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ),
    ),
  );
}

class _ReportDialog extends StatelessWidget {
  const _ReportDialog({
    required this.title,
    required this.icon,
    required this.content,
    required this.actions,
  });

  final String title;
  final IconData icon;
  final Widget content;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AlertDialog(
      icon: Icon(icon, color: colors.primary, size: 32),
      title: Text(title),
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: content,
      ),
      actionsOverflowButtonSpacing: 8,
      actions: actions,
    );
  }
}

class _ReportReceipt extends StatelessWidget {
  const _ReportReceipt({
    required this.reference,
    required this.details,
    required this.nextStep,
  });

  final String? reference;
  final List<String> details;
  final String nextStep;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 12,
    children: [
      if (reference != null)
        CorrectiveDetailSection(
          title: 'Report reference',
          icon: Icons.confirmation_number_outlined,
          children: [
            CorrectiveBadge(reference!),
            for (final detail in details) Text(detail),
          ],
        )
      else
        const Text('Your report has been saved.'),
      Text(nextStep),
    ],
  );
}
