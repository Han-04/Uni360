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

  ({IconData icon, Color color, Color bg, String tag}) _style(bool dark) {
    final lower = '${notification.title} ${notification.message}'.toLowerCase();
    if (lower.contains('overdue') || lower.contains('reminder')) {
      return (
        icon: Icons.warning_amber_rounded,
        color: dark ? const Color(0xFFFCA5A5) : const Color(0xFFDC2626),
        bg: dark ? const Color(0x33EF4444) : const Color(0xFFFEF2F2),
        tag: 'Overdue',
      );
    }
    if (lower.contains('approved')) {
      return (
        icon: Icons.check_circle_outline_rounded,
        color: dark ? const Color(0xFF6EE7B7) : const Color(0xFF059669),
        bg: dark ? const Color(0x3310B981) : const Color(0xFFECFDF5),
        tag: 'Approved',
      );
    }
    if (lower.contains('returned') || lower.contains('changes')) {
      return (
        icon: Icons.undo_rounded,
        color: dark ? const Color(0xFFFCD34D) : const Color(0xFFD97706),
        bg: dark ? const Color(0x33F59E0B) : const Color(0xFFFFFBEB),
        tag: 'Action needed',
      );
    }
    if (lower.contains('rejected')) {
      return (
        icon: Icons.cancel_outlined,
        color: dark ? const Color(0xFFFCA5A5) : const Color(0xFFDC2626),
        bg: dark ? const Color(0x33EF4444) : const Color(0xFFFEF2F2),
        tag: 'Declined',
      );
    }
    if (lower.contains('leave')) {
      return (
        icon: Icons.event_note_outlined,
        color: dark ? const Color(0xFFA5B4FC) : const Color(0xFF4F46E5),
        bg: dark ? const Color(0x334F46E5) : const Color(0xFFEEF2FF),
        tag: 'Leave',
      );
    }
    return (
      icon: Icons.assignment_outlined,
      color: dark ? const Color(0xFF93C5FD) : const Color(0xFF2563EB),
      bg: dark ? const Color(0x333B82F6) : const Color(0xFFEFF6FF),
      tag: 'Task',
    );
  }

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
    final date = malaysiaTime(notification.createdAt);
    final style = _style(palette.dark);
    final subtle = palette.dark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.white.withValues(alpha: 0.56);
    final border = palette.dark
        ? Colors.white.withValues(alpha: 0.1)
        : Colors.white.withValues(alpha: 0.85);

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        toolbarHeight: 60,
        scrolledUnderElevation: 0,
        elevation: 0,
        backgroundColor: Colors.transparent,
        foregroundColor: palette.ink,
        centerTitle: true,
        flexibleSpace: NeomorphicGlassHeaderBackground(palette: palette),
        leading: Padding(
          padding: const EdgeInsets.only(left: 12),
          child: NeomorphicGlassIconSlot(
            palette: palette,
            child: const CurvedBackButton(),
          ),
        ),
        title: Text(
          'Notification',
          style: TextStyle(
            color: palette.ink,
            fontSize: 18,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.3,
          ),
        ),
        actions: [
          NeomorphicAppearanceButton(
            darkAppearance: darkAppearance,
            palette: palette,
          ),
          const SizedBox(width: 14),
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
                      // Category pill + Timestamp
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: style.bg,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(style.icon, size: 15, color: style.color),
                                const SizedBox(width: 6),
                                Text(
                                  style.tag,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: style.color,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${dateLabel(date)} · ${timeLabel(date)} MYT',
                              textAlign: TextAlign.end,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: palette.muted,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // Notification Title
                      Text(
                        notification.title,
                        style: TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                          color: palette.ink,
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Message Body Box
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: subtle,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: border),
                        ),
                        child: SelectableText(
                          notification.message,
                          style: TextStyle(
                            fontSize: 15,
                            height: 1.55,
                            color: palette.ink,
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),

                      // Sender Row
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: subtle,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: border),
                        ),
                        child: Row(
                          children: [
                            NotificationAvatar(
                              notification: notification,
                              palette: palette,
                              radius: 19,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'SENT BY',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.6,
                                      color: palette.muted,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    notification.senderName ?? 'Uni360',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: palette.ink,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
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
        style: TextStyle(
          fontSize: radius <= 12 ? 9.5 : 13,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
