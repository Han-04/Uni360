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
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          widget.details(jobRole),
          const SizedBox(height: 14),
          NeomorphicPanel(
            palette: widget.palette,
            padding: const EdgeInsets.all(6),
            child: Column(
              children: [
                for (final type in _CredentialType.values)
                  ListTile(
                    leading: Icon(type.icon),
                    title: Text(type.title),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _open(context, type),
                  ),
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
        builder: (_) => NeomorphicPage(
          title: type.title,
          darkAppearance: widget.darkAppearance,
          builder: (_, palette) => StatefulBuilder(
            builder: (context, setPageState) => FutureBuilder<WorkerProfile?>(
              future: _profile,
              builder: (context, snapshot) => switch ((
                snapshot.connectionState,
                snapshot.hasError,
              )) {
                (ConnectionState.waiting, _) => const Center(
                  child: CircularProgressIndicator(),
                ),
                (_, true) => Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('Could not load your ${type.title.toLowerCase()}.'),
                      TextButton(
                        onPressed: () {
                          setState(
                            () => _profile = widget.load?.call(widget.workerId),
                          );
                          setPageState(() {});
                        },
                        child: const Text('Try again'),
                      ),
                    ],
                  ),
                ),
                _ => _CredentialList(
                  type: type,
                  profile: snapshot.data,
                  palette: palette,
                ),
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
    final skills = type == _CredentialType.skills;
    final rows = skills
        ? [
            for (final skill in profile?.skills ?? const <WorkerSkill>[])
              ListTile(leading: Icon(type.icon), title: Text(skill.name)),
          ]
        : [
            for (final certificate
                in profile?.certifications ?? const <WorkerCertification>[])
              _CertificationTile(certificate: certificate, palette: palette),
          ];
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        if (rows.isEmpty)
          EmptyState(
            title: skills ? 'No skills yet' : 'No certifications yet',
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
          )
        else
          NeomorphicPanel(
            palette: palette,
            padding: const EdgeInsets.all(6),
            child: ListTileTheme(
              iconColor: palette.link,
              child: Column(children: rows),
            ),
          ),
      ],
    );
  }
}

class _CertificationTile extends StatelessWidget {
  const _CertificationTile({required this.certificate, required this.palette});

  final WorkerCertification certificate;
  final NeomorphicPalette palette;

  @override
  Widget build(BuildContext context) {
    final number = certificate.number;
    final expiry = certificate.expiryDate;
    final loadDocumentUrl = certificate.loadDocumentUrl;
    return ListTile(
      leading: const Icon(Icons.workspace_premium_outlined),
      title: Text(certificate.name),
      subtitle: number == null && expiry == null && loadDocumentUrl == null
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (number != null || loadDocumentUrl != null)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          number == null
                              ? 'Certificate document'
                              : 'Certificate ID · $number',
                        ),
                      ),
                      if (loadDocumentUrl != null)
                        IconButton(
                          tooltip: 'View certificate document',
                          icon: const Icon(Icons.description_outlined),
                          color: palette.link,
                          onPressed: () =>
                              _openDocument(context, loadDocumentUrl),
                        ),
                    ],
                  ),
                if (expiry != null) Text('Expires · $expiry'),
              ],
            ),
    );
  }

  void _openDocument(
    BuildContext context,
    Future<String> Function() loadDocumentUrl,
  ) {
    final url = loadDocumentUrl();
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(certificate.name),
        content: FutureBuilder<String>(
          future: url,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Text('Could not open the certificate. Try again.');
            }
            final link = snapshot.data;
            if (link == null) return const LinearProgressIndicator();
            return Link(
              uri: Uri.parse(link),
              target: LinkTarget.blank,
              builder: (context, open) => TextButton.icon(
                onPressed: open,
                icon: const Icon(Icons.open_in_new),
                label: const Text('Open certificate document'),
              ),
            );
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}
