import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:antigravity_task_notifier/main.dart';
import 'package:antigravity_task_notifier/models/notifier_models.dart';
import 'package:antigravity_task_notifier/providers/notifier_provider.dart';
import 'package:antigravity_task_notifier/services/native_bridge.dart';

class FakeNotifierBridge implements NotifierBridge {
  FakeNotifierBridge({
    this.permissionStatus = 'authorized',
    this.permissionError,
    List<NotificationRecord>? records,
  }) : _records = records ?? [];

  final StreamController<NotifierSnapshot> _streamController =
      StreamController<NotifierSnapshot>.broadcast();

  String permissionStatus;
  String? permissionError;
  NotifierPreferences prefs = NotifierPreferences.defaults;
  final List<NotificationRecord> _records;
  bool launchAtLoginEnabled = false;
  bool pluginInstalled = true;

  @override
  Stream<NotifierSnapshot> get snapshotStream => _streamController.stream;

  NotifierSnapshot _buildSnapshot() {
    final completed = _records.where((r) => r.isCompleted).length;
    final actionReq = _records.where((r) => r.isActionRequired).length;
    return NotifierSnapshot(
      preferences: prefs,
      stats: NotificationStats(
        totalCompleted: completed,
        totalActionRequired: actionReq,
        todayCount: _records.length,
        totalCount: _records.length,
      ),
      connection: ConnectionStatus(
        state: 'connected',
        ipcListening: true,
        socketPath: '/tmp/events.sock',
        ideRunning: true,
        connected: true,
        connectedSurface: 'ide',
        waitingForUserInput: false,
        pluginInstalled: pluginInstalled,
        pluginPath: '~/.gemini/config/plugins/task-notifier',
      ),
      recentHistory: _records,
      permissionStatus: permissionStatus,
      permissionError: permissionError,
      launchAtLogin: LaunchAtLoginStatus(
        supported: true,
        enabled: launchAtLoginEnabled,
        requiresApproval: false,
        status: launchAtLoginEnabled ? 'enabled' : 'disabled',
      ),
    );
  }

  @override
  Future<NotifierSnapshot> getSnapshot() async => _buildSnapshot();

  @override
  Future<NotifierPreferences> updatePreferences(NotifierPreferences updated) async {
    prefs = updated;
    return prefs;
  }

  @override
  Future<NotifierPreferences> setMonitoringEnabled(bool enabled) async {
    prefs = prefs.copyWith(monitoringEnabled: enabled);
    return prefs;
  }

  @override
  Future<List<NotificationRecord>> queryHistory({
    String filter = 'all',
    String search = '',
    int limit = 200,
  }) async {
    return _records.where((r) {
      if (filter == 'completed' && !r.isCompleted) return false;
      if (filter == 'action_required' && !r.isActionRequired) return false;
      if (search.isNotEmpty) {
        final q = search.toLowerCase();
        return r.workspaceName.toLowerCase().contains(q) ||
            r.title.toLowerCase().contains(q) ||
            r.message.toLowerCase().contains(q);
      }
      return true;
    }).toList();
  }

  @override
  Future<bool> clearHistory() async {
    _records.clear();
    return true;
  }

  @override
  Future<Map<String, Object?>> exportHistory() async => {'exported': true, 'path': '/tmp/out.json'};

  @override
  Future<Map<String, Object?>> requestNotificationPermission() async =>
      {'granted': permissionStatus == 'authorized', 'status': permissionStatus};

  @override
  Future<void> openNotificationSettings() async {}

  @override
  Future<Map<String, Object?>> setLaunchAtLogin(bool enabled) async {
    launchAtLoginEnabled = enabled;
    return {'ok': true, 'enabled': enabled};
  }

  @override
  Future<Map<String, Object?>> sendTestNotification({String kind = 'completion'}) async =>
      {'accepted': permissionStatus == 'authorized'};

  @override
  Future<void> previewSound(String soundName) async {}

  @override
  Future<Map<String, Object?>> pickCustomSound() async => {'picked': false};

  @override
  Future<List<DiagnosticLogEntry>> getDiagnosticLogs({int limit = 50}) async => const [];

  @override
  Future<Map<String, Object?>> installLocalPlugin(String sourcePath) async {
    pluginInstalled = true;
    return {'installed': true, 'targetPath': '~/.gemini/config/plugins/task-notifier'};
  }

  void dispose() {
    _streamController.close();
  }
}

void main() {
  testWidgets('Dashboard renders stats, recent records, and handles section switching', (tester) async {
    tester.view.physicalSize = const Size(1280, 860);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final bridge = FakeNotifierBridge(
      records: [
        NotificationRecord(
          id: 1,
          eventId: 'a' * 64,
          eventType: 'task.completed',
          subtype: 'normal_stop',
          workspaceName: 'notify',
          title: 'Antigravity — Task Completed',
          message: 'Finished "Build notifier" at 12:00 PM.',
          timestamp: DateTime.now().toIso8601String(),
          timestampEpochMs: nowMs,
          deliveryStatus: 'delivered',
        ),
        NotificationRecord(
          id: 2,
          eventId: 'b' * 64,
          eventType: 'agent.input_required',
          subtype: 'ask_question',
          workspaceName: 'notify',
          title: 'Antigravity — Action Required',
          message: 'Agent needs your input: "Choose target"',
          timestamp: DateTime.now().toIso8601String(),
          timestampEpochMs: nowMs,
          deliveryStatus: 'delivered',
        ),
      ],
    );
    addTearDown(bridge.dispose);

    final controller = NotifierController(bridge);
    await controller.initialize();

    await tester.pumpWidget(AntigravityNotifierApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.text('Dashboard'), findsWidgets);
    expect(find.text('Total Completed Tasks'), findsOneWidget);
    expect(find.text('Input Required Events'), findsOneWidget);
    expect(find.textContaining('Antigravity — Task Completed'), findsOneWidget);

    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(find.text('Notification History'), findsOneWidget);
    expect(find.text('Action Required'), findsOneWidget);

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Task Completion'), findsOneWidget);
    expect(find.text('Local-Only Processing Active'), findsOneWidget);
  });

  testWidgets('Permission denied warning banner renders when macOS permission is denied', (tester) async {
    tester.view.physicalSize = const Size(1280, 860);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final bridge = FakeNotifierBridge(
      permissionStatus: 'denied',
      permissionError: 'Notifications disabled in System Settings.',
    );
    addTearDown(bridge.dispose);

    final controller = NotifierController(bridge);
    await controller.initialize();

    await tester.pumpWidget(AntigravityNotifierApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.text('macOS Notification Permission Denied'), findsOneWidget);
    expect(find.text('System Settings'), findsOneWidget);
  });
}
