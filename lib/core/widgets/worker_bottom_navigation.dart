import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../theme/neomorphic_theme.dart';

class WorkerDestination {
  const WorkerDestination(
    this.label,
    this.icon, {
    this.unread = false,
    this.art,
  });

  final String label;
  final IconData icon;
  final bool unread;
  final Widget? art;
}

class WorkerBottomNavigation extends StatelessWidget {
  const WorkerBottomNavigation({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onDestinationSelected,
    this.centerAction,
    this.accent = WorkerColors.deepBlue,
    this.useGradientSelection = false,
  });

  final List<WorkerDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final VoidCallback? centerAction;
  final Color accent;
  final bool useGradientSelection;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    minimum: const EdgeInsets.fromLTRB(12, 0, 12, 8),
    child: DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(36),
        boxShadow: const [
          BoxShadow(
            color: Color(0x26192D48),
            blurRadius: 22,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(36),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xCFFFFFFF), Color(0xADDBE5F5)],
              ),
              border: Border.all(color: const Color(0xCFFFFFFF)),
              borderRadius: BorderRadius.circular(36),
            ),
            child: Material(
              color: Colors.transparent,
              child: SizedBox(
                height: 72,
                child: Row(
                  children: [
                    for (
                      var index = 0;
                      index < destinations.length;
                      index++
                    ) ...[
                      if (centerAction case final report?
                          when index == destinations.length ~/ 2)
                        _reportSlot(report),
                      _tab(context, index, destinations[index]),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _reportSlot(VoidCallback report) => Expanded(
    child: Tooltip(
      message: 'Report an incident',
      child: InkWell(
        onTap: report,
        child: const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircleAvatar(
                radius: 19,
                backgroundColor: WorkerColors.blue,
                foregroundColor: Colors.white,
                child: Icon(Icons.add_rounded, size: 25),
              ),
              SizedBox(height: 3),
              Text(
                'Report',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: WorkerColors.deepBlue,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _tab(BuildContext context, int index, WorkerDestination destination) {
    final selected = selectedIndex == index;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 200);
    final color = selected
        ? (useGradientSelection ? Colors.white : accent)
        : AppColors.navy;
    void select() => onDestinationSelected(index);
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: destination.unread
            ? '${destination.label}, unread notifications'
            : destination.label,
        onTap: select,
        child: ExcludeSemantics(
          child: InkWell(
            onTap: select,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: AnimatedContainer(
                  duration: duration,
                  curve: Curves.easeOutCubic,
                  width: useGradientSelection ? double.infinity : null,
                  constraints: const BoxConstraints(
                    minWidth: 60,
                    minHeight: 55,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 6,
                  ),
                  decoration: useGradientSelection
                      ? BoxDecoration(
                          borderRadius: BorderRadius.circular(24),
                          gradient: selected
                              ? NeomorphicPalette.blueGradient
                              : null,
                          border: Border.all(
                            color: selected
                                ? Colors.white.withValues(alpha: 0.34)
                                : Colors.transparent,
                          ),
                          boxShadow: selected
                              ? const [
                                  BoxShadow(
                                    color: Color(0x4D1D4ED8),
                                    blurRadius: 12,
                                    offset: Offset(0, 4),
                                  ),
                                ]
                              : const [],
                        )
                      : ShapeDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: selected
                                ? const [Color(0x88A1B7E4), Color(0xDCFFFFFF)]
                                : const [
                                    Colors.transparent,
                                    Colors.transparent,
                                  ],
                          ),
                          shape: StadiumBorder(
                            side: BorderSide(
                              color: selected
                                  ? const Color(0x688195BB)
                                  : Colors.transparent,
                            ),
                          ),
                        ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Badge(
                        isLabelVisible: destination.unread,
                        child:
                            destination.art ??
                            Icon(destination.icon, size: 22, color: color),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        destination.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: color,
                          fontSize: 11,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
