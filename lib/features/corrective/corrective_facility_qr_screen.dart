import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/widgets/facility_qr_painter.dart';
import '../preventive/presentation/widgets/campus_map.dart';
import 'corrective_repository.dart';
import 'corrective_room_qr.dart';
import 'corrective_widgets.dart';

const _campusMapPdfUrl = String.fromEnvironment(
  'UNI360_CAMPUS_MAP_PDF_URL',
  defaultValue: 'https://chatgpt.com/library?file_id=libfile_81f62da507e48191af0eefd8e889fe4f&account_id=personal',
);

Future<void> configureFacilityQr(
  BuildContext context,
  CorrectiveRepository repository, {
  CorrectiveRow? existing,
  ({String id, String label})? facility,
  VoidCallback? onSaved,
}) async {
  final saved = await showDialog<CorrectiveRow>(
    context: context,
    barrierDismissible: false,
    builder: (_) =>
        _SiteDialog(repository, existing: existing, facility: facility),
  );
  if (saved == null || !context.mounted) return;
  onSaved?.call();
  var message = 'Site saved. QR download started.';
  try {
    await _downloadSite(saved);
  } catch (_) {
    message = 'Site saved. Download its QR from the facility list.';
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}

Future<void> _downloadSite(CorrectiveRow site) => downloadFacilityCheckInQr(
  facilityId: site['facility_id'] as String,
  facilityPath: site['label'] as String,
  code: 'uni360:${site['qr_token']}',
);

class CorrectiveFacilityQrScreen extends StatefulWidget {
  const CorrectiveFacilityQrScreen(this.repository, {super.key});

  final CorrectiveRepository repository;

  @override
  State<CorrectiveFacilityQrScreen> createState() =>
      _CorrectiveFacilityQrScreenState();
}

class _CorrectiveFacilityQrScreenState
    extends State<CorrectiveFacilityQrScreen> {
  late Future<List<CorrectiveRow>> _sites = _loadSites();
  String _query = '';
  String _building = '';
  bool _descending = false;
  bool _changing = false;
  bool _includeUnconfigured = false;
  bool _excludeConfigured = false;

  Future<List<CorrectiveRow>> _loadSites() async {
    final (saved, catalog) = await (
      widget.repository.sites(),
      widget.repository.catalog(),
    ).wait;
    final configured = saved.map((row) => row['facility_id']).toSet();
    return [
      ...saved.where((row) => row['active'] != false),
      for (final row in correctiveRows(catalog['facilities']))
        if (row['can_manage'] == true &&
            row['type'] != 'asset' &&
            row['active'] != false &&
            !configured.contains(row['id']))
          {'facility_id': row['id'], 'label': row['label']},
    ];
  }

  void _reload() => setState(() => _sites = _loadSites());

  void _notify(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _download(CorrectiveRow site) async {
    try {
      await _downloadSite(site);
    } catch (_) {
      _notify('Could not download the QR. Try again in the admin browser.');
    }
  }

  Future<void> _edit([CorrectiveRow? existing]) async {
    setState(() => _changing = true);
    try {
      await configureFacilityQr(
        context,
        widget.repository,
        existing: existing?['qr_token'] == null ? null : existing,
        facility: existing != null && existing['qr_token'] == null
            ? (
                id: existing['facility_id'] as String,
                label: existing['label'] as String,
              )
            : null,
        onSaved: _reload,
      );
    } finally {
      if (mounted) setState(() => _changing = false);
    }
  }

  Future<void> _delete(CorrectiveRow site) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Delete facility QR?'),
        content: Text(
          'The printed QR for ${site['label']} will stop working. '
          'Set up a new QR before workers check in here again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Delete QR'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _changing = true);
    try {
      await widget.repository.deleteSite(site['facility_id'] as String);
      if (!mounted) return;
      _reload();
      _notify('Facility QR deleted.');
    } on Exception catch (error) {
      _notify(correctiveError(error));
    } finally {
      if (mounted) setState(() => _changing = false);
    }
  }

  String _block(CorrectiveRow site) =>
      (site['label'] as String).split(' / ').first;

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _sites,
    builder: (context, snapshot) {
      final sites = snapshot.data ?? const <CorrectiveRow>[];
      final blocks = sites.map(_block).toSet().toList()..sort();
      final building = blocks.contains(_building) ? _building : '';
      final visible =
          sites.where((site) {
            final label = (site['label'] as String).toLowerCase();
            final hasQr = site['qr_token'] != null;
            return (hasQr ? !_excludeConfigured : _includeUnconfigured) &&
                (building.isEmpty || _block(site) == building) &&
                (_query.isEmpty || matchesCampusLocation(label, _query));
          }).toList()..sort((a, b) {
            final order = (a['label'] as String).toLowerCase().compareTo(
              (b['label'] as String).toLowerCase(),
            );
            return _descending ? -order : order;
          });
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1150),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Wrap(
                spacing: 16,
                runSpacing: 12,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Facility QR',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const Text(
                        'Saved check-in pins and printable codes. Set up a pin to add a facility.',
                      ),
                    ],
                  ),
                  FilledButton.icon(
                    onPressed: _changing ? null : () => _edit(),
                    icon: const Icon(Icons.add),
                    label: const Text('Set up facility QR'),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 300,
                    child: TextField(
                      decoration: const InputDecoration(
                        labelText: 'Search facilities',
                        prefixIcon: Icon(Icons.search),
                      ),
                      onChanged: (query) =>
                          setState(() => _query = query.trim().toLowerCase()),
                    ),
                  ),
                  DropdownButton<String>(
                    value: building,
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('All buildings'),
                      ),
                      for (final block in blocks)
                        DropdownMenuItem(value: block, child: Text(block)),
                    ],
                    onChanged: (value) => setState(() => _building = value!),
                  ),
                  DropdownButton<bool>(
                    value: _descending,
                    items: const [
                      DropdownMenuItem(
                        value: false,
                        child: Text('Facility A–Z'),
                      ),
                      DropdownMenuItem(
                        value: true,
                        child: Text('Facility Z–A'),
                      ),
                    ],
                    onChanged: (value) => setState(() => _descending = value!),
                  ),
                  FilterChip(
                    label: const Text('Include facilities without a QR'),
                    selected: _includeUnconfigured,
                    onSelected: (value) {
                      setState(() {
                        _includeUnconfigured = value;
                        if (!value) _excludeConfigured = false;
                      });
                    },
                  ),
                  FilterChip(
                    label: const Text('Exclude facilities with a QR'),
                    selected: _excludeConfigured,
                    onSelected: (value) => setState(() {
                      _excludeConfigured = value;
                      if (value) _includeUnconfigured = true;
                    }),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (snapshot.connectionState != ConnectionState.done)
                const LinearProgressIndicator()
              else if (snapshot.hasError)
                CorrectiveMessage(
                  correctiveError(snapshot.error!),
                  onRetry: _reload,
                )
              else if (visible.isEmpty)
                CorrectiveMessage(
                  sites.isEmpty
                      ? 'No facility QRs have been set up yet.'
                      : 'No saved facilities match your search and filter.',
                )
              else
                for (final site in visible)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.qr_code_2),
                      title: Text(site['label'] as String),
                      subtitle: Text(
                        site['qr_token'] == null
                            ? 'Set a pin and radius to create the QR'
                            : site['active'] == false
                            ? 'Inactive facility'
                            : "${site['radius_m']} m check-in radius",
                      ),
                      onTap: _changing ? null : () => _edit(site),
                      trailing: site['qr_token'] == null
                          ? TextButton(
                              onPressed: _changing ? null : () => _edit(site),
                              child: const Text('Set up QR'),
                            )
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: 'Download QR for reprinting',
                                  onPressed: _changing
                                      ? null
                                      : () => _download(site),
                                  icon: const Icon(Icons.download_outlined),
                                ),
                                IconButton(
                                  tooltip: 'Edit facility QR',
                                  onPressed: _changing
                                      ? null
                                      : () => _edit(site),
                                  icon: const Icon(Icons.edit_outlined),
                                ),
                                IconButton(
                                  tooltip: 'Delete facility QR',
                                  onPressed: _changing
                                      ? null
                                      : () => _delete(site),
                                  icon: const Icon(Icons.delete_outline),
                                ),
                              ],
                            ),
                    ),
                  ),
            ],
          ),
        ),
      );
    },
  );
}

