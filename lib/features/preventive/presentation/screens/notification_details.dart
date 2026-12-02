import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/neomorphic_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/curved_back_button.dart';
import '../../data/assigned_work_repository.dart';
import '../../data/preventive_alert_repository.dart';

class NotificationDetails extends StatelessWidget {
  const NotificationDetails({
    super.key,
    required this.notification,
    required this.darkAppearance,
  });

  final PreventiveAlert notification;
  final ValueNotifier<bool> darkAppearance;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: darkAppearance,
    builder: (context, dark, _) {
      final palette = NeomorphicPalette(dark);
      return Theme(
        data: palette.applyTo(buildWorkerTheme(Theme.of(context))),
        child: Builder(builder: (context) => _details(context, palette)),
      );
    },
  );

  Widget _details(BuildContext context, NeomorphicPalette palette) {
    final theme = Theme.of(context);
    final date = malaysiaTime(notification.createdAt);
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: palette.ink,
        centerTitle: true,
        leading: const CurvedBackButton(),
        title: const Text('Notification'),
        actions: [
          NeomorphicAppearanceButton(
            darkAppearance: darkAppearance,
            palette: palette,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          NeomorphicBackdrop(palette: palette),
          SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
              children: [
                NeomorphicPanel(
                  palette: palette,
                  prominent: true,
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          NotificationAvatar(
                            notification: notification,
                            palette: palette,
                            radius: 23,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  notification.senderName ?? 'Uni360',
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  '${dateLabel(date)} · ${timeLabel(date)} MYT',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: palette.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      Divider(
                        height: 30,
                        color: palette.muted.withValues(alpha: .25),
                      ),
                      Text(
                        notification.title,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 12),
                      SelectableText(
                        notification.message,
                        style: theme.textTheme.bodyLarge?.copyWith(height: 1.5),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class NotificationAvatar extends StatelessWidget {
  const NotificationAvatar({
    super.key,
    required this.notification,
    required this.palette,
    this.radius = 18,
  });

  final PreventiveAlert notification;
  final NeomorphicPalette palette;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final initials = (notification.senderName ?? 'Uni360')
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .take(2)
        .map((part) => part.characters.first.toUpperCase())
        .join();
    final photo = notification.senderPhotoUrl;
    return CircleAvatar(
      radius: radius,
      backgroundColor: palette.dark
          ? const Color(0xFF3B5481)
          : WorkerColors.tint,
      foregroundColor: palette.link,
      foregroundImage: photo == null ? null : NetworkImage(photo),
      onForegroundImageError: photo == null ? null : (_, _) {},
      child: Text(
        initials,
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
    );
  }
}
