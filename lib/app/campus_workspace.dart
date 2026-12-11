import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/theme/app_theme.dart';
import '../core/theme/neomorphic_theme.dart';
import '../features/corrective/corrective_mobile.dart';
import '../features/corrective/corrective_repository.dart';
import '../features/corrective/corrective_widgets.dart';
import '../features/workforce/worker_profile_repository.dart';
import '../shared/account/account.dart';
import '../shared/account/account_controller.dart';
import '../shared/account/presentation/account_profile_screen.dart';
import '../shared/account/presentation/admin_portal_button.dart';

class CampusWorkspace extends StatefulWidget {
  const CampusWorkspace({
    super.key,
    required this.accounts,
    required this.account,
    required this.corrective,
    this.darkAppearance,
    this.preventive,
    this.workforceDetails,
    this.loadWorkerProfile,
    this.workerStatus,
  });
  final AccountController accounts;
  final Account account;
  final CorrectiveRepository corrective;
  final ValueNotifier<bool>? darkAppearance;
  final Widget? preventive, workforceDetails, workerStatus;
  final WorkerProfileLoader? loadWorkerProfile;

  @override
  State<CampusWorkspace> createState() => _CampusWorkspaceState();
}

class _CampusWorkspaceState extends State<CampusWorkspace> {
  RealtimeChannel? _channel;
  Future<int>? _updates;
  bool get _worker => widget.account.role == AccountRole.worker;
  bool get _reporter => widget.account.role == AccountRole.reporter;

  Widget _profile() => AccountProfileScreen(
    controller: widget.accounts,
    darkAppearance: widget.darkAppearance,
    workforceDetails: widget.workforceDetails,
    loadWorkerProfile: widget.loadWorkerProfile,
    workerStatus: widget.workerStatus,
  );

  @override
  void initState() {
    super.initState();
    _updates = widget.corrective.unreadNotifications();
    _channel = widget.corrective.watch('workspace', _reload);
  }

  @override
  void dispose() {
    if (_channel case final channel?) {
      unawaited(widget.corrective.unwatch(channel));
    }
    super.dispose();
  }

  void _reload() {
    if (mounted) {
      setState(() {
        _updates = widget.corrective.unreadNotifications();
      });
    }
  }

  Future<void> _corrective({
    CorrectiveMobileTab tab = CorrectiveMobileTab.assigned,
  }) async {
    await Navigator.of(context).push(
      correctivePage<void>(
        context,
        theme: buildWorkerTheme(Theme.of(context)),
        builder: (_) => CorrectiveMobile(
          key: ValueKey(widget.account.id),
          repository: widget.corrective,
          account: widget.account,
          profile: _profile(),
          darkAppearance: widget.darkAppearance,
          initialTab: tab,
        ),
      ),
    );
    _reload();
  }