class _SiteDialog extends StatefulWidget {
  const _SiteDialog(this.repository, {this.existing, this.facility});
  final CorrectiveRepository repository;
  final CorrectiveRow? existing;
  final ({String id, String label})? facility;

  @override
  State<_SiteDialog> createState() => _SiteDialogState();
}

typedef _CheckInFacility = ({String id, String label, String searchText});

class _SiteDialogState extends State<_SiteDialog> {
  late final Future<List<_CheckInFacility>> _facilities = widget.repository
      .catalog()
      .then(
        (catalog) => [
          for (final row in correctiveRows(catalog['facilities']))
            if (row['can_manage'] == true && row['type'] != 'asset')
              (
                id: row['id'] as String,
                label: row['label'] as String,
                searchText: (row['label'] as String).toLowerCase(),
              ),
        ],
      );
  final _form = GlobalKey<FormState>();
  final _mapPin = TextEditingController();
  final _radius = TextEditingController(text: '60');
  _CheckInFacility? _facility;
  String? _error, _qr, _locationSource;
  ({double latitude, double longitude})? _point;
  bool _busy = false;
  bool _rotate = false;
  bool get _chooseFacility =>
      widget.existing == null && widget.facility == null;

  @override
  void initState() {
    super.initState();
    if (widget.existing case final site?) {
      final label = site['label'] as String;
      _facility = (
        id: site['facility_id'] as String,
        label: label,
        searchText: label.toLowerCase(),
      );
      _setSite(site);
    } else if (widget.facility case final facility?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _select((
            id: facility.id,
            label: facility.label,
            searchText: facility.label.toLowerCase(),
          ));
        }
      });
    }
  }

  @override
  void dispose() {
    _mapPin.dispose();
    _radius.dispose();
    super.dispose();
  }

  Future<void> _select(_CheckInFacility facility) async {
    if (_busy || _facility?.id == facility.id) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _facility = facility;
      _busy = true;
      _error = null;
      _qr = null;
      _rotate = false;
      _mapPin.clear();
      _point = null;
      _locationSource = null;
      _radius.text = '60';
    });
    try {
      final site = await widget.repository.site(facility.id);
      if (mounted && site != null) _setSite(site);
    } on Exception catch (error) {
      if (mounted) setState(() => _error = correctiveError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _setSite(CorrectiveRow site) => setState(() {
    _point = (
      latitude: (site['latitude'] as num).toDouble(),
      longitude: (site['longitude'] as num).toDouble(),
    );
    _mapPin.clear();
    _locationSource = 'Saved check-in location';
    _radius.text = '${site['radius_m']}';
    _qr = 'uni360:${site['qr_token']}';
    _rotate = false;
  });

  Future<void> _useCurrentLocation() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
      if (!mounted) return;
      if (position.isMocked || position.accuracy > 100) {
        throw const FormatException(
          'This location reading is too imprecise. Try outdoors or use a map pin.',
        );
      }
      setState(() {
        _point = (latitude: position.latitude, longitude: position.longitude);
        _mapPin.clear();
        _locationSource =
            'Current location captured (accuracy ±${position.accuracy.round()} m)';
      });
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on Exception {
      if (mounted) {
        setState(
          () => _error = 'Location is unavailable. Allow location access in your browser, or use a map pin.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (_facility == null || !(_form.currentState?.validate() ?? false)) return;
    final facility = _facility!;
    final input = _mapPin.text.trim();
    final point = input.isEmpty ? _point : _parseMapPin(input);
    if (point == null) {
      setState(
        () => _error =
            'Click the map to place a pin or use your current location.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final site = await widget.repository.saveSite(facility.id, {
        'latitude': point.latitude,
        'longitude': point.longitude,
        'radius_m': int.parse(_radius.text),
        'rotate': _rotate,
      });
      if (mounted) {
        Navigator.pop(context, {
          ...site,
          'facility_id': facility.id,
          'label': facility.label,
        });
      }
    } on Exception catch (error) {
      if (mounted) setState(() => _error = correctiveError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _radiusField() => TextFormField(
    controller: _radius,
    enabled: !_busy,
    onChanged: (_) => setState(() {}),
    keyboardType: TextInputType.number,
    decoration: const InputDecoration(
      labelText: 'Allowed check-in distance (metres)',
      helperText: 'How far a worker can be from the pin. Start with 60 m.',
    ),
    validator: (value) {
      final parsed = int.tryParse(value ?? '');
      return parsed != null && parsed >= 15 && parsed <= 500
          ? null
          : 'Enter a distance from 15 to 500 metres.';
    },
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AlertDialog(
      title: const Text('Facility check-in settings'),
      content: SizedBox(
        width: 490,
        child: FutureBuilder(
          future: _chooseFacility ? _facilities : null,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Text(correctiveError(snapshot.error!));
            }
            if (_chooseFacility && !snapshot.hasData) {
              return const LinearProgressIndicator();
            }
            final sites = snapshot.data ?? const <_CheckInFacility>[];
            if (_chooseFacility && sites.isEmpty) {
              return const Text(
                'No active facilities are available for check-in.',
              );
            }
            return SingleChildScrollView(
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_chooseFacility)
                      Autocomplete<_CheckInFacility>(
                        displayStringForOption: (facility) => facility.label,
                        optionsMaxHeight: 240,
                        optionsViewOpenDirection:
                            OptionsViewOpenDirection.mostSpace,
                        optionsBuilder: (input) {
                          final query = input.text.trim().toLowerCase();
                          if (query.isEmpty) return const [];
                          return sites
                              .where(
                                (site) => matchesCampusLocation(
                                  site.searchText,
                                  query,
                                ),
                              )
                              .take(20)
                              .toList();
                        },
                        fieldViewBuilder:
                            (context, controller, focus, submit) => TextField(
                              controller: controller,
                              focusNode: focus,
                              enabled: !_busy,
                              onSubmitted: (_) => submit(),
                              decoration: const InputDecoration(
                                labelText: 'Search for a facility',
                                prefixIcon: Icon(Icons.search),
                                helperText:
                                    'Type a building, floor, or room name.',
                              ),
                            ),
                        onSelected: _select,
                      ),
                    if (_facility case final facility?) ...[
                      correctiveGap(),
                      Text('Selected facility: ${facility.label}'),
                      correctiveGap(8),
                      const Text(
                        'Set the check-in point from the facility or drop a pin on the map.',
                      ),
                      correctiveGap(8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            onPressed: _busy ? null : _useCurrentLocation,
                            icon: const Icon(Icons.my_location),
                            label: const Text('Use current location'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => launchUrl(
                              Uri.parse(_campusMapPdfUrl),
                              webOnlyWindowName: '_blank',
                            ),
                            icon: const Icon(Icons.picture_as_pdf_outlined),
                            label: const Text('Campus map PDF'),
                          ),
                        ],
                      ),
                      if (_locationSource case final source?) ...[
                        correctiveGap(8),
                        Text(source),
                      ],
                      correctiveGap(),
                      CampusPinPicker(
                        key: ValueKey(facility.id),
                        pin: _mapPin.text.trim().isEmpty
                            ? _point
                            : _parseMapPin(_mapPin.text.trim()),
                        radius: double.tryParse(_radius.text)
                            ?.clamp(15, 500)
                            .toDouble(),
                        onPick: _busy
                            ? null
                            : (point) => setState(() {
                                _point = point;
                                _mapPin.clear();
                                _locationSource = 'Map pin selected';
                              }),
                      ),
                      const Text(
                        'Drag to pan, scroll to zoom, then click to place or move the pin.',
                      ),
                      correctiveGap(8),
                      TextFormField(
                        controller: _mapPin,
                        onChanged: (_) => setState(() {}),
                        enabled: !_busy,
                        decoration: const InputDecoration(
                          labelText: 'Paste a map pin',
                          helperText: 'Optional. Enter latitude and longitude for an exact pin.',
                          helperMaxLines: 3,
                        ),
                        validator: (value) {
                          final pin = value?.trim() ?? '';
                          return pin.isEmpty || _parseMapPin(pin) != null
                              ? null
                              : 'Enter a valid latitude and longitude.';
                        },
                      ),
                      correctiveGap(),
                      _radiusField(),
                      Slider(
                        min: 15,
                        max: 500,
                        divisions: 485,
                        value: (int.tryParse(_radius.text) ?? 60)
                            .clamp(15, 500)
                            .toDouble(),
                        semanticFormatterCallback: (value) =>
                            '${value.round()} metres',
                        onChanged: _busy
                            ? null
                            : (value) {
                                setState(
                                  () => _radius.text = '${value.round()}',
                                );
                              },
                      ),
                    ],
                    if (_busy) const LinearProgressIndicator(),
                    if (_error case final error?) ...[
                      correctiveGap(),
                      Text(
                        error,
                        style: const TextStyle(color: correctiveAccent),
                      ),
                    ],
                    if (_qr case final qr?) ...[
                      correctiveGap(),
                      Center(
                        child: CustomPaint(
                          size: const Size.square(192),
                          painter: FacilityQrPainter(qr),
                        ),
                      ),
                      const Text(
                        'Display this QR code at the selected facility.',
                      ),
                      TextButton.icon(
                        onPressed: _busy
                            ? null
                            : () async {
                                final facility = _facility!;
                                try {
                                  await downloadFacilityCheckInQr(
                                    facilityId: facility.id,
                                    facilityPath: facility.label,
                                    code: qr,
                                  );
                                } catch (_) {
                                  if (mounted) {
                                    setState(
                                      () =>
                                          _error = 'Could not download the QR.',
                                    );
                                  }
                                }
                              },
                        icon: const Icon(Icons.download_outlined),
                        label: const Text('Download facility QR'),
                      ),
                      CheckboxListTile(
                        value: _rotate,
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Replace QR code when saving'),
                        subtitle: const Text(
                          'Print or display the new code after replacing the previous one.',
                        ),
                        onChanged: _busy
                            ? null
                            : (value) => setState(() => _rotate = value!),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        FilledButton(
          onPressed: _busy || _facility == null ? null : _save,
          child: const Text('Save site'),
        ),
      ],
    ),
  );
}

({double latitude, double longitude})? _parseMapPin(String text) {
  final match = RegExp(r'^([+-]?\d+(?:\.\d+)?),\s*([+-]?\d+(?:\.\d+)?)$')
      .firstMatch(text);
  if (match == null) return null;
  final latitude = double.parse(match[1]!);
  final longitude = double.parse(match[2]!);
  if (latitude.abs() > 90 || longitude.abs() > 180) return null;
  return (latitude: latitude, longitude: longitude);
}
