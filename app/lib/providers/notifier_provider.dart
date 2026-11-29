import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/notifier_models.dart';
import '../services/native_bridge.dart';

class NotifierController extends ChangeNotifier {
  NotifierController(this._bridge);

  final NotifierBridge _bridge;

  NotifierSnapshot _snapshot = NotifierSnapshot.initial;
  bool _loading = true;
  String? _statusBanner;
  StreamSubscription<NotifierSnapshot>? _sub;

  NotifierSnapshot get snapshot => _snapshot;
  bool get loading => _loading;
  String? get statusBanner => _statusBanner;

  Future<void> initialize() async {
    _sub = _bridge.snapshotStream.listen(
      (updated) {
        _snapshot = updated;
        _loading = false;
        notifyListeners();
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

  void clearBanner() {
    _statusBanner = null;
    notifyListeners();
  }

  Future<void> refreshAll() async {
    try {
      _snapshot = await _bridge.getSnapshot();
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> toggleMonitoring(bool enabled) async {
    final updated = await _bridge.setMonitoringEnabled(enabled);
    _snapshot = NotifierSnapshot(
      preferences: updated,
      connection: _snapshot.connection,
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
      connection: _snapshot.connection,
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
