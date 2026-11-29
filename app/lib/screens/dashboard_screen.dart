import 'package:flutter/material.dart';
import '../models/notifier_models.dart';
import '../providers/notifier_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/status_badge.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({
    super.key,
    required this.controller,
  });

  final NotifierController controller;

  @override
  Widget build(BuildContext context) {
    final snap = controller.snapshot;
    final prefs = snap.preferences;
    final conn = snap.connection;
    final stats = snap.stats;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(28, 26, 28, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Dashboard', style: Theme.of(context).textTheme.headlineSmall),
                    const SizedBox(height: 4),
                    Text(
                      'Real-time Antigravity agent lifecycle monitor and macOS notification bridge.',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => controller.sendTestNotification(kind: 'completion'),
                icon: const Icon(Icons.notifications_none_rounded, size: 16),
                label: const Text('Test Alert'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.textPrimary,
                  side: const BorderSide(color: AppColors.borderSubtle),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                ),
              ),
              const SizedBox(width: 10),
              FilledButton.icon(
                onPressed: () => controller.toggleMonitoring(!prefs.monitoringEnabled),
                icon: Icon(
                  prefs.monitoringEnabled ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  size: 16,
                ),
                label: Text(prefs.monitoringEnabled ? 'Pause' : 'Resume'),
                style: FilledButton.styleFrom(
                  backgroundColor: prefs.monitoringEnabled ? AppColors.bgElevated : AppColors.violetDeep,
                  foregroundColor: AppColors.textPrimary,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                ),
              ),
            ],
          ),
          if (snap.permissionStatus == 'denied' || snap.permissionStatus == 'not_determined') ...[
            const SizedBox(height: 18),
            _PermissionWarningBanner(
              permissionStatus: snap.permissionStatus,
              errorText: snap.permissionError,
              onRequest: controller.requestNotificationPermission,
              onOpenSettings: controller.openNotificationSettings,
            ),
          ],
          if (!conn.pluginInstalled) ...[
            const SizedBox(height: 14),
            _PluginSetupBanner(
              pluginPath: conn.pluginPath,
              onGoToSettings: () => controller.setActiveSection(AppSection.settings),
            ),
          ],
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: _StatusOverviewCard(
                  title: 'Monitoring Status',
                  value: prefs.monitoringEnabled ? 'Active' : 'Paused',
                  subtitle: conn.ipcListening
                      ? 'Local UNIX socket listening (${conn.socketPath.split('/').last})'
                      : (conn.socketError ?? 'IPC listener initializing'),
                  accent: prefs.monitoringEnabled && conn.ipcListening
                      ? AppColors.emerald
                      : AppColors.amber,
                  icon: prefs.monitoringEnabled
                      ? Icons.radar_rounded
                      : Icons.pause_circle_outline_rounded,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: _StatusOverviewCard(
                  title: 'Antigravity Connection',
                  value: _connectionTitle(conn),
                  subtitle: _connectionSubtitle(conn),
                  accent: conn.connected
                      ? AppColors.violetPrimary
                      : conn.ideRunning
                          ? AppColors.sky
                          : AppColors.textMuted,
                  icon: Icons.hub_outlined,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _MetricCard(
                  label: 'Total Completed Tasks',
                  value: '${stats.totalCompleted}',
                  icon: Icons.task_alt_rounded,
                  color: AppColors.emerald,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: _MetricCard(
                  label: 'Input Required Events',
                  value: '${stats.totalActionRequired}',
                  icon: Icons.touch_app_outlined,
                  color: AppColors.amber,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: _MetricCard(
                  label: "Today's Notifications",
                  value: '${stats.todayCount}',
                  icon: Icons.today_rounded,
                  color: AppColors.violetSoft,
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text('Recent Notification Activity', style: Theme.of(context).textTheme.titleMedium),
                      const Spacer(),
                      TextButton(
                        onPressed: () => controller.setActiveSection(AppSection.history),
                        child: const Text('View all'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (snap.recentHistory.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 28),
                      child: Center(
                        child: Column(
                          children: [
                            Icon(Icons.notifications_paused_outlined, size: 28, color: AppColors.textMuted),
                            SizedBox(height: 8),
                            Text(
                              'No Antigravity lifecycle notifications recorded yet.',
                              style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
                            ),
                            SizedBox(height: 4),
                            Text(
                              'Events appear here automatically when an Antigravity agent stops or asks for input.',
                              style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    Column(
                      children: snap.recentHistory.take(6).map((record) {
                        return _RecentActivityRow(record: record);
                      }).toList(),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _connectionTitle(ConnectionStatus conn) {
    return switch (conn.state) {
      'connected' => conn.waitingForUserInput ? 'Awaiting Your Input' : 'Connected',
      'ide_running_awaiting_event' => 'IDE Running (Ready)',
      'plugin_not_installed' => 'Plugin Setup Needed',
      'bridge_offline' => 'Bridge Offline',
      _ => 'Waiting for IDE',
    };
  }

  String _connectionSubtitle(ConnectionStatus conn) {
    if (conn.lastEventTimestamp != null && conn.connected) {
      return 'Surface: ${conn.connectedSurface.toUpperCase()} • Auto-reconnects on IDE restart';
    }
    if (conn.ideRunning && conn.pluginInstalled) {
      return 'Antigravity detected; listening for next hook event';
    }
    if (!conn.pluginInstalled) {
      return 'Install the task-notifier plugin to receive IDE hooks';
    }
    return 'Start a task in Antigravity IDE or CLI to verify live link';
  }
}

class _PermissionWarningBanner extends StatelessWidget {
  const _PermissionWarningBanner({
    required this.permissionStatus,
    this.errorText,
    required this.onRequest,
    required this.onOpenSettings,
  });

  final String permissionStatus;
  final String? errorText;
  final VoidCallback onRequest;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final isDenied = permissionStatus == 'denied';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: (isDenied ? AppColors.rose : AppColors.amber).withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: (isDenied ? AppColors.rose : AppColors.amber).withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        children: [
          Icon(
            isDenied ? Icons.notifications_off_outlined : Icons.notifications_active_outlined,
            color: isDenied ? AppColors.rose : AppColors.amber,
            size: 20,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isDenied
                      ? 'macOS Notification Permission Denied'
                      : 'Enable macOS Notification Permission',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  errorText ??
                      'Native macOS banners require notification permission. Delivery will fail until granted.',
                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          if (isDenied)
            OutlinedButton(
              onPressed: onOpenSettings,
              child: const Text('System Settings'),
            )
          else
            FilledButton(
              onPressed: onRequest,
              style: FilledButton.styleFrom(backgroundColor: AppColors.violetDeep),
              child: const Text('Allow Notifications'),
            ),
        ],
      ),
    );
  }
}

class _PluginSetupBanner extends StatelessWidget {
  const _PluginSetupBanner({
    required this.pluginPath,
    required this.onGoToSettings,
  });

  final String pluginPath;
  final VoidCallback onGoToSettings;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.violetDeep.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.violetPrimary.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          const Icon(Icons.extension_outlined, color: AppColors.violetSoft, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Antigravity Plugin Not Installed Globally',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                ),
                const SizedBox(height: 2),
                Text(
                  'Expected at $pluginPath (or workspace .agents/plugins/task-notifier).',
                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          OutlinedButton(
            onPressed: onGoToSettings,
            child: const Text('Configure Plugin'),
          ),
        ],
      ),
    );
  }
}

class _StatusOverviewCard extends StatelessWidget {
  const _StatusOverviewCard({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.accent,
    required this.icon,
  });

  final String title;
  final String value;
  final String subtitle;
  final Color accent;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: accent, size: 20),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
                  const SizedBox(height: 2),
                  Text(
                    value,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 16, color: color),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    label,
                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              value,
              style: const TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RecentActivityRow extends StatelessWidget {
  const _RecentActivityRow({required this.record});

  final NotificationRecord record;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(
        border: Border(
          top: BorderSide(color: AppColors.borderSubtle, width: 0.8),
        ),
      ),
      child: Row(
        children: [
          eventTypeBadge(record.eventType),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${record.workspaceName} • ${record.title}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  record.message,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          deliveryStatusBadge(record.deliveryStatus),
          const SizedBox(width: 12),
          Text(
            _formatTimestamp(record.timestampEpochMs),
            style: const TextStyle(
              fontSize: 11.5,
              color: AppColors.textMuted,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  String _formatTimestamp(int epochMs) {
    if (epochMs <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(epochMs).toLocal();
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }
}
