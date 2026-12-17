import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter/foundation.dart';

import 'campus_pdf_stub.dart'
    if (dart.library.js_interop) 'campus_pdf_web.dart';

import '../../core/widgets/facility_qr_painter.dart';
import '../preventive/admin/admin_location_picker.dart' show ModernAdminPalette;
import '../preventive/presentation/widgets/campus_map.dart';
import 'corrective_repository.dart';
import 'corrective_room_qr.dart';
import 'corrective_widgets.dart';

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
  static const _pageSize = 30;
  final _searchController = TextEditingController();
  final _scrollController = ScrollController();
  late Future<List<CorrectiveRow>> _sites = _loadSites();
  String _query = '';
  String _building = '';
  bool _descending = false;
  bool _changing = false;
  int _page = 0;

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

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
      builder: (dialog) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Container(
            decoration: BoxDecoration(
              color: ModernAdminPalette.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: ModernAdminPalette.border),
              boxShadow: ModernAdminPalette.cardShadow,
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 22, 24, 18),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: ModernAdminPalette.roseSoft,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: ModernAdminPalette.roseBorder,
                          ),
                        ),
                        child: const Icon(
                          Icons.delete_outline_rounded,
                          color: ModernAdminPalette.rose,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Delete facility QR?',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.3,
                                color: ModernAdminPalette.ink,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'The printed QR for ${site['label']} will stop working. '
                              'Set up a new QR before workers check in here again.',
                              style: const TextStyle(
                                fontSize: 13.5,
                                height: 1.45,
                                color: ModernAdminPalette.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: ModernAdminPalette.border),
                Container(
                  color: ModernAdminPalette.canvas,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 14,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: ModernAdminPalette.inkSecondary,
                          backgroundColor: ModernAdminPalette.surface,
                          side: const BorderSide(
                            color: ModernAdminPalette.border,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: () => Navigator.pop(dialog, false),
                        child: const Text(
                          'Cancel',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      const SizedBox(width: 10),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: ModernAdminPalette.rose,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 12,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: () => Navigator.pop(dialog, true),
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          size: 17,
                        ),
                        label: const Text(
                          'Delete QR',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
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

  Widget _dropdownContainer({required Widget child}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12),
    decoration: BoxDecoration(
      color: ModernAdminPalette.canvas,
      borderRadius: BorderRadius.circular(11),
      border: Border.all(color: ModernAdminPalette.border),
    ),
    child: DropdownButtonHideUnderline(child: child),
  );

  void _goToPage(int target) {
    setState(() => _page = target);
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
  }

  Widget _buildSiteRow(CorrectiveRow site) {
    final hasQr = site['qr_token'] != null;
    final inactive = site['active'] == false;
    return InkWell(
      onTap: _changing ? null : () => _edit(site),
      hoverColor: ModernAdminPalette.canvas,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: hasQr
                    ? ModernAdminPalette.indigoSoft
                    : ModernAdminPalette.subtle,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: hasQr
                      ? ModernAdminPalette.indigoBorder
                      : ModernAdminPalette.border,
                ),
              ),
              child: Icon(
                Icons.qr_code_2_rounded,
                size: 20,
                color: hasQr
                    ? ModernAdminPalette.indigo
                    : ModernAdminPalette.inkFaint,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              flex: 4,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    site['label'] as String,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: ModernAdminPalette.ink,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    hasQr
                        ? (inactive
                              ? 'Inactive facility'
                              : '${site['radius_m']} m check-in radius')
                        : 'Set a pin and radius to create the QR',
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: ModernAdminPalette.inkMuted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: !hasQr
                    ? ModernAdminPalette.amberSoft
                    : (inactive
                          ? ModernAdminPalette.subtle
                          : ModernAdminPalette.emeraldSoft),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: !hasQr
                      ? ModernAdminPalette.amberBorder
                      : (inactive
                            ? ModernAdminPalette.border
                            : ModernAdminPalette.emeraldBorder),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.circle,
                    size: 7,
                    color: !hasQr
                        ? ModernAdminPalette.amber
                        : (inactive
                              ? ModernAdminPalette.inkMuted
                              : ModernAdminPalette.emerald),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    !hasQr
                        ? 'No QR'
                        : (inactive ? 'Inactive' : '${site['radius_m']} m'),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: !hasQr
                          ? ModernAdminPalette.amberDark
                          : (inactive
                                ? ModernAdminPalette.inkSecondary
                                : ModernAdminPalette.emeraldDark),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            if (!hasQr)
              FilledButton.tonalIcon(
                style: FilledButton.styleFrom(
                  backgroundColor: ModernAdminPalette.indigoSoft,
                  foregroundColor: ModernAdminPalette.indigoDark,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: _changing ? null : () => _edit(site),
                icon: const Icon(Icons.qr_code_2_rounded, size: 17),
                label: const Text(
                  'Set up QR',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      backgroundColor: ModernAdminPalette.indigoSoft,
                      foregroundColor: ModernAdminPalette.indigoDark,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 10,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: _changing ? null : () => _download(site),
                    icon: const Icon(Icons.download_rounded, size: 16),
                    label: const Text(
                      'Download',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: ModernAdminPalette.inkSecondary,
                      backgroundColor: ModernAdminPalette.surface,
                      side: const BorderSide(color: ModernAdminPalette.border),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 10,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: _changing ? null : () => _edit(site),
                    icon: const Icon(
                      Icons.edit_outlined,
                      size: 16,
                      color: ModernAdminPalette.indigo,
                    ),
                    label: const Text(
                      'Edit',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: ModernAdminPalette.roseDark,
                      backgroundColor: ModernAdminPalette.roseSoft,
                      side: const BorderSide(
                        color: ModernAdminPalette.roseBorder,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 10,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: _changing ? null : () => _delete(site),
                    icon: const Icon(Icons.delete_outline_rounded, size: 16),
                    label: const Text(
                      'Delete',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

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
            return (building.isEmpty || _block(site) == building) &&
                (_query.isEmpty || matchesCampusLocation(label, _query));
          }).toList()..sort((a, b) {
            final order = (a['label'] as String).toLowerCase().compareTo(
              (b['label'] as String).toLowerCase(),
            );
            return _descending ? -order : order;
          });
      final totalPages = visible.isEmpty
          ? 1
          : ((visible.length - 1) ~/ _pageSize) + 1;
      final currentPage = _page.clamp(0, totalPages - 1);
      final startIndex = currentPage * _pageSize;
      final endIndex = (startIndex + _pageSize).clamp(0, visible.length);
      final pageRows = visible.sublist(startIndex, endIndex);
      return Container(
        color: ModernAdminPalette.canvas,
        child: ListView(
          controller: _scrollController,
          padding: const EdgeInsets.fromLTRB(28, 24, 28, 36),
          children: [
            // Hero Header
            SizedBox(
              width: double.infinity,
              child: Wrap(
                spacing: 16,
                runSpacing: 14,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: ModernAdminPalette.indigoSoft,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: ModernAdminPalette.indigoBorder,
                          ),
                        ),
                        child: const Icon(
                          Icons.qr_code_2_rounded,
                          color: ModernAdminPalette.indigo,
                          size: 25,
                        ),
                      ),
                      const SizedBox(width: 14),
                      const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Facility QR',
                            style: TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.6,
                              color: ModernAdminPalette.ink,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Saved check-in pins and printable codes. Set up a pin to add a facility.',
                            style: TextStyle(
                              fontSize: 14,
                              color: ModernAdminPalette.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      FilledButton.tonalIcon(
                        style: FilledButton.styleFrom(
                          backgroundColor: ModernAdminPalette.indigoSoft,
                          foregroundColor: ModernAdminPalette.indigoDark,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 14,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: _changing ? null : _reload,
                        icon: const Icon(Icons.refresh_rounded, size: 19),
                        label: const Text(
                          'Refresh',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                      ),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: ModernAdminPalette.indigo,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 15,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: _changing ? null : () => _edit(),
                        icon: const Icon(Icons.add_rounded, size: 19),
                        label: const Text(
                          'Set up facility QR',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),

            // Main Elevated Directory Card
            Container(
              decoration: BoxDecoration(
                color: ModernAdminPalette.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: ModernAdminPalette.border),
                boxShadow: ModernAdminPalette.cardShadow,
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Filter & Search Toolbar
                  Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 12,
                          runSpacing: 10,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            ConstrainedBox(
                              constraints: const BoxConstraints(
                                minWidth: 240,
                                maxWidth: 340,
                              ),
                              child: TextField(
                                controller: _searchController,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  color: ModernAdminPalette.ink,
                                ),
                                decoration: InputDecoration(
                                  hintText: 'Search facilities…',
                                  hintStyle: const TextStyle(
                                    color: ModernAdminPalette.inkFaint,
                                    fontSize: 13.5,
                                  ),
                                  prefixIcon: const Icon(
                                    Icons.search_rounded,
                                    size: 19,
                                    color: ModernAdminPalette.inkMuted,
                                  ),
                                  suffixIcon: _searchController.text.isNotEmpty
                                      ? IconButton(
                                          tooltip: 'Clear search',
                                          onPressed: () {
                                            _searchController.clear();
                                            setState(() {
                                              _query = '';
                                              _page = 0;
                                            });
                                          },
                                          icon: const Icon(
                                            Icons.close_rounded,
                                            size: 17,
                                            color: ModernAdminPalette.inkMuted,
                                          ),
                                        )
                                      : null,
                                  filled: true,
                                  fillColor: ModernAdminPalette.canvas,
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 11,
                                  ),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(11),
                                    borderSide: const BorderSide(
                                      color: ModernAdminPalette.border,
                                    ),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(11),
                                    borderSide: const BorderSide(
                                      color: ModernAdminPalette.border,
                                    ),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(11),
                                    borderSide: const BorderSide(
                                      color: ModernAdminPalette.indigo,
                                      width: 1.5,
                                    ),
                                  ),
                                ),
                                onChanged: (query) => setState(() {
                                  _query = query.trim().toLowerCase();
                                  _page = 0;
                                }),
                              ),
                            ),
                            _dropdownContainer(
                              child: DropdownButton<String>(
                                value: building,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: ModernAdminPalette.inkSecondary,
                                ),
                                icon: const Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  size: 20,
                                  color: ModernAdminPalette.inkMuted,
                                ),
                                items: [
                                  const DropdownMenuItem(
                                    value: '',
                                    child: Text('All buildings'),
                                  ),
                                  for (final block in blocks)
                                    DropdownMenuItem(
                                      value: block,
                                      child: Text(block),
                                    ),
                                ],
                                onChanged: (value) => setState(() {
                                  _building = value!;
                                  _page = 0;
                                }),
                              ),
                            ),
                            _dropdownContainer(
                              child: DropdownButton<bool>(
                                value: _descending,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: ModernAdminPalette.inkSecondary,
                                ),
                                icon: const Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  size: 20,
                                  color: ModernAdminPalette.inkMuted,
                                ),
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
                                onChanged: (value) => setState(() {
                                  _descending = value!;
                                  _page = 0;
                                }),
                              ),
                            ),
                            if (snapshot.connectionState ==
                                    ConnectionState.done &&
                                !snapshot.hasError)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 11,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: ModernAdminPalette.subtle,
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: ModernAdminPalette.border,
                                  ),
                                ),
                                child: Text(
                                  '${visible.length} ${visible.length == 1 ? 'facility' : 'facilities'}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: ModernAdminPalette.inkSecondary,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: ModernAdminPalette.border),

                  if (snapshot.connectionState != ConnectionState.done)
                    const LinearProgressIndicator(
                      color: ModernAdminPalette.indigo,
                      backgroundColor: ModernAdminPalette.indigoSoft,
                    )
                  else if (snapshot.hasError)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: CorrectiveMessage(
                        correctiveError(snapshot.error!),
                        onRetry: _reload,
                      ),
                    )
                  else if (visible.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 52,
                      ),
                      child: Center(
                        child: Column(
                          children: [
                            Container(
                              width: 56,
                              height: 56,
                              decoration: BoxDecoration(
                                color: ModernAdminPalette.subtle,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: const Icon(
                                Icons.qr_code_2_rounded,
                                size: 28,
                                color: ModernAdminPalette.inkFaint,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              sites.isEmpty
                                  ? 'No facility QRs set up yet'
                                  : 'No matching facilities',
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: ModernAdminPalette.ink,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              sites.isEmpty
                                  ? 'Click "Set up facility QR" above to configure your first check-in pin.'
                                  : 'Try adjusting your search or building filter.',
                              style: const TextStyle(
                                fontSize: 13,
                                color: ModernAdminPalette.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else ...[
                    Container(
                      color: ModernAdminPalette.canvas,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 11,
                      ),
                      child: const Row(
                        children: [
                          Expanded(
                            child: Text(
                              'FACILITY',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.7,
                                color: ModernAdminPalette.inkMuted,
                              ),
                            ),
                          ),
                          Text(
                            'STATUS & ACTIONS',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.7,
                              color: ModernAdminPalette.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1, color: ModernAdminPalette.border),
                    for (var i = 0; i < pageRows.length; i++) ...[
                      if (i > 0)
                        const Divider(
                          height: 1,
                          color: ModernAdminPalette.subtle,
                        ),
                      _buildSiteRow(pageRows[i]),
                    ],
                    if (totalPages > 1) ...[
                      const Divider(
                        height: 1,
                        color: ModernAdminPalette.border,
                      ),
                      Container(
                        color: ModernAdminPalette.canvas,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 12,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Wrap(
                              spacing: 10,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: ModernAdminPalette.surface,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: ModernAdminPalette.border,
                                    ),
                                  ),
                                  child: Text(
                                    'Page ${currentPage + 1} of $totalPages',
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: ModernAdminPalette.inkSecondary,
                                    ),
                                  ),
                                ),
                                Text(
                                  'Showing ${startIndex + 1}–$endIndex of ${visible.length}',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: ModernAdminPalette.inkMuted,
                                  ),
                                ),
                              ],
                            ),
                            Row(
                              children: [
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor:
                                        ModernAdminPalette.inkSecondary,
                                    backgroundColor: ModernAdminPalette.surface,
                                    side: const BorderSide(
                                      color: ModernAdminPalette.border,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 10,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(9),
                                    ),
                                  ),
                                  onPressed: currentPage > 0
                                      ? () => _goToPage(currentPage - 1)
                                      : null,
                                  icon: const Icon(
                                    Icons.chevron_left_rounded,
                                    size: 18,
                                  ),
                                  label: const Text(
                                    'Previous',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor:
                                        ModernAdminPalette.inkSecondary,
                                    backgroundColor: ModernAdminPalette.surface,
                                    side: const BorderSide(
                                      color: ModernAdminPalette.border,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 10,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(9),
                                    ),
                                  ),
                                  iconAlignment: IconAlignment.end,
                                  onPressed: currentPage + 1 < totalPages
                                      ? () => _goToPage(currentPage + 1)
                                      : null,
                                  icon: const Icon(
                                    Icons.chevron_right_rounded,
                                    size: 18,
                                  ),
                                  label: const Text(
                                    'Next',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ],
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

class _MapComparison extends StatelessWidget {
  const _MapComparison({required this.showPdf, required this.map});
  final bool showPdf;
  final Widget map;

  @override
  Widget build(BuildContext context) {
    final interactiveMap = Listener(
      onPointerSignal: (event) {
        if (event is PointerScrollEvent) {
          // InteractiveViewer handles zoom directly. Claim the wheel event
          // before the enclosing scroll view can also use it.
          GestureBinding.instance.pointerSignalResolver.register(event, (_) {});
        }
      },
      child: map,
    );
    if (!showPdf) return interactiveMap;
    const pdf = SizedBox(height: 420, child: CampusPdf());
    return LayoutBuilder(
      builder: (context, size) {
        if (size.maxWidth < 650) {
          return Column(spacing: 12, children: [pdf, interactiveMap]);
        }
        return Row(
          spacing: 16,
          children: [
            const Expanded(child: pdf),
            Expanded(child: interactiveMap),
          ],
        );
      },
    );
  }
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
  bool _showCampusPdf = false;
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

  InputDecoration _inputDecoration({
    required String label,
    required IconData icon,
    String? helper,
    int? helperMaxLines,
  }) => InputDecoration(
    labelText: label,
    helperText: helper,
    helperMaxLines: helperMaxLines,
    labelStyle: const TextStyle(
      fontSize: 13.5,
      fontWeight: FontWeight.w600,
      color: ModernAdminPalette.inkMuted,
    ),
    helperStyle: const TextStyle(
      fontSize: 12,
      color: ModernAdminPalette.inkMuted,
    ),
    prefixIcon: Icon(icon, size: 19, color: ModernAdminPalette.inkMuted),
    filled: true,
    fillColor: ModernAdminPalette.subtle,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: ModernAdminPalette.border),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: ModernAdminPalette.border),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(
        color: ModernAdminPalette.indigo,
        width: 1.6,
      ),
    ),
    errorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: ModernAdminPalette.rose),
    ),
  );

  Widget _radiusField() => TextFormField(
    controller: _radius,
    enabled: !_busy,
    onChanged: (_) => setState(() {}),
    keyboardType: TextInputType.number,
    style: const TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w600,
      color: ModernAdminPalette.ink,
    ),
    decoration: _inputDecoration(
      label: 'Allowed check-in distance (metres)',
      icon: Icons.radar_rounded,
      helper: 'How far a worker can be from the pin. Start with 60 m.',
    ),
    validator: (value) {
      final parsed = int.tryParse(value ?? '');
      return parsed != null && parsed >= 15 && parsed <= 500
          ? null
          : 'Enter a distance from 15 to 500 metres.';
    },
  );

  @override
  Widget build(BuildContext context) {
    final radiusValue = (int.tryParse(_radius.text) ?? 60)
        .clamp(15, 500)
        .toDouble();
    return PopScope(
      canPop: !_busy,
      child: Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: _showCampusPdf ? 1200 : 580,
            maxHeight: 740,
          ),
          child: Container(
            decoration: BoxDecoration(
              color: ModernAdminPalette.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: ModernAdminPalette.border),
              boxShadow: ModernAdminPalette.cardShadow,
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Header
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 20, 16, 18),
                  child: Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: ModernAdminPalette.indigoSoft,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: ModernAdminPalette.indigoBorder,
                          ),
                        ),
                        child: const Icon(
                          Icons.qr_code_2_rounded,
                          color: ModernAdminPalette.indigo,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _chooseFacility
                                  ? 'Set up facility QR'
                                  : 'Facility check-in settings',
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.3,
                                color: ModernAdminPalette.ink,
                              ),
                            ),
                            const SizedBox(height: 2),
                            const Text(
                              'Set the check-in pin, allowed radius, and reporting QR code.',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: ModernAdminPalette.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: _busy ? null : () => Navigator.pop(context),
                        icon: const Icon(
                          Icons.close_rounded,
                          color: ModernAdminPalette.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: ModernAdminPalette.border),

                // Body
                Flexible(
                  child: FutureBuilder(
                    future: _chooseFacility ? _facilities : null,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return Padding(
                          padding: const EdgeInsets.all(24),
                          child: Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: ModernAdminPalette.roseSoft,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: ModernAdminPalette.roseBorder,
                              ),
                            ),
                            child: Text(
                              correctiveError(snapshot.error!),
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: ModernAdminPalette.roseDark,
                              ),
                            ),
                          ),
                        );
                      }
                      if (_chooseFacility && !snapshot.hasData) {
                        return const Padding(
                          padding: EdgeInsets.all(24),
                          child: LinearProgressIndicator(
                            color: ModernAdminPalette.indigo,
                            backgroundColor: ModernAdminPalette.indigoSoft,
                          ),
                        );
                      }
                      final sites = snapshot.data ?? const <_CheckInFacility>[];
                      if (_chooseFacility && sites.isEmpty) {
                        return const Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'No active facilities are available for check-in.',
                            style: TextStyle(
                              fontSize: 14,
                              color: ModernAdminPalette.inkMuted,
                            ),
                          ),
                        );
                      }
                      return SingleChildScrollView(
                        padding: const EdgeInsets.all(24),
                        child: Form(
                          key: _form,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (_chooseFacility) ...[
                                Autocomplete<_CheckInFacility>(
                                  displayStringForOption: (facility) =>
                                      facility.label,
                                  optionsMaxHeight: 240,
                                  optionsViewOpenDirection:
                                      OptionsViewOpenDirection.mostSpace,
                                  optionsBuilder: (input) {
                                    final query = input.text
                                        .trim()
                                        .toLowerCase();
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
                                      (context, controller, focus, submit) =>
                                          TextField(
                                            controller: controller,
                                            focusNode: focus,
                                            enabled: !_busy,
                                            onSubmitted: (_) => submit(),
                                            decoration: _inputDecoration(
                                              label: 'Search for a facility',
                                              icon: Icons.search_rounded,
                                              helper: 'Type a building, floor, or room name.',
                                            ),
                                          ),
                                  onSelected: _select,
                                ),
                                const SizedBox(height: 16),
                              ],
                              if (_facility case final facility?) ...[
                                // Selected facility summary chip
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 12,
                                  ),
                                  decoration: BoxDecoration(
                                    color: ModernAdminPalette.indigoSoft,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: ModernAdminPalette.indigoBorder,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(
                                        Icons.apartment_rounded,
                                        size: 19,
                                        color: ModernAdminPalette.indigo,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            const Text(
                                              'SELECTED FACILITY',
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w700,
                                                letterSpacing: 0.7,
                                                color: ModernAdminPalette
                                                    .indigoDark,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              facility.label,
                                              style: const TextStyle(
                                                fontSize: 14,
                                                fontWeight: FontWeight.w700,
                                                color: ModernAdminPalette.ink,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 14),
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 8,
                                  children: [
                                    FilledButton.tonalIcon(
                                      style: FilledButton.styleFrom(
                                        backgroundColor:
                                            ModernAdminPalette.indigoSoft,
                                        foregroundColor:
                                            ModernAdminPalette.indigoDark,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 11,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                      ),
                                      onPressed: _busy
                                          ? null
                                          : _useCurrentLocation,
                                      icon: const Icon(
                                        Icons.my_location_rounded,
                                        size: 17,
                                      ),
                                      label: const Text(
                                        'Use current location',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                    if (kIsWeb)
                                      OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor:
                                              ModernAdminPalette.inkSecondary,
                                          backgroundColor:
                                              ModernAdminPalette.surface,
                                          side: const BorderSide(
                                            color: ModernAdminPalette.border,
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 14,
                                            vertical: 11,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              10,
                                            ),
                                          ),
                                        ),
                                        onPressed: () => setState(
                                          () =>
                                              _showCampusPdf = !_showCampusPdf,
                                        ),
                                        icon: const Icon(
                                          Icons.picture_as_pdf_outlined,
                                          size: 17,
                                          color: ModernAdminPalette.indigo,
                                        ),
                                        label: Text(
                                          _showCampusPdf
                                              ? 'Hide campus map PDF'
                                              : 'Campus map PDF',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                if (_locationSource case final source?) ...[
                                  const SizedBox(height: 10),
                                  Row(
                                    children: [
                                      const Icon(
                                        Icons.check_circle_outline_rounded,
                                        size: 16,
                                        color: ModernAdminPalette.emerald,
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          source,
                                          style: const TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w600,
                                            color:
                                                ModernAdminPalette.emeraldDark,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                                const SizedBox(height: 14),
                                _MapComparison(
                                  showPdf: _showCampusPdf,
                                  map: Container(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: ModernAdminPalette.border,
                                      ),
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: CampusPinPicker(
                                      key: ValueKey(facility.id),
                                      height: _showCampusPdf ? 420 : 250,
                                      pin: _mapPin.text.trim().isEmpty
                                          ? _point
                                          : _parseMapPin(_mapPin.text.trim()),
                                      radius: radiusValue,
                                      onPick: _busy
                                          ? null
                                          : (point) => setState(() {
                                              _point = point;
                                              _mapPin.clear();
                                              _locationSource =
                                                  'Map pin selected';
                                            }),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                const Text(
                                  'Drag to pan, scroll to zoom, then click to place or move the pin.',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: ModernAdminPalette.inkMuted,
                                  ),
                                ),
                                const SizedBox(height: 16),
                                TextFormField(
                                  controller: _mapPin,
                                  onChanged: (_) => setState(() {}),
                                  enabled: !_busy,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    color: ModernAdminPalette.ink,
                                  ),
                                  decoration: _inputDecoration(
                                    label: 'Paste a map pin',
                                    icon: Icons.pin_drop_outlined,
                                    helper: 'Optional. Enter latitude and longitude for an exact pin.',
                                    helperMaxLines: 3,
                                  ),
                                  validator: (value) {
                                    final pin = value?.trim() ?? '';
                                    return pin.isEmpty ||
                                            _parseMapPin(pin) != null
                                        ? null
                                        : 'Enter a valid latitude and longitude.';
                                  },
                                ),
                                const SizedBox(height: 16),
                                _radiusField(),
                                const SizedBox(height: 4),
                                Row(
                                  children: [
                                    Expanded(
                                      child: SliderTheme(
                                        data: SliderTheme.of(context).copyWith(
                                          activeTrackColor:
                                              ModernAdminPalette.indigo,
                                          inactiveTrackColor:
                                              ModernAdminPalette.indigoSoft,
                                          thumbColor: ModernAdminPalette.indigo,
                                          overlayColor: ModernAdminPalette
                                              .indigo
                                              .withValues(alpha: 0.14),
                                        ),
                                        child: Slider(
                                          min: 15,
                                          max: 500,
                                          divisions: 485,
                                          value: radiusValue,
                                          semanticFormatterCallback: (value) =>
                                              '${value.round()} metres',
                                          onChanged: _busy
                                              ? null
                                              : (value) {
                                                  setState(
                                                    () => _radius.text =
                                                        '${value.round()}',
                                                  );
                                                },
                                        ),
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: ModernAdminPalette.indigoSoft,
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color:
                                              ModernAdminPalette.indigoBorder,
                                        ),
                                      ),
                                      child: Text(
                                        '${radiusValue.round()} m',
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                          color: ModernAdminPalette.indigoDark,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                              if (_busy) ...[
                                const SizedBox(height: 12),
                                const LinearProgressIndicator(
                                  color: ModernAdminPalette.indigo,
                                  backgroundColor:
                                      ModernAdminPalette.indigoSoft,
                                ),
                              ],
                              if (_error case final error?) ...[
                                const SizedBox(height: 14),
                                Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: ModernAdminPalette.roseSoft,
                                    borderRadius: BorderRadius.circular(11),
                                    border: Border.all(
                                      color: ModernAdminPalette.roseBorder,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(
                                        Icons.error_outline_rounded,
                                        size: 18,
                                        color: ModernAdminPalette.rose,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          error,
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: ModernAdminPalette.roseDark,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                              if (_qr case final qr?) ...[
                                const SizedBox(height: 18),
                                Container(
                                  padding: const EdgeInsets.all(18),
                                  decoration: BoxDecoration(
                                    color: ModernAdminPalette.canvas,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: ModernAdminPalette.border,
                                    ),
                                  ),
                                  child: Column(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.all(12),
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                          border: Border.all(
                                            color: ModernAdminPalette.border,
                                          ),
                                        ),
                                        child: CustomPaint(
                                          size: const Size.square(180),
                                          painter: FacilityQrPainter(qr),
                                        ),
                                      ),
                                      const SizedBox(height: 12),
                                      const Text(
                                        'Display this QR code at the selected facility.',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          color: ModernAdminPalette.inkMuted,
                                        ),
                                      ),
                                      const SizedBox(height: 12),
                                      FilledButton.tonalIcon(
                                        style: FilledButton.styleFrom(
                                          backgroundColor:
                                              ModernAdminPalette.indigoSoft,
                                          foregroundColor:
                                              ModernAdminPalette.indigoDark,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 16,
                                            vertical: 11,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              10,
                                            ),
                                          ),
                                        ),
                                        onPressed: _busy
                                            ? null
                                            : () async {
                                                final facility = _facility!;
                                                try {
                                                  await downloadFacilityCheckInQr(
                                                    facilityId: facility.id,
                                                    facilityPath:
                                                        facility.label,
                                                    code: qr,
                                                  );
                                                } catch (_) {
                                                  if (mounted) {
                                                    setState(
                                                      () => _error = 'Could not download the QR.',
                                                    );
                                                  }
                                                }
                                              },
                                        icon: const Icon(
                                          Icons.download_rounded,
                                          size: 18,
                                        ),
                                        label: const Text(
                                          'Download facility QR',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      const Divider(
                                        height: 1,
                                        color: ModernAdminPalette.border,
                                      ),
                                      CheckboxListTile(
                                        value: _rotate,
                                        activeColor: ModernAdminPalette.indigo,
                                        contentPadding: EdgeInsets.zero,
                                        title: const Text(
                                          'Replace QR code when saving',
                                          style: TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w700,
                                            color: ModernAdminPalette.ink,
                                          ),
                                        ),
                                        subtitle: const Text(
                                          'Print or display the new code after replacing the previous one.',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: ModernAdminPalette.inkMuted,
                                          ),
                                        ),
                                        onChanged: _busy
                                            ? null
                                            : (value) => setState(
                                                () => _rotate = value!,
                                              ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),

                // Footer
                const Divider(height: 1, color: ModernAdminPalette.border),
                Container(
                  color: ModernAdminPalette.canvas,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 15,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: ModernAdminPalette.inkSecondary,
                          backgroundColor: ModernAdminPalette.surface,
                          side: const BorderSide(
                            color: ModernAdminPalette.border,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 13,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(11),
                          ),
                        ),
                        onPressed: _busy ? null : () => Navigator.pop(context),
                        child: const Text(
                          'Close',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: ModernAdminPalette.indigo,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 13,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(11),
                          ),
                        ),
                        onPressed: _busy || _facility == null ? null : _save,
                        icon: _busy
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.check_rounded, size: 18),
                        label: Text(
                          _busy ? 'Saving…' : 'Save site',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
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
