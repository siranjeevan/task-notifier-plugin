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
  });

  final StreamController<NotifierSnapshot> _streamController =
      StreamController<NotifierSnapshot>.broadcast();

  String permissionStatus;
  String? permissionError;
  NotifierPreferences prefs = NotifierPreferences.defaults;
  bool launchAtLoginEnabled = false;
  bool pluginInstalled = true;
  final List<String> previewedSounds = [];

  @override
  Stream<NotifierSnapshot> get snapshotStream => _streamController.stream;

  NotifierSnapshot _buildSnapshot() {
    return NotifierSnapshot(
      preferences: prefs,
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
  Future<void> previewSound(String soundName) async {
    previewedSounds.add(soundName);
  }

  @override
  Future<Map<String, Object?>> pickCustomSound() async => {'picked': false};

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
  testWidgets('Home screen renders notification toggles and sound picker without history', (tester) async {
    tester.view.physicalSize = const Size(900, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final bridge = FakeNotifierBridge();
    addTearDown(bridge.dispose);

    final controller = NotifierController(bridge);
    await controller.initialize();

    await tester.pumpWidget(AntigravityNotifierApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.text('Antigravity Task Notifier'), findsOneWidget);
    expect(find.text('Notification Sounds'), findsOneWidget);
    expect(find.text('Task Completed Sound'), findsOneWidget);
    expect(find.text('Action Required Sound'), findsOneWidget);
    expect(find.text('History'), findsNothing);

    final tinkChip = find.text('Tink').first;
    await tester.ensureVisible(tinkChip);
    await tester.pumpAndSettle();
    await tester.tap(tinkChip);
    await tester.pumpAndSettle();
    expect(bridge.previewedSounds, contains('Tink'));
    expect(bridge.prefs.completionSound, 'Tink');
  });

  testWidgets('Permission denied warning banner renders when macOS permission is denied', (tester) async {
    tester.view.physicalSize = const Size(900, 820);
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
