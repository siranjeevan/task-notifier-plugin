import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../models/notifier_models.dart';
import '../providers/notifier_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/status_badge.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.controller,
  });

  final NotifierController controller;

  @override
  Widget build(BuildContext context) {
    final snap = controller.snapshot;
    final prefs = snap.preferences;
    final conn = snap.connection;
    final login = snap.launchAtLogin;
    final isWindows = defaultTargetPlatform == TargetPlatform.windows;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(26, 22, 26, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top Header
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.asset(
                  'assets/images/app_icon.png',
                  width: 40,
                  height: 40,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Antigravity Task Notifier',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 2),
                    const Row(
                      children: [
                        Icon(Icons.lock_outline_rounded, size: 12, color: AppColors.violetSoft),
                        SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            'Local-only • No notification history stored',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                          ),
                        ),
                      ],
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
            const SizedBox(height: 16),
            _PermissionBanner(
              permissionStatus: snap.permissionStatus,
              errorText: snap.permissionError,
              onRequest: controller.requestNotificationPermission,
              onOpenSettings: controller.openNotificationSettings,
            ),
          ],

          if (!conn.pluginInstalled) ...[
            const SizedBox(height: 12),
            _PluginBanner(
              onInstall: () => controller.installLocalPlugin('bundled'),
            ),
          ],

          const SizedBox(height: 18),

          // Live Status Strip
          Row(
            children: [
              Expanded(
                child: _StatusTile(
                  label: 'Monitoring',
                  value: prefs.monitoringEnabled ? 'Active' : 'Paused',
                  color: prefs.monitoringEnabled && conn.ipcListening ? AppColors.emerald : AppColors.amber,
                  icon: prefs.monitoringEnabled ? Icons.radar_rounded : Icons.pause_circle_outline_rounded,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _StatusTile(
                  label: 'Antigravity',
                  value: _connectionLabel(conn),
                  color: conn.connected
                      ? AppColors.violetSoft
                      : conn.ideRunning
                          ? AppColors.sky
                          : AppColors.textMuted,
                  icon: Icons.hub_outlined,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Notification & App Toggles
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Notifications', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 10),
                  _ToggleRow(
                    title: 'Task completion alerts',
                    subtitle: 'Notify when an Antigravity agent finishes a task.',
                    value: prefs.completionNotificationsEnabled,
                    onChanged: (v) => controller.updatePreferences(
                      prefs.copyWith(completionNotificationsEnabled: v),
                    ),
                  ),
                  _ToggleRow(
                    title: 'Action-required & approval alerts',
                    subtitle: 'Notify when an agent pauses on ask_question or ask_permission.',
                    value: prefs.inputRequiredNotificationsEnabled,
                    onChanged: (v) => controller.updatePreferences(
                      prefs.copyWith(
                        inputRequiredNotificationsEnabled: v,
                        approvalNotificationsEnabled: v,
                      ),
                    ),
                  ),
                  _ToggleRow(
                    title: 'Show task prompt preview',
                    subtitle: 'Include a short 80-character summary in the banner.',
                    value: prefs.notificationPreviewEnabled,
                    onChanged: (v) => controller.updatePreferences(
                      prefs.copyWith(notificationPreviewEnabled: v),
                    ),
                  ),
                  const Divider(height: 22, color: AppColors.borderSubtle),
                  _ToggleRow(
                    title: 'Launch at login',
                    subtitle: isWindows
                        ? 'Start automatically when you sign in to Windows.'
                        : login.requiresApproval
                            ? 'Approve in macOS System Settings > General > Login Items.'
                            : 'Start automatically when you log in to macOS.',
                    value: login.enabled,
                    onChanged: login.supported ? controller.setLaunchAtLogin : null,
                  ),
                  _ToggleRow(
                    title: isWindows ? 'Start silently in background' : 'Start silently in menu bar',
                    subtitle: isWindows
                        ? 'Stay hidden at launch/login; open from Start Menu or system tray when needed.'
                        : 'Stay hidden in the menu bar at launch/login; open via menu bar icon when needed.',
                    value: prefs.startInBackground,
                    onChanged: (v) => controller.updatePreferences(
                      prefs.copyWith(startInBackground: v),
                    ),
                  ),
                  _ToggleRow(
                    title: isWindows ? 'Run in background when closed' : 'Run in menu bar when closed',
                    subtitle: isWindows
                        ? 'Keep listening in the background after closing this window.'
                        : 'Keep listening in the background after closing this window or pressing Cmd+Q.',
                    value: prefs.backgroundMonitoringEnabled,
                    onChanged: (v) => controller.updatePreferences(
                      prefs.copyWith(backgroundMonitoringEnabled: v),
                    ),
                  ),
                  _ToggleRow(
                    title: isWindows ? 'Show system tray icon' : 'Show menu bar icon',
                    subtitle: isWindows
                        ? 'Quick pause, resume, and test access from the Windows system tray.'
                        : 'Quick pause, resume, and test access from the macOS menu bar.',
                    value: prefs.showMenuBarIcon,
                    onChanged: (v) => controller.updatePreferences(
                      prefs.copyWith(showMenuBarIcon: v),
                    ),
                  ),
                  const Divider(height: 22, color: AppColors.borderSubtle),
                  Row(
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            const Text(
                              'Antigravity Plugin',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(width: 8),
                            StatusBadge(
                              label: conn.pluginInstalled ? 'Installed' : 'Missing',
                              color: conn.pluginInstalled ? AppColors.emerald : AppColors.amber,
                            ),
                          ],
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => controller.installLocalPlugin('bundled'),
                        icon: const Icon(Icons.extension_outlined, size: 15),
                        label: Text(conn.pluginInstalled ? 'Reinstall Plugin' : 'Install Plugin'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Sound Chooser Card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Notification Sounds', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 3),
                  Text(
                    isWindows
                        ? 'Click any sound chip to hear it immediately, or pick your own .wav file.'
                        : 'Click any sound chip to hear it immediately, or pick your own .aiff / .wav / .caf file.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 14),
                  _SoundSelectorBlock(
                    title: 'Task Completed Sound',
                    value: prefs.completionSound,
                    onSelect: (sound) {
                      controller.previewSound(sound);
                      controller.updatePreferences(prefs.copyWith(completionSound: sound));
                    },
                    onPickCustom: () => controller.pickCustomSound(forActionRequired: false),
                    onTestBanner: () => controller.sendTestNotification(kind: 'completion'),
                  ),
                  const Divider(height: 24, color: AppColors.borderSubtle),
                  _SoundSelectorBlock(
                    title: 'Action Required Sound',
                    value: prefs.actionRequiredSound,
                    onSelect: (sound) {
                      controller.previewSound(sound);
                      controller.updatePreferences(prefs.copyWith(actionRequiredSound: sound));
                    },
                    onPickCustom: () => controller.pickCustomSound(forActionRequired: true),
                    onTestBanner: () => controller.sendTestNotification(kind: 'action_required'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _connectionLabel(ConnectionStatus conn) {
    return switch (conn.state) {
      'connected' => conn.waitingForUserInput ? 'Awaiting Input' : 'Connected',
      'ide_running_awaiting_event' => 'IDE Running (Ready)',
      'plugin_not_installed' => 'Plugin Needed',
      'bridge_offline' => 'Bridge Offline',
      _ => 'Waiting for IDE',
    };
  }
}

class _PermissionBanner extends StatelessWidget {
  const _PermissionBanner({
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
    final color = isDenied ? AppColors.rose : AppColors.amber;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(
            isDenied ? Icons.notifications_off_outlined : Icons.notifications_active_outlined,
            color: color,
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
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                ),
                const SizedBox(height: 2),
                Text(
                  errorText ?? 'Allow notifications so macOS can display banners and play sounds.',
                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          if (isDenied)
            OutlinedButton(onPressed: onOpenSettings, child: const Text('System Settings'))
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

class _PluginBanner extends StatelessWidget {
  const _PluginBanner({required this.onInstall});

  final VoidCallback onInstall;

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
          const Expanded(
            child: Text(
              'Install the bundled Antigravity plugin to receive live IDE notifications.',
              style: TextStyle(fontSize: 12.5, color: AppColors.textPrimary),
            ),
          ),
          const SizedBox(width: 12),
          FilledButton(
            onPressed: onInstall,
            style: FilledButton.styleFrom(backgroundColor: AppColors.violetDeep),
            child: const Text('Install Plugin'),
          ),
        ],
      ),
    );
  }
}

class _StatusTile extends StatelessWidget {
  const _StatusTile({
    required this.label,
    required this.value,
    required this.color,
    required this.icon,
  });

  final String label;
  final String value;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, color: color, size: 18),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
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

class _ToggleRow extends StatelessWidget {
  const _ToggleRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: AppColors.textPrimary),
                ),
                const SizedBox(height: 2),
                Text(subtitle, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

class _SoundSelectorBlock extends StatelessWidget {
  const _SoundSelectorBlock({
    required this.title,
    required this.value,
    required this.onSelect,
    required this.onPickCustom,
    required this.onTestBanner,
  });

  final String title;
  final String value;
  final ValueChanged<String> onSelect;
  final VoidCallback onPickCustom;
  final VoidCallback onTestBanner;

  @override
  Widget build(BuildContext context) {
    final isCustom = !NotifierPreferences.availableSounds.contains(value);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: AppColors.textPrimary),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    isCustom
                        ? 'Selected: Custom ($value)'
                        : 'Selected: $value · ${NotifierPreferences.soundDescriptions[value] ?? 'System'}',
                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                ],
              ),
            ),
            OutlinedButton.icon(
              onPressed: onPickCustom,
              icon: const Icon(Icons.audio_file_outlined, size: 15),
              label: const Text('Custom File…'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.textPrimary,
                side: const BorderSide(color: AppColors.borderSubtle),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              ),
            ),
            const SizedBox(width: 8),
            TextButton.icon(
              onPressed: onTestBanner,
              icon: const Icon(Icons.notifications_none_rounded, size: 15),
              label: const Text('Test Banner'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final sound in NotifierPreferences.availableSounds)
              _SoundChip(
                label: sound,
                description: NotifierPreferences.soundDescriptions[sound],
                selected: value == sound,
                onTap: () => onSelect(sound),
              ),
            if (isCustom)
              _SoundChip(
                label: value,
                description: 'Custom',
                selected: true,
                onTap: () => onSelect(value),
              ),
          ],
        ),
      ],
    );
  }
}

class _SoundChip extends StatelessWidget {
  const _SoundChip({
    required this.label,
    this.description,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String? description;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.violetDeep.withValues(alpha: 0.24) : AppColors.bgElevated,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected ? AppColors.violetPrimary : AppColors.borderSubtle,
              width: selected ? 1.3 : 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                label == 'None'
                    ? Icons.volume_off_rounded
                    : selected
                        ? Icons.volume_up_rounded
                        : Icons.music_note_rounded,
                size: 13.5,
                color: selected ? AppColors.violetSoft : AppColors.textMuted,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? AppColors.textPrimary : AppColors.textSecondary,
                ),
              ),
              if (description != null) ...[
                const SizedBox(width: 5),
                Text(
                  '· $description',
                  style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
