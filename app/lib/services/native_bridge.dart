import 'package:flutter/services.dart';
import '../models/notifier_models.dart';

abstract interface class NotifierBridge {
  Stream<NotifierSnapshot> get snapshotStream;
  Future<NotifierSnapshot> getSnapshot();
  Future<NotifierPreferences> updatePreferences(NotifierPreferences prefs);
  Future<NotifierPreferences> setMonitoringEnabled(bool enabled);
  Future<List<NotificationRecord>> queryHistory({
    String filter = 'all',
    String search = '',
    int limit = 200,
  });
  Future<bool> clearHistory();
  Future<Map<String, Object?>> exportHistory();
  Future<Map<String, Object?>> requestNotificationPermission();
  Future<void> openNotificationSettings();
  Future<Map<String, Object?>> setLaunchAtLogin(bool enabled);
  Future<Map<String, Object?>> sendTestNotification({String kind = 'completion'});
  Future<void> previewSound(String soundName);
  Future<Map<String, Object?>> pickCustomSound();
  Future<List<DiagnosticLogEntry>> getDiagnosticLogs({int limit = 50});
  Future<Map<String, Object?>> installLocalPlugin(String sourcePath);
}

class MethodChannelNotifierBridge implements NotifierBridge {
  static const MethodChannel _channel = MethodChannel('com.antigravity.notifier/native');
  static const EventChannel _events = EventChannel('com.antigravity.notifier/events');

  @override
  Stream<NotifierSnapshot> get snapshotStream {
    return _events.receiveBroadcastStream().where((e) => e is Map).map((event) {
      return NotifierSnapshot.fromMap(event as Map<Object?, Object?>);
    });
  }

  @override
  Future<NotifierSnapshot> getSnapshot() async {
    final result = await _channel.invokeMapMethod<Object?, Object?>('getSnapshot');
    return NotifierSnapshot.fromMap(result ?? const {});
  }

  @override
  Future<NotifierPreferences> updatePreferences(NotifierPreferences prefs) async {
    final result = await _channel.invokeMapMethod<Object?, Object?>(
      'updatePreferences',
      prefs.toMap(),
    );
    return NotifierPreferences.fromMap(result ?? prefs.toMap());
  }

  @override
  Future<NotifierPreferences> setMonitoringEnabled(bool enabled) async {
    final result = await _channel.invokeMapMethod<Object?, Object?>(
      'setMonitoringEnabled',
      {'enabled': enabled},
    );
    return NotifierPreferences.fromMap(result ?? const {});
  }

  @override
  Future<List<NotificationRecord>> queryHistory({
    String filter = 'all',
    String search = '',
    int limit = 200,
  }) async {
    final raw = await _channel.invokeListMethod<Object?>(
      'queryHistory',
      {'filter': filter, 'search': search, 'limit': limit},
    );
    return (raw ?? const [])
        .whereType<Map<Object?, Object?>>()
        .map(NotificationRecord.fromMap)
        .toList();
  }

  @override
  Future<bool> clearHistory() async {
    final ok = await _channel.invokeMethod<bool>('clearHistory');
    return ok ?? false;
  }

  @override
  Future<Map<String, Object?>> exportHistory() async {
    final raw = await _channel.invokeMapMethod<String, Object?>('exportHistory');
    return raw ?? const {'exported': false};
  }

  @override
  Future<Map<String, Object?>> requestNotificationPermission() async {
    final raw = await _channel.invokeMapMethod<String, Object?>('requestNotificationPermission');
    return raw ?? const {'granted': false};
  }

  @override
  Future<void> openNotificationSettings() async {
    await _channel.invokeMethod<void>('openNotificationSettings');
  }

  @override
  Future<Map<String, Object?>> setLaunchAtLogin(bool enabled) async {
    final raw = await _channel.invokeMapMethod<String, Object?>(
      'setLaunchAtLogin',
      {'enabled': enabled},
    );
    return raw ?? const {'ok': false};
  }

  @override
  Future<Map<String, Object?>> sendTestNotification({String kind = 'completion'}) async {
    final raw = await _channel.invokeMapMethod<String, Object?>(
      'sendTestNotification',
      {'kind': kind},
    );
    return raw ?? const {'accepted': false};
  }

  @override
  Future<void> previewSound(String soundName) async {
    await _channel.invokeMethod<void>('previewSound', {'soundName': soundName});
  }

  @override
  Future<Map<String, Object?>> pickCustomSound() async {
    final raw = await _channel.invokeMapMethod<String, Object?>('pickCustomSound');
    return raw ?? const {'picked': false};
  }

  @override
  Future<List<DiagnosticLogEntry>> getDiagnosticLogs({int limit = 50}) async {
    final raw = await _channel.invokeListMethod<Object?>(
      'getDiagnosticLogs',
      {'limit': limit},
    );
    return (raw ?? const [])
        .whereType<Map<Object?, Object?>>()
        .map(DiagnosticLogEntry.fromMap)
        .toList();
  }

  @override
  Future<Map<String, Object?>> installLocalPlugin(String sourcePath) async {
    final raw = await _channel.invokeMapMethod<String, Object?>(
      'installLocalPlugin',
      {'sourcePath': sourcePath},
    );
    return raw ?? const {'installed': false};
  }
}
