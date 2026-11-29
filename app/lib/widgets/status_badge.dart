import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

class StatusBadge extends StatelessWidget {
  const StatusBadge({
    super.key,
    required this.label,
    required this.color,
    this.icon,
  });

  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

StatusBadge eventTypeBadge(String eventType) {
  return switch (eventType) {
    'task.completed' => const StatusBadge(
        label: 'Completed',
        color: AppColors.emerald,
        icon: Icons.check_circle_outline_rounded,
      ),
    'task.failed' => const StatusBadge(
        label: 'Stopped',
        color: AppColors.rose,
        icon: Icons.error_outline_rounded,
      ),
    'agent.input_required' => const StatusBadge(
        label: 'Input Required',
        color: AppColors.amber,
        icon: Icons.help_outline_rounded,
      ),
    'agent.approval_required' => const StatusBadge(
        label: 'Approval Required',
        color: AppColors.violetSoft,
        icon: Icons.verified_user_outlined,
      ),
    _ => const StatusBadge(
        label: 'Event',
        color: AppColors.sky,
        icon: Icons.bolt_rounded,
      ),
  };
}

StatusBadge deliveryStatusBadge(String status) {
  return switch (status) {
    'delivered' => const StatusBadge(label: 'Delivered', color: AppColors.emerald),
    'permission_denied' => const StatusBadge(label: 'Permission Denied', color: AppColors.rose),
    'monitoring_paused' => const StatusBadge(label: 'Paused', color: AppColors.textMuted),
    'suppressed' => const StatusBadge(label: 'Suppressed', color: AppColors.amber),
    'failed' => const StatusBadge(label: 'Failed', color: AppColors.rose),
    _ => const StatusBadge(label: 'Pending', color: AppColors.sky),
  };
}
