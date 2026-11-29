import 'package:flutter/material.dart';
import '../models/notifier_models.dart';
import '../providers/notifier_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/status_badge.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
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

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(28, 26, 28, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Settings', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 4),
          Text(
            'Configure background behavior, macOS notification sounds, and local privacy controls.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 22),

          // General Section
          _SettingsSection(
            title: 'General',
            subtitle: 'Lifecycle, menu bar, and Antigravity plugin integration.',
            children: [
              _SwitchTile(
                title: 'Enable background monitoring',
                subtitle: 'Keep listening on the local UNIX socket when the dashboard window is closed.',
                value: prefs.backgroundMonitoringEnabled,
                onChanged: (v) => controller.updatePreferences(
                  prefs.copyWith(backgroundMonitoringEnabled: v),
                ),
              ),
              _SwitchTile(
                title: 'Start monitoring automatically',
                subtitle: 'Activate notification delivery immediately when the app launches.',
                value: prefs.startMonitoringAutomatically,
                onChanged: (v) => controller.updatePreferences(
                  prefs.copyWith(startMonitoringAutomatically: v),
                ),
              ),
              _SwitchTile(
                title: 'Show menu bar icon',
                subtitle: 'Display quick status and pause/resume controls in the macOS menu bar.',
                value: prefs.showMenuBarIcon,
                onChanged: (v) => controller.updatePreferences(
                  prefs.copyWith(showMenuBarIcon: v),
                ),
              ),
              _SwitchTile(
                title: 'Launch at login',
                subtitle: login.requiresApproval
                    ? 'Requires approval in macOS System Settings > General > Login Items.'
                    : 'Automatically start Antigravity Task Notifier when you sign in to macOS.',
                value: login.enabled,
                onChanged: login.supported ? controller.setLaunchAtLogin : null,
              ),
              const Divider(height: 24, color: AppColors.borderSubtle),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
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
                              label: conn.pluginInstalled ? 'Installed' : 'Not Installed',
                              color: conn.pluginInstalled ? AppColors.emerald : AppColors.amber,
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          conn.pluginPath,
                          style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  OutlinedButton.icon(
                    onPressed: () => controller.installLocalPlugin('bundled'),
                    icon: const Icon(Icons.extension_outlined, size: 16),
                    label: Text(conn.pluginInstalled ? 'Reinstall Plugin' : 'Install Plugin'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Task Completion Section
          _SettingsSection(
            title: 'Task Completion',
            subtitle: 'Triggered when Antigravity fires a genuine Stop lifecycle hook.',
            children: [
              _SwitchTile(
                title: 'Enable completion notifications',
                subtitle: 'Notify when an agent finishes its execution loop (ignores manual cancellations).',
                value: prefs.completionNotificationsEnabled,
                onChanged: (v) => controller.updatePreferences(
                  prefs.copyWith(completionNotificationsEnabled: v),
                ),
              ),
              _SwitchTile(
                title: 'Show sanitized task preview',
                subtitle: 'Include a short 80-character summary of the task prompt in the banner.',
                value: prefs.notificationPreviewEnabled,
                onChanged: (v) => controller.updatePreferences(
                  prefs.copyWith(notificationPreviewEnabled: v),
                ),
              ),
              _SoundSelectorBlock(
                title: 'Completion notification sound',
                value: prefs.completionSound,
                onSelect: (sound) {
                  controller.previewSound(sound);
                  controller.updatePreferences(prefs.copyWith(completionSound: sound));
                },
                onPickCustom: () => controller.pickCustomSound(forActionRequired: false),
                onTestBanner: () => controller.sendTestNotification(kind: 'completion'),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Action Required Section
          _SettingsSection(
            title: 'Action Required',
            subtitle: 'Triggered when an agent pauses on supported user-input or permission tools.',
            children: [
              _SwitchTile(
                title: 'Enable input-required notifications',
                subtitle: 'Notify when an agent invokes ask_question and waits for your response.',
                value: prefs.inputRequiredNotificationsEnabled,
                onChanged: (v) => controller.updatePreferences(
                  prefs.copyWith(inputRequiredNotificationsEnabled: v),
                ),
              ),
              _SwitchTile(
                title: 'Enable approval notifications',
                subtitle: 'Notify when an agent invokes ask_permission for scoped resource approval.',
                value: prefs.approvalNotificationsEnabled,
                onChanged: (v) => controller.updatePreferences(
                  prefs.copyWith(approvalNotificationsEnabled: v),
                ),
              ),
              _SoundSelectorBlock(
                title: 'Action-required notification sound',
                value: prefs.actionRequiredSound,
                onSelect: (sound) {
                  controller.previewSound(sound);
                  controller.updatePreferences(prefs.copyWith(actionRequiredSound: sound));
                },
                onPickCustom: () => controller.pickCustomSound(forActionRequired: true),
                onTestBanner: () => controller.sendTestNotification(kind: 'action_required'),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.bgElevated,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.borderSubtle),
                ),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline_rounded, size: 16, color: AppColors.violetSoft),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Antigravity IDE 2.9.0 hook compatibility: Official hooks support ask_question and ask_permission via PreToolUse. Implicit shell/file permission prompts (Ask vs. Allow) are not exposed in PreToolUse payloads, so general tool calls are intentionally not classified as approval requests to prevent false positives.',
                        style: TextStyle(fontSize: 12, color: AppColors.textSecondary, height: 1.4),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Privacy Section
          _SettingsSection(
            title: 'Privacy',
            subtitle: 'Zero telemetry, zero cloud sync, strict local-only IPC and SQLite storage.',
            children: [
              const Row(
                children: [
                  StatusBadge(
                    label: 'Local-Only Processing Active',
                    color: AppColors.emerald,
                    icon: Icons.verified_user_outlined,
                  ),
                  SizedBox(width: 10),
                  StatusBadge(
                    label: 'No Network Listeners',
                    color: AppColors.violetSoft,
                    icon: Icons.wifi_off_rounded,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.bgElevated,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.borderSubtle),
                ),
                child: const Text(
                  'Stored locally: event ID, event type, workspace folder name, model name, optional 80-char sanitized preview, timestamp, duration, and macOS delivery status.\n'
                  'Never collected or stored: source code files, full agent prompts, conversation transcripts, credentials, or external telemetry.',
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary, height: 1.5),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: controller.exportHistory,
                    icon: const Icon(Icons.download_outlined, size: 16),
                    label: const Text('Export Local History'),
                  ),
                  const SizedBox(width: 12),
                  OutlinedButton.icon(
                    onPressed: () => _confirmClearHistory(context),
                    icon: const Icon(Icons.delete_outline_rounded, size: 16, color: AppColors.rose),
                    label: const Text(
                      'Clear Notification History',
                      style: TextStyle(color: AppColors.rose),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: AppColors.rose.withValues(alpha: 0.4)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _confirmClearHistory(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.bgSurface,
        title: const Text('Clear Notification History?'),
        content: const Text(
          'This permanently deletes all local notification records from SQLite on this Mac.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(backgroundColor: AppColors.rose),
            child: const Text('Clear History'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await controller.clearHistory();
    }
  }
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({
    required this.title,
    required this.subtitle,
    required this.children,
  });

  final String title;
  final String subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 3),
            Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 14),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _SwitchTile extends StatelessWidget {
  const _SwitchTile({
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
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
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

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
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
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isCustom
                          ? 'Active: Custom file ($value) — click any sound below to audition'
                          : 'Active: $value (${NotifierPreferences.soundDescriptions[value] ?? 'System sound'}) — click any chip to hear it',
                      style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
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
      ),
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
