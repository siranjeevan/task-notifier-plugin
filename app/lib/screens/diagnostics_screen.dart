import 'package:flutter/material.dart';
import '../providers/notifier_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/status_badge.dart';

class DiagnosticsScreen extends StatelessWidget {
  const DiagnosticsScreen({
    super.key,
    required this.controller,
  });

  final NotifierController controller;

  @override
  Widget build(BuildContext context) {
    final snap = controller.snapshot;
    final conn = snap.connection;
    final logs = controller.logs;

    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 26, 28, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Diagnostics', style: Theme.of(context).textTheme.headlineSmall),
                    const SizedBox(height: 4),
                    Text(
                      'Local IPC endpoint health, permission state, and structured diagnostic logs.',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: controller.refreshAll,
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('Refresh'),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  _DiagRow(
                    label: 'IPC UNIX Socket',
                    value: conn.socketPath.isEmpty ? 'Not initialized' : conn.socketPath,
                    badge: StatusBadge(
                      label: conn.ipcListening ? 'Listening (0600)' : 'Offline',
                      color: conn.ipcListening ? AppColors.emerald : AppColors.rose,
                    ),
                  ),
                  const Divider(height: 20, color: AppColors.borderSubtle),
                  _DiagRow(
                    label: 'macOS Notification Auth',
                    value: snap.permissionError ?? 'UNUserNotificationCenter status',
                    badge: StatusBadge(
                      label: snap.permissionStatus,
                      color: snap.permissionStatus == 'authorized'
                          ? AppColors.emerald
                          : snap.permissionStatus == 'denied'
                              ? AppColors.rose
                              : AppColors.amber,
                    ),
                  ),
                  const Divider(height: 20, color: AppColors.borderSubtle),
                  _DiagRow(
                    label: 'Antigravity Plugin',
                    value: conn.pluginPath,
                    badge: StatusBadge(
                      label: conn.pluginInstalled ? 'Installed' : 'Missing',
                      color: conn.pluginInstalled ? AppColors.emerald : AppColors.amber,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Recent Diagnostic Events', style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 10),
                    Expanded(
                      child: logs.isEmpty
                          ? const Center(
                              child: Text(
                                'No diagnostic entries logged yet.',
                                style: TextStyle(color: AppColors.textMuted),
                              ),
                            )
                          : ListView.separated(
                              itemCount: logs.length,
                              separatorBuilder: (_, _) =>
                                  const Divider(height: 12, color: AppColors.borderSubtle),
                              itemBuilder: (context, idx) {
                                final entry = logs[idx];
                                final levelColor = switch (entry.level) {
                                  'error' => AppColors.rose,
                                  'warn' => AppColors.amber,
                                  _ => AppColors.sky,
                                };
                                return Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      width: 48,
                                      padding: const EdgeInsets.symmetric(vertical: 2),
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: levelColor.withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        entry.level.toUpperCase(),
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: levelColor,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '[${entry.source}] ${entry.message}',
                                            style: const TextStyle(
                                              fontSize: 12.5,
                                              color: AppColors.textPrimary,
                                            ),
                                          ),
                                          Text(
                                            entry.data != null
                                                ? '${entry.ts} • ${entry.data}'
                                                : entry.ts,
                                            style: const TextStyle(
                                              fontSize: 11,
                                              color: AppColors.textMuted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DiagRow extends StatelessWidget {
  const _DiagRow({
    required this.label,
    required this.value,
    required this.badge,
  });

  final String label;
  final String value;
  final Widget badge;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        badge,
      ],
    );
  }
}
