import 'package:flutter/material.dart';
import 'package:url_launcher/link.dart';

import '../../core/theme/neomorphic_theme.dart';
import '../../core/widgets/common.dart';
import 'worker_profile_repository.dart';

class WorkerProfileSection extends StatefulWidget {
  const WorkerProfileSection({
    super.key,
    required this.workerId,
    required this.load,
    required this.details,
    required this.palette,
    this.darkAppearance,
  });

  final String workerId;
  final WorkerProfileLoader? load;
  final Widget Function(String jobRole) details;
  final NeomorphicPalette palette;
  final ValueNotifier<bool>? darkAppearance;

  @override
  State<WorkerProfileSection> createState() => _WorkerProfileSectionState();
}

class _WorkerProfileSectionState extends State<WorkerProfileSection> {
  late Future<WorkerProfile?>? _profile = widget.load?.call(widget.workerId);

  @override
  void didUpdateWidget(WorkerProfileSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.workerId != widget.workerId ||
        oldWidget.load != widget.load) {
      _profile = widget.load?.call(widget.workerId);
    }
  }

  Future<void> _reload(VoidCallback onUpdated) async {
    final next = widget.load?.call(widget.workerId);
    setState(() => _profile = next);
    onUpdated();
    try {
      await next;
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<WorkerProfile?>(
    future: _profile,
    builder: (context, snapshot) {
      final loading = snapshot.connectionState == ConnectionState.waiting;
      final profile = snapshot.data;
      final jobRole = loading
          ? 'Loading…'
          : snapshot.hasError
          ? 'Unavailable'
          : profile?.jobRole ?? 'Not assigned';
      final palette = widget.palette;
      final dark = palette.dark;
      final innerBg = dark
          ? Colors.white.withValues(alpha: 0.06)
          : Colors.white.withValues(alpha: 0.56);
      final innerBorder = dark
          ? Colors.white.withValues(alpha: 0.1)
          : Colors.white.withValues(alpha: 0.85);
      final dividerColor = palette.muted.withValues(alpha: dark ? 0.18 : 0.14);
      final emerald = dark ? const Color(0xFF34D399) : const Color(0xFF059669);

      int? countFor(_CredentialType type) {
        if (profile == null) return null;
        return type == _CredentialType.skills
            ? profile.skills.length
            : profile.certifications.length;
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          widget.details(jobRole),
          const SizedBox(height: 14),
          NeomorphicPanel(
            palette: palette,
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
                  child: Text(
                    'CREDENTIALS',
                    style: TextStyle(
                      color: palette.muted,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.7,
                    ),
                  ),
                ),
                for (var i = 0; i < _CredentialType.values.length; i++) ...[
                  if (i > 0)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Divider(height: 1, color: dividerColor),
                    ),
                  Builder(
                    builder: (context) {
                      final type = _CredentialType.values[i];
                      final isSkills = type == _CredentialType.skills;
                      final accent = isSkills ? palette.link : emerald;
                      final count = countFor(type);
                      return InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => _open(context, type),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 11,
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: accent.withValues(
                                    alpha: dark ? 0.2 : 0.12,
                                  ),
                                  borderRadius: BorderRadius.circular(11),
                                ),
                                child: Icon(type.icon, size: 19, color: accent),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      type.title,
                                      style: TextStyle(
                                        color: palette.ink,
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      isSkills
                                          ? 'Verified skills assigned to you'
                                          : 'Certificates & uploaded documents',
                                      style: TextStyle(
                                        color: palette.muted,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (count != null) ...[
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: accent.withValues(
                                      alpha: dark ? 0.22 : 0.12,
                                    ),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    '$count',
                                    style: TextStyle(
                                      color: accent,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ],
                              const SizedBox(width: 8),
                              Container(
                                width: 28,
                                height: 28,
                                decoration: BoxDecoration(
                                  color: innerBg,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: innerBorder),
                                ),
                                child: Icon(
                                  Icons.chevron_right_rounded,
                                  size: 18,
                                  color: accent,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        ],
      );
    },
  );

  void _open(BuildContext context, _CredentialType type) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => StatefulBuilder(
          builder: (context, setPageState) => NeomorphicPage(
            title: type.title,
            darkAppearance: widget.darkAppearance,
            actions: [
              if (widget.load != null)
                IconButton(
                  tooltip: 'Refresh ${type.title.toLowerCase()}',
                  icon: const Icon(Icons.refresh_rounded),
                  onPressed: () => _reload(() => setPageState(() {})),
                ),
            ],
            builder: (_, palette) => FutureBuilder<WorkerProfile?>(
              future: _profile,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: NeomorphicPanel(
                        palette: palette,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 28,
                          vertical: 24,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircularProgressIndicator(color: palette.link),
                            const SizedBox(height: 12),
                            Text(
                              'Loading ${type.title.toLowerCase()}…',
                              style: TextStyle(
                                color: palette.muted,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }
                if (snapshot.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: NeomorphicPanel(
                        palette: palette,
                        padding: const EdgeInsets.all(22),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.error_outline_rounded,
                              size: 32,
                              color: Color(0xFFEF4444),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'Could not load your ${type.title.toLowerCase()}.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: palette.ink,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 12),
                            FilledButton.tonalIcon(
                              onPressed: () =>
                                  _reload(() => setPageState(() {})),
                              icon: const Icon(Icons.refresh_rounded, size: 18),
                              label: const Text('Try again'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }
                return RefreshIndicator(
                  color: palette.link,
                  onRefresh: () => _reload(() => setPageState(() {})),
                  child: _CredentialList(
                    type: type,
                    profile: snapshot.data,
                    palette: palette,
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

enum _CredentialType {
  skills('Skills', Icons.build_outlined),
  certifications('Certifications', Icons.workspace_premium_outlined);

  const _CredentialType(this.title, this.icon);
  final String title;
  final IconData icon;
}

class _CredentialList extends StatelessWidget {
  const _CredentialList({
    required this.type,
    required this.profile,
    required this.palette,
  });

  final _CredentialType type;
  final WorkerProfile? profile;
  final NeomorphicPalette palette;

  @override
  Widget build(BuildContext context) {
    final isSkills = type == _CredentialType.skills;
    final dark = palette.dark;
    final innerBg = dark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.white.withValues(alpha: 0.56);
    final innerBorder = dark
        ? Colors.white.withValues(alpha: 0.1)
        : Colors.white.withValues(alpha: 0.85);
    final emerald = dark ? const Color(0xFF34D399) : const Color(0xFF059669);
    final accent = isSkills ? palette.link : emerald;

    final skills = profile?.skills ?? const <WorkerSkill>[];
    final certifications =
        profile?.certifications ?? const <WorkerCertification>[];
    final count = isSkills ? skills.length : certifications.length;
    final docsCount = certifications
        .where((c) => c.loadDocumentUrl != null)
        .length;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
      children: [
        // Frosted Summary Hero Card
        NeomorphicPanel(
          palette: palette,
          prominent: true,
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: dark ? 0.2 : 0.13),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: accent.withValues(alpha: dark ? 0.4 : 0.25),
                  ),
                ),
                child: Icon(type.icon, size: 22, color: accent),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isSkills ? 'Verified skills' : 'My certifications',
                      style: TextStyle(
                        color: palette.ink,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      isSkills
                          ? (count == 0
                                ? 'Assigned by your administrator'
                                : '$count verified ${count == 1 ? 'skill' : 'skills'} on your profile')
                          : (count == 0
                                ? 'Managed by your administrator'
                                : '$count on file · $docsCount with ${docsCount == 1 ? 'document' : 'documents'}'),
                      style: TextStyle(
                        color: palette.muted,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: dark ? 0.22 : 0.13),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: accent.withValues(alpha: 0.3)),
                ),
                child: Text(
                  '$count',
                  style: TextStyle(
                    color: accent,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        if (count == 0)
          NeomorphicPanel(
            palette: palette,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
            child: EmptyState(
              title: isSkills ? 'No skills yet' : 'No certifications yet',
              message:
                  '${type.title} will appear here once your administrator adds them.',
              messageColor: palette.muted,
              illustration: const Image(
                image: AssetImage('assets/workforce/empty-credentials.png'),
                width: 120,
                height: 120,
                fit: BoxFit.contain,
                excludeFromSemantics: true,
              ),
            ),
          )
        else if (isSkills)
          NeomorphicPanel(
            palette: palette,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'SKILL SET',
                  style: TextStyle(
                    color: palette.muted,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.7,
                  ),
                ),
                const SizedBox(height: 12),
                for (var i = 0; i < skills.length; i++) ...[
                  if (i > 0) const SizedBox(height: 9),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: innerBg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: innerBorder),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: palette.link.withValues(
                              alpha: dark ? 0.2 : 0.12,
                            ),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            Icons.build_outlined,
                            size: 17,
                            color: palette.link,
                          ),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Text(
                            skills[i].name,
                            style: TextStyle(
                              color: palette.ink,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3.5,
                          ),
                          decoration: BoxDecoration(
                            color: emerald.withValues(
                              alpha: dark ? 0.2 : 0.12,
                            ),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.check_circle_rounded,
                                size: 12.5,
                                color: emerald,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'Verified',
                                style: TextStyle(
                                  color: emerald,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          )
        else
          for (final certificate in certifications)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _CertificationCard(
                certificate: certificate,
                palette: palette,
              ),
            ),
      ],
    );
  }
}

class _CertificationCard extends StatelessWidget {
  const _CertificationCard({required this.certificate, required this.palette});

  final WorkerCertification certificate;
  final NeomorphicPalette palette;

  @override
  Widget build(BuildContext context) {
    final dark = palette.dark;
    final number = certificate.number;
    final loadDocumentUrl = certificate.loadDocumentUrl;
    final emerald = dark ? const Color(0xFF34D399) : const Color(0xFF059669);
    final innerBg = dark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.white.withValues(alpha: 0.56);
    final innerBorder = dark
        ? Colors.white.withValues(alpha: 0.1)
        : Colors.white.withValues(alpha: 0.85);

    return NeomorphicPanel(
      palette: palette,
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 4, color: emerald),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(15, 15, 16, 15),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Title row
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: emerald.withValues(
                                alpha: dark ? 0.2 : 0.13,
                              ),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              Icons.workspace_premium_outlined,
                              size: 21,
                              color: emerald,
                            ),
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  certificate.name,
                                  style: TextStyle(
                                    color: palette.ink,
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: emerald.withValues(
                                      alpha: dark ? 0.18 : 0.12,
                                    ),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    loadDocumentUrl != null
                                        ? 'Verified · Document attached'
                                        : 'Verified',
                                    style: TextStyle(
                                      color: emerald,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),

                      if (number != null || loadDocumentUrl != null) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: innerBg,
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(color: innerBorder),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                number != null
                                    ? Icons.badge_outlined
                                    : Icons.description_outlined,
                                size: 16,
                                color: palette.link,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  number == null
                                      ? 'Certificate document'
                                      : 'Certificate ID · $number',
                                  style: TextStyle(
                                    color: palette.ink,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],

                      if (loadDocumentUrl != null) ...[
                        const SizedBox(height: 11),
                        Tooltip(
                          message: 'View certificate document',
                          child: SizedBox(
                            height: 42,
                            child: FilledButton.tonalIcon(
                              style: FilledButton.styleFrom(
                                backgroundColor: palette.link.withValues(
                                  alpha: dark ? 0.22 : 0.12,
                                ),
                                foregroundColor: palette.link,
                                side: BorderSide(
                                  color: palette.link.withValues(alpha: 0.3),
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(13),
                                ),
                                textStyle: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              onPressed: () =>
                                  _openDocument(context, loadDocumentUrl),
                              icon: const Icon(
                                Icons.description_outlined,
                                size: 18,
                              ),
                              label: const Text('View certificate'),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openDocument(
    BuildContext context,
    Future<String> Function() loadDocumentUrl,
  ) {
    final dark = palette.dark;
    final emerald = dark ? const Color(0xFF34D399) : const Color(0xFF059669);
    final innerBg = dark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.white.withValues(alpha: 0.58);
    final innerBorder = dark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.white.withValues(alpha: 0.88);
    final pathHint = certificate.documentPath?.toLowerCase();
    var futureUrl = loadDocumentUrl();

    bool isPdfFor(String? url) {
      if (pathHint != null) return pathHint.endsWith('.pdf');
      if (url == null) return false;
      final clean = Uri.tryParse(url)?.path.toLowerCase() ?? url.toLowerCase();
      return clean.endsWith('.pdf');
    }

    String extLabelFor(String? url) {
      final raw = pathHint ?? Uri.tryParse(url ?? '')?.path ?? '';
      final dot = raw.lastIndexOf('.');
      if (dot != -1 && dot < raw.length - 1) {
        final ext = raw.substring(dot + 1).toUpperCase();
        if (ext.length <= 5) return ext;
      }
      return 'DOC';
    }

    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: dark ? 0.62 : 0.36),
      builder: (dialogContext) => Dialog(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: NeomorphicPanel(
            palette: palette,
            prominent: true,
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
            child: StatefulBuilder(
              builder: (context, setDialogState) => SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Header
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: emerald.withValues(
                              alpha: dark ? 0.2 : 0.13,
                            ),
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(
                              color: emerald.withValues(
                                alpha: dark ? 0.4 : 0.28,
                              ),
                            ),
                          ),
                          child: Icon(
                            Icons.workspace_premium_outlined,
                            size: 21,
                            color: emerald,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                certificate.name,
                                style: TextStyle(
                                  color: palette.ink,
                                  fontSize: 17.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.2,
                                ),
                              ),
                              if (certificate.number case final no?) ...[
                                const SizedBox(height: 3),
                                Text(
                                  'Certificate ID · $no',
                                  style: TextStyle(
                                    color: palette.muted,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Material(
                          color: innerBg,
                          shape: CircleBorder(
                            side: BorderSide(color: innerBorder),
                          ),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () => Navigator.pop(dialogContext),
                            child: Padding(
                              padding: const EdgeInsets.all(7),
                              child: Icon(
                                Icons.close_rounded,
                                size: 18,
                                color: palette.muted,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Preview body
                    FutureBuilder<String>(
                      future: futureUrl,
                      builder: (context, snapshot) {
                        if (snapshot.hasError) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: dark
                                      ? const Color(0x33EF4444)
                                      : const Color(0xFFFEF2F2),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: const Color(
                                      0xFFEF4444,
                                    ).withValues(alpha: 0.35),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.error_outline_rounded,
                                      size: 20,
                                      color: Color(0xFFEF4444),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        'Could not open the certificate. Try again.',
                                        style: TextStyle(
                                          color: dark
                                              ? const Color(0xFFFCA5A5)
                                              : const Color(0xFFB91C1C),
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 14),
                              NeomorphicPrimaryButton(
                                onPressed: () => setDialogState(
                                  () => futureUrl = loadDocumentUrl(),
                                ),
                                icon: Icons.refresh_rounded,
                                label: 'Try again',
                              ),
                            ],
                          );
                        }

                        final link = snapshot.data;
                        if (link == null) {
                          return Container(
                            padding: const EdgeInsets.symmetric(vertical: 34),
                            decoration: BoxDecoration(
                              color: innerBg,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: innerBorder),
                            ),
                            child: Column(
                              children: [
                                SizedBox(
                                  width: 28,
                                  height: 28,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.6,
                                    color: palette.link,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  'Loading certificate preview…',
                                  style: TextStyle(
                                    color: palette.muted,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }

                        final isPdf = isPdfFor(link);
                        final ext = extLabelFor(link);

                        Widget documentReadyCard({
                          required IconData icon,
                          required String heading,
                          required String subtitle,
                        }) => Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 26,
                          ),
                          decoration: BoxDecoration(
                            color: innerBg,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: innerBorder),
                          ),
                          child: Column(
                            children: [
                              Container(
                                width: 52,
                                height: 52,
                                decoration: BoxDecoration(
                                  color: palette.link.withValues(
                                    alpha: dark ? 0.22 : 0.12,
                                  ),
                                  borderRadius: BorderRadius.circular(15),
                                ),
                                child: Icon(
                                  icon,
                                  size: 26,
                                  color: palette.link,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                heading,
                                style: TextStyle(
                                  color: palette.ink,
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                subtitle,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: palette.muted,
                                  fontSize: 12.5,
                                  height: 1.4,
                                ),
                              ),
                            ],
                          ),
                        );

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (isPdf)
                              documentReadyCard(
                                icon: Icons.picture_as_pdf_rounded,
                                heading: 'PDF certificate ready',
                                subtitle:
                                    'Tap below to open the full PDF document in your browser or viewer.',
                              )
                            else
                              Container(
                                constraints: const BoxConstraints(
                                  maxHeight: 300,
                                ),
                                decoration: BoxDecoration(
                                  color: innerBg,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: innerBorder),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: Stack(
                                  children: [
                                    Center(
                                      child: InteractiveViewer(
                                        minScale: 0.8,
                                        maxScale: 4,
                                        child: Image.network(
                                          link,
                                          fit: BoxFit.contain,
                                          loadingBuilder: (
                                            context,
                                            child,
                                            progress,
                                          ) {
                                            if (progress == null) return child;
                                            return SizedBox(
                                              height: 180,
                                              child: Center(
                                                child:
                                                    CircularProgressIndicator(
                                                      color: palette.link,
                                                    ),
                                              ),
                                            );
                                          },
                                          errorBuilder: (_, _, _) =>
                                              documentReadyCard(
                                                icon:
                                                    Icons.description_outlined,
                                                heading:
                                                    'Certificate document ready',
                                                subtitle:
                                                    'Tap below to open the uploaded certificate file.',
                                              ),
                                        ),
                                      ),
                                    ),
                                    Positioned(
                                      right: 8,
                                      top: 8,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.black.withValues(
                                            alpha: 0.55,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                        ),
                                        child: Text(
                                          ext,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            const SizedBox(height: 16),

                            // Primary pill CTA to open full document
                            Link(
                              uri: Uri.parse(link),
                              target: LinkTarget.blank,
                              builder: (context, open) =>
                                  NeomorphicPrimaryButton(
                                    onPressed: open,
                                    icon: Icons.open_in_new_rounded,
                                    label: 'Open certificate document',
                                  ),
                            ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 10),

                    // Frosted close pill
                    Material(
                      color: innerBg,
                      shape: StadiumBorder(side: BorderSide(color: innerBorder)),
                      child: InkWell(
                        customBorder: const StadiumBorder(),
                        onTap: () => Navigator.pop(dialogContext),
                        child: SizedBox(
                          height: 44,
                          child: Center(
                            child: Text(
                              'Close',
                              style: TextStyle(
                                color: palette.ink,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
