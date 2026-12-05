import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/assigned_work_repository.dart';

class AssignedWorkStatusBadge extends StatelessWidget {
  const AssignedWorkStatusBadge({super.key, required this.status});

  final AssignedWorkStatus status;

  @override
  Widget build(BuildContext context) {
    final (ink, background) = switch (status) {
      AssignedWorkStatus.assigned => (WorkerColors.deepBlue, WorkerColors.tint),
      AssignedWorkStatus.overdue => (
        const Color(0xFF9C2525),
        const Color(0xFFFFE4E4),
      ),
      AssignedWorkStatus.inProgress => (
        const Color(0xFF825000),
        const Color(0xFFFFEECF),
      ),
      AssignedWorkStatus.submitted => (
        const Color(0xFF5936A9),
        const Color(0xFFF1E9FF),
      ),
      AssignedWorkStatus.completed => (
        const Color(0xFF146345),
        const Color(0xFFDDF6E9),
      ),
    };
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: background,
        shape: const StadiumBorder(),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Text(
          status.label,
          style: TextStyle(
            color: ink,
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
