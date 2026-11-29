import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/notifier_models.dart';
import '../services/native_bridge.dart';

enum AppSection {
  dashboard,
  history,
  settings,
  diagnostics,
}

enum HistoryFilter {
  all,
  completed,
  actionRequired,
}

class NotifierController extends ChangeNotifier {
  NotifierController(this._bridge);

  final NotifierBridge _bridge;

  NotifierSnapshot _snapshot = NotifierSnapshot.initial;
  List<NotificationRecord> _history = const [];
  List<DiagnosticLogEntry> _logs = const [];
  AppSection _activeSection = AppSection.dashboard;
  HistoryFilter _historyFilter = HistoryFilter.all;
  String _searchQuery = '';
  bool _loading = true;
  String? _statusBanner;

  StreamSubscription<NotifierSnapshot>? _sub;

  NotifierSnapshot get snapshot => _snapshot;
  List<NotificationRecord> get history => _history;
  List<DiagnosticLogEntry> get logs => _logs;
  AppSection get activeSection => _activeSection;
  HistoryFilter get historyFilter => _historyFilter;
  String get searchQuery => _searchQuery;
  bool get loading => _loading;
  String? get statusBanner => _statusBanner;

  Future<void> initialize() async {
    _sub = _bridge.snapshotStream.listen(
      (updated) {
        _snapshot = updated;
        _loading = false;
        notifyListeners();
        unawaited(refreshHistory());
      },
      onError: (_) {},
    );
    await refreshAll();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void setActiveSection(AppSection section) {
    if (_activeSection == section) return;
    _activeSection = section;
    notifyListeners();
    if (section == AppSection.history) {
      unawaited(refreshHistory());
    } else if (section == AppSection.diagnostics) {
      unawaited(refreshLogs());
    }
  }

  void clearBanner() {
    _statusBanner = null;
    notifyListeners();
  }

  Future<void> refreshAll() async {
    try {
      _snapshot = await _bridge.getSnapshot();
      await refreshHistory();
      await refreshLogs();
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> refreshHistory() async {
    final filterArg = switch (_historyFilter) {
      HistoryFilter.all => 'all',
      HistoryFilter.completed => 'completed',
      HistoryFilter.actionRequired => 'action_required',
    };
    _history = await _bridge.queryHistory(
      filter: filterArg,
      search: _searchQuery,
      limit: 250,
    );
    notifyListeners();
  }

  Future<void> refreshLogs() async {
    _logs = await _bridge.getDiagnosticLogs(limit: 80);
    notifyListeners();
  }

  Future<void> setHistoryFilter(HistoryFilter filter) async {
    if (_historyFilter == filter) return;
    _historyFilter = filter;
    notifyListeners();
    await refreshHistory();
  }

  Future<void> setSearchQuery(String query) async {
    _searchQuery = query;
    notifyListeners();
    await refreshHistory();
  }

  Future<void> toggleMonitoring(bool enabled) async {
    final updated = await _bridge.setMonitoringEnabled(enabled);
    _snapshot = NotifierSnapshot(
      preferences: updated,
      stats: _snapshot.stats,
      connection: _snapshot.connection,
      recentHistory: _snapshot.recentHistory,
      permissionStatus: _snapshot.permissionStatus,
      permissionError: _snapshot.permissionError,
      launchAtLogin: _snapshot.launchAtLogin,
    );
    notifyListeners();
  }

  Future<void> updatePreferences(NotifierPreferences prefs) async {
    final updated = await _bridge.updatePreferences(prefs);
    _snapshot = NotifierSnapshot(
      preferences: updated,
      stats: _snapshot.stats,
      connection: _snapshot.connection,
      recentHistory: _snapshot.recentHistory,
      permissionStatus: _snapshot.permissionStatus,
      permissionError: _snapshot.permissionError,
      launchAtLogin: _snapshot.launchAtLogin,
    );
    notifyListeners();
  }

  Future<void> requestNotificationPermission() async {
    final res = await _bridge.requestNotificationPermission();
    final granted = (res['granted'] as bool?) ?? false;
    _statusBanner = granted
        ? 'macOS notifications authorized.'
        : (res['error'] as String?) ?? 'macOS notification permission denied.';
    await refreshAll();
  }

  Future<void> openNotificationSettings() async {
    await _bridge.openNotificationSettings();
  }

  Future<void> setLaunchAtLogin(bool enabled) async {
    final res = await _bridge.setLaunchAtLogin(enabled);
    if ((res['ok'] as bool?) != true) {
      _statusBanner = (res['error'] as String?) ?? 'Could not update Launch at Login.';
    }
    await refreshAll();
  }

  Future<void> sendTestNotification({String kind = 'completion'}) async {
    final res = await _bridge.sendTestNotification(kind: kind);
    final accepted = (res['accepted'] as bool?) ?? false;
    _statusBanner = accepted
        ? 'Test notification accepted by macOS Notification Center.'
        : (res['error'] as String?) ?? 'Notification delivery failed.';
    notifyListeners();
  }

  Future<void> previewSound(String soundName) async {
    await _bridge.previewSound(soundName);
  }

  Future<void> pickCustomSound({required bool forActionRequired}) async {
    final res = await _bridge.pickCustomSound();
    if ((res['picked'] as bool?) == true && res['soundName'] is String) {
      final soundName = res['soundName'] as String;
      final current = _snapshot.preferences;
      final next = forActionRequired
          ? current.copyWith(actionRequiredSound: soundName)
          : current.copyWith(completionSound: soundName);
      await updatePreferences(next);
      _statusBanner = 'Custom sound "$soundName" imported and selected.';
      notifyListeners();
    }
  }

  Future<void> clearHistory() async {
    await _bridge.clearHistory();
    _statusBanner = 'Local notification history cleared.';
    await refreshAll();
  }

  Future<void> exportHistory() async {
    final res = await _bridge.exportHistory();
    if ((res['exported'] as bool?) == true) {
      _statusBanner = 'Exported history to ${res['path']}';
      notifyListeners();
    }
  }

  Future<void> installLocalPlugin(String sourcePath) async {
    final res = await _bridge.installLocalPlugin(sourcePath);
    if ((res['installed'] as bool?) == true) {
      _statusBanner = 'Plugin installed to ${res['targetPath']}';
    } else {
      _statusBanner = 'Plugin install failed: ${res['error'] ?? 'unknown error'}';
    }
    await refreshAll();
  }
}
