import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/theme/neomorphic_theme.dart';
import '../../data/campus_position.dart';
import '../widgets/campus_map.dart';

class WorkerLocationVerification extends StatefulWidget {
  const WorkerLocationVerification({
    super.key,
    required this.readPosition,
    required this.verifyPosition,
    this.darkAppearance,
  });

  final Future<CampusPosition> Function() readPosition;
  final Future<void> Function(CampusPosition) verifyPosition;
  final ValueNotifier<bool>? darkAppearance;

  @override
  State<WorkerLocationVerification> createState() =>
      _WorkerLocationVerificationState();
}

class _WorkerLocationVerificationState
    extends State<WorkerLocationVerification> {
  CampusPosition? _position;
  bool _checking = false, _verified = false, _fitPosition = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _verify();
  }

  Future<void> _verify() async {
    if (_checking) return;
    setState(() {
      _checking = true;
      _verified = false;
      _error = null;
      _position = null;
      _fitPosition = true;
    });
    try {
      final position = await widget.readPosition();
      if (!mounted || ModalRoute.isCurrentOf(context) == false) return;
      setState(() => _position = position);
      await widget.verifyPosition(position);
      if (mounted) setState(() => _verified = true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = switch (error) {
          FormatException(:final message) => message,
          PostgrestException(code: '23514' || '42501', :final message) =>
            message,
          _ => 'Could not verify your location. Try again.',
        };
      });
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) => NeomorphicPage(
    title: 'Verify location',
    darkAppearance: widget.darkAppearance,
    builder: (context, palette) {
      final position = _position;
      final beyondMap =
          position != null &&
          !CampusProjection.covers(position.latitude, position.longitude);
      final showsPosition = position != null && (_fitPosition || !beyondMap);
      final title = _checking
          ? position == null
                ? 'Getting your GPS location…'
                : 'Checking the campus boundary…'
          : _verified
          ? 'Location verified'
          : 'Location not verified';
      return ListView(
        padding: const EdgeInsets.all(18),
        children: [
          NeomorphicPanel(
            palette: palette,
            prominent: true,
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 2, 4, 10),
                  child: Text(
                    'TAR UMT Kuala Lumpur campus',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                ClipRRect(
                  borderRadius: BorderRadius.circular(13),
                  child: CampusMap(
                    label: showsPosition
                        ? 'Map showing the TAR UMT campus boundary and your GPS location'
                        : 'Map showing the TAR UMT campus boundary',
                    aspectRatio: 1.35,
                    position: showsPosition ? position : null,
                    fitPosition: _fitPosition,
                    showVerificationBoundary: true,
                    dark: palette.dark,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 14,
                  runSpacing: 6,
                  children: [
                    _legend(
                      Icons.crop_square_rounded,
                      palette.dark
                          ? const Color(0xFF83DDBA)
                          : const Color(0xFF157455),
                      'Campus boundary',
                    ),
                    if (showsPosition)
                      _legend(
                        Icons.circle,
                        palette.dark
                            ? const Color(0xFF85AEFF)
                            : const Color(0xFF2563EB),
                        'Your location',
                      ),
                  ],
                ),
                if (position != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    '${position.latitude.toStringAsFixed(5)}, ${position.longitude.toStringAsFixed(5)}'
                    '${position.accuracy.isFinite ? ' · ±${position.accuracy.round()} m' : ''}',
                    style: TextStyle(color: palette.muted),
                  ),
                ],
                if (beyondMap) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Street and building detail is available near campus.',
                    style: TextStyle(color: palette.muted),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () =>
                          setState(() => _fitPosition = !_fitPosition),
                      child: Text(
                        _fitPosition
                            ? 'Focus on campus'
                            : 'Show both locations',
                      ),
                    ),
                  ),
                ],
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => launchUrl(
                      Uri.https('www.openstreetmap.org', '/copyright'),
                    ),
                    child: const Text('© OpenStreetMap contributors'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          NeomorphicPanel(
            palette: palette,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      _checking
                          ? Icons.my_location
                          : _verified
                          ? Icons.check_circle_outline
                          : Icons.location_off_outlined,
                      color: _error == null
                          ? palette.link
                          : Theme.of(context).colorScheme.error,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          title,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                    ),
                  ],
                ),
                if (_checking) ...[
                  const SizedBox(height: 12),
                  LinearProgressIndicator(color: palette.link),
                ] else ...[
                  const SizedBox(height: 8),
                  Text(
                    _verified
                        ? 'You’re inside the TAR UMT Kuala Lumpur campus.'
                        : _error ?? 'Try verifying your location again.',
                  ),
                ],
              ],
            ),
          ),
          if (!_checking) ...[
            const SizedBox(height: 16),
            NeomorphicPrimaryButton(
              onPressed: _verified ? () => Navigator.pop(context) : _verify,
              icon: _verified ? Icons.check_rounded : Icons.refresh,
              label: _verified ? 'Done' : 'Verify again',
            ),
          ],
        ],
      );
    },
  );

  Widget _legend(IconData icon, Color color, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, color: color, size: 14),
      const SizedBox(width: 5),
      Text(label),
    ],
  );
}