  Future<void> _preventive() async {
    if (_worker) {
      await Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => widget.preventive!));
    } else {
      await Navigator.of(context).pushNamed(adminPortalRoute);
    }
  }

  void _openProfile(BuildContext context) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => NeomorphicPage(
          title: 'My profile',
          darkAppearance: widget.darkAppearance,
          builder: (_, _) => _profile(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appearance = widget.darkAppearance;
    if (appearance == null) return _workspace(context);
    final theme = buildWorkerTheme(Theme.of(context));
    return ValueListenableBuilder<bool>(
      valueListenable: appearance,
      builder: (context, dark, _) {
        final palette = NeomorphicPalette(dark);
        return Theme(
          data: palette.applyTo(theme),
          child: Builder(builder: (context) => _workspace(context, palette)),
        );
      },
    );
  }

  Widget _workspace(BuildContext context, [NeomorphicPalette? palette]) {
    final name = widget.account.name.trim().split(RegExp(r'\s+')).first;
    final welcome = 'Welcome, $name · ${widget.account.role.label}';
    final modules = [
      _ModuleTile(
        title: 'Corrective Maintenance',
        description: _reporter
            ? 'Report a campus fault and track your requests.'
            : 'Report a fault, respond to an assignment or track a repair.',
        icon: Icons.handyman_outlined,
        color: WorkerColors.blue,
        tint: WorkerColors.tint,
        onOpen: _corrective,
        palette: palette,
      ),
      if (widget.preventive != null)
        _ModuleTile(
          title: 'Preventive Maintenance',
          description:
              'View scheduled inspections, servicing and campus tasks.',
          icon: Icons.event_available_outlined,
          color: AppColors.teal,
          tint: const Color(0xFFE5F4EF),
          onOpen: _worker || kIsWeb ? _preventive : null,
          palette: palette,
          disabledLabel:
              'Open Uni360 on a computer to manage preventive schedules.',
        ),
    ];
    return Scaffold(
      extendBodyBehindAppBar: palette != null,
      appBar: AppBar(
        backgroundColor: palette == null ? null : Colors.transparent,
        foregroundColor: palette?.ink,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.shield_outlined, color: palette?.link ?? AppColors.teal),
            const SizedBox(width: 8),
            const Flexible(
              child: Text(
                'Uni360',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        actions: [
          if (palette != null)
            NeomorphicAppearanceButton(
              darkAppearance: widget.darkAppearance!,
              palette: palette,
            ),
          IconButton(
            tooltip: 'My profile',
            onPressed: () => _openProfile(context),
            icon: const Icon(Icons.person_outline),
          ),
          IconButton(
            tooltip: 'Sign out',
            onPressed: () async {
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (dialog) => AlertDialog(
                  title: const Text('Sign out?'),
                  content: const Text(
                    'You’ll need to sign in again to access your account.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialog, false),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(dialog, true),
                      child: const Text('Sign out'),
                    ),
                  ],
                ),
              );
              if (mounted && confirmed == true) await widget.accounts.signOut();
            },
            icon: const Icon(Icons.logout),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (palette != null) NeomorphicBackdrop(palette: palette),
          SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1060),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final wide = constraints.maxWidth >= 740;
                    return ListView(
                      padding: EdgeInsets.fromLTRB(
                        wide ? 32 : 20,
                        12,
                        wide ? 32 : 20,
                        30,
                      ),
                      children: [
                        if (palette == null)
                          CorrectiveHero(
                            title: 'Campus operations',
                            subtitle: welcome,
                            icon: Icons.apartment_rounded,
                            gradientColors: const [
                              Color(0xFF10243D),
                              Color(0xFF154D59),
                            ],
                          )
                        else
                          NeomorphicPanel(
                            palette: palette,
                            prominent: true,
                            padding: const EdgeInsets.all(20),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const NeomorphicIconTile(
                                  Icons.apartment_rounded,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  'Campus operations',
                                  style: Theme.of(context)
                                      .textTheme
                                      .headlineSmall
                                      ?.copyWith(fontWeight: FontWeight.w800),
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  welcome,
                                  style: TextStyle(color: palette.muted),
                                ),
                              ],
                            ),
                          ),
                        correctiveGap(22),
                        if (!widget.account.role.isAdministrator)
                          FutureBuilder(
                            future: _updates,
                            builder: (context, snapshot) {
                              final actionable = snapshot.data ?? 0;
                              if (actionable == 0) {
                                return const SizedBox.shrink();
                              }
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 16),
                                child: FilledButton.icon(
                                  onPressed: () => _corrective(
                                    tab: CorrectiveMobileTab.updates,
                                  ),
                                  icon: const Icon(
                                    Icons.notifications_active_outlined,
                                  ),
                                  label: Text(
                                    '$actionable unread corrective update${actionable == 1 ? '' : 's'}',
                                  ),
                                ),
                              );
                            },
                          ),
                        const CorrectiveHeading('Maintenance workspaces'),
                        correctiveGap(),
                        if (wide && modules.length == 2)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: modules[0]),
                              const SizedBox(width: 14),
                              Expanded(child: modules[1]),
                            ],
                          )
                        else ...[
                          modules[0],
                          correctiveGap(),
                          if (modules.length == 2) modules[1],
                        ],
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ModuleTile extends StatelessWidget {
  const _ModuleTile({
    required this.title,
    required this.description,
    required this.icon,
    required this.color,
    required this.tint,
    this.onOpen,
    this.disabledLabel,
    this.palette,
  });
  final String title, description;
  final IconData icon;
  final Color color, tint;
  final VoidCallback? onOpen;
  final NeomorphicPalette? palette;
  final String? disabledLabel;

  @override
  Widget build(BuildContext context) {
    final appearance = palette;
    if (appearance != null) {
      return NeomorphicPanel(
        palette: appearance,
        onTap: onOpen,
        child: _content(),
      );
    }
    return Material(
      color: Colors.white,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: Color(0xFFE0E6EE)),
      ),
      child: InkWell(
        onTap: onOpen,
        child: Padding(padding: const EdgeInsets.all(17), child: _content()),
      ),
    );
  }

  Widget _content() => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        padding: const EdgeInsets.all(12),
        decoration:
            palette?.raised(14) ??
            BoxDecoration(color: tint, borderRadius: BorderRadius.circular(14)),
        child: Icon(icon, color: palette?.link ?? color),
      ),
      const SizedBox(width: 13),
      Expanded(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            correctiveGap(5),
            Text(
              onOpen == null ? disabledLabel ?? description : description,
              style: TextStyle(
                color: palette?.muted ?? AppColors.muted,
                height: 1.35,
              ),
            ),
          ],
        ),
      ),
      if (onOpen != null)
        Padding(
          padding: const EdgeInsets.only(top: 7, left: 3),
          child: Icon(Icons.chevron_right, color: palette?.link),
        ),
    ],
  );
}
