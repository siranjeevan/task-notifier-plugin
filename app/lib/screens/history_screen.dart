import 'package:flutter/material.dart';
import '../models/notifier_models.dart';
import '../providers/notifier_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/status_badge.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({
    super.key,
    required this.controller,
  });

  final NotifierController controller;

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  late final TextEditingController _searchController;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(text: widget.controller.searchQuery);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final records = widget.controller.history;
    final activeFilter = widget.controller.historyFilter;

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
                    Text('Notification History', style: Theme.of(context).textTheme.headlineSmall),
                    const SizedBox(height: 4),
                    Text(
                      'Local SQLite log of Antigravity task completions and input-required events.',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: widget.controller.exportHistory,
                icon: const Icon(Icons.download_outlined, size: 16),
                label: const Text('Export JSON'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.textPrimary,
                  side: const BorderSide(color: AppColors.borderSubtle),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  onChanged: widget.controller.setSearchQuery,
                  decoration: InputDecoration(
                    hintText: 'Search by workspace, title, or message...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 18, color: AppColors.textMuted),
                    suffixIcon: _searchController.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close_rounded, size: 16),
                            onPressed: () {
                              _searchController.clear();
                              widget.controller.setSearchQuery('');
                            },
                          )
                        : null,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              SegmentedButton<HistoryFilter>(
                segments: const [
                  ButtonSegment(value: HistoryFilter.all, label: Text('All')),
                  ButtonSegment(value: HistoryFilter.completed, label: Text('Completed')),
                  ButtonSegment(value: HistoryFilter.actionRequired, label: Text('Action Required')),
                ],
                selected: {activeFilter},
                onSelectionChanged: (sel) {
                  if (sel.isNotEmpty) {
                    widget.controller.setHistoryFilter(sel.first);
                  }
                },
                style: ButtonStyle(
                  backgroundColor: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.selected)) {
                      return AppColors.violetDeep.withValues(alpha: 0.25);
                    }
                    return AppColors.bgSurface;
                  }),
                  foregroundColor: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.selected)) {
                      return AppColors.violetSoft;
                    }
                    return AppColors.textSecondary;
                  }),
                  side: WidgetStateProperty.all(const BorderSide(color: AppColors.borderSubtle)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: records.isEmpty
                ? const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.inbox_outlined, size: 34, color: AppColors.textMuted),
                        SizedBox(height: 10),
                        Text(
                          'No matching notifications found',
                          style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  )
                : ListView.separated(
                    itemCount: records.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) => _HistoryCard(record: records[index]),
                  ),
          ),
        ],
      ),
    );
  }
}

class _HistoryCard extends StatelessWidget {
  const _HistoryCard({required this.record});

  final NotificationRecord record;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                eventTypeBadge(record.eventType),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.bgElevated,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    record.workspaceName,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                if (record.taskPreview != null && record.taskPreview!.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      record.taskPreview!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                    ),
                  ),
                ] else
                  const Spacer(),
                deliveryStatusBadge(record.deliveryStatus),
              ],
            ),
            const SizedBox(height: 9),
            Text(
              record.title,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              record.message,
              style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
            ),
            if (record.deliveryError != null && record.deliveryError!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                record.deliveryError!,
                style: const TextStyle(fontSize: 11.5, color: AppColors.rose),
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                Text(
                  _formatFullDate(record.timestampEpochMs),
                  style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                ),
                if (record.durationMs != null && record.durationMs! >= 1000) ...[
                  const SizedBox(width: 12),
                  Text(
                    'Duration: ${(record.durationMs! / 1000).round()}s',
                    style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                  ),
                ],
                if (record.modelName != null && record.modelName!.isNotEmpty) ...[
                  const SizedBox(width: 12),
                  Text(
                    'Model: ${record.modelName}',
                    style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _formatFullDate(int epochMs) {
    if (epochMs <= 0) return record.timestamp;
    final dt = DateTime.fromMillisecondsSinceEpoch(epochMs).toLocal();
    final y = dt.year.toString();
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    final ss = dt.second.toString().padLeft(2, '0');
    return '$y-$m-$d $hh:$mm:$ss';
  }
}
