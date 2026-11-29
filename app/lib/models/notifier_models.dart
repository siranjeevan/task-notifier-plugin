class NotifierPreferences {
  const NotifierPreferences({
    required this.monitoringEnabled,
    required this.startMonitoringAutomatically,
    required this.showMenuBarIcon,
    required this.backgroundMonitoringEnabled,
    required this.startInBackground,
    required this.completionNotificationsEnabled,
    required this.completionSound,
    required this.notificationPreviewEnabled,
    required this.approvalNotificationsEnabled,
    required this.inputRequiredNotificationsEnabled,
    required this.actionRequiredSound,
  });

  final bool monitoringEnabled;
  final bool startMonitoringAutomatically;
  final bool showMenuBarIcon;
  final bool backgroundMonitoringEnabled;
  final bool startInBackground;
  final bool completionNotificationsEnabled;
  final String completionSound;
  final bool notificationPreviewEnabled;
  final bool approvalNotificationsEnabled;
  final bool inputRequiredNotificationsEnabled;
  final String actionRequiredSound;

  static const NotifierPreferences defaults = NotifierPreferences(
    monitoringEnabled: true,
    startMonitoringAutomatically: true,
    showMenuBarIcon: false,
    backgroundMonitoringEnabled: true,
    startInBackground: true,
    completionNotificationsEnabled: true,
    completionSound: 'Glass',
    notificationPreviewEnabled: true,
    approvalNotificationsEnabled: true,
    inputRequiredNotificationsEnabled: true,
    actionRequiredSound: 'Hero',
  );

  static const List<String> availableSounds = [
    'Glass',
    'Tink',
    'Pop',
    'Purr',
    'Blow',
    'Bottle',
    'Hero',
    'Ping',
    'Submarine',
    'Funk',
    'Morse',
    'Sosumi',
    'Frog',
    'Basso',
    'Default',
    'None',
  ];

  static const Map<String, String> soundDescriptions = {
    'Glass': 'Crisp chime',
    'Tink': 'Soft tap',
    'Pop': 'Light bubble',
    'Purr': 'Warm hum',
    'Blow': 'Airy swell',
    'Bottle': 'Hollow note',
    'Hero': 'Bright rise',
    'Ping': 'Clear bell',
    'Submarine': 'Deep pulse',
    'Funk': 'Punchy synth',
    'Morse': 'Short blip',
    'Sosumi': 'Classic tone',
    'Frog': 'Quick chirp',
    'Basso': 'Low alert',
    'Default': 'System default',
    'None': 'Silent',
  };

  factory NotifierPreferences.fromMap(Map<Object?, Object?> map) {
    return NotifierPreferences(
      monitoringEnabled: (map['monitoringEnabled'] as bool?) ?? true,
      startMonitoringAutomatically: (map['startMonitoringAutomatically'] as bool?) ?? true,
      showMenuBarIcon: (map['showMenuBarIcon'] as bool?) ?? false,
      backgroundMonitoringEnabled: (map['backgroundMonitoringEnabled'] as bool?) ?? true,
      startInBackground: (map['startInBackground'] as bool?) ?? true,
      completionNotificationsEnabled: (map['completionNotificationsEnabled'] as bool?) ?? true,
      completionSound: (map['completionSound'] as String?) ?? 'Glass',
      notificationPreviewEnabled: (map['notificationPreviewEnabled'] as bool?) ?? true,
      approvalNotificationsEnabled: (map['approvalNotificationsEnabled'] as bool?) ?? true,
      inputRequiredNotificationsEnabled: (map['inputRequiredNotificationsEnabled'] as bool?) ?? true,
      actionRequiredSound: (map['actionRequiredSound'] as String?) ?? 'Hero',
    );
  }

  Map<String, Object?> toMap() => {
        'monitoringEnabled': monitoringEnabled,
        'startMonitoringAutomatically': startMonitoringAutomatically,
        'showMenuBarIcon': showMenuBarIcon,
        'backgroundMonitoringEnabled': backgroundMonitoringEnabled,
        'startInBackground': startInBackground,
        'completionNotificationsEnabled': completionNotificationsEnabled,
        'completionSound': completionSound,
        'notificationPreviewEnabled': notificationPreviewEnabled,
        'approvalNotificationsEnabled': approvalNotificationsEnabled,
        'inputRequiredNotificationsEnabled': inputRequiredNotificationsEnabled,
        'actionRequiredSound': actionRequiredSound,
      };

  NotifierPreferences copyWith({
    bool? monitoringEnabled,
    bool? startMonitoringAutomatically,
    bool? showMenuBarIcon,
    bool? backgroundMonitoringEnabled,
    bool? startInBackground,
    bool? completionNotificationsEnabled,
    String? completionSound,
    bool? notificationPreviewEnabled,
    bool? approvalNotificationsEnabled,
    bool? inputRequiredNotificationsEnabled,
    String? actionRequiredSound,
  }) {
    return NotifierPreferences(
      monitoringEnabled: monitoringEnabled ?? this.monitoringEnabled,
      startMonitoringAutomatically: startMonitoringAutomatically ?? this.startMonitoringAutomatically,
      showMenuBarIcon: showMenuBarIcon ?? this.showMenuBarIcon,
      backgroundMonitoringEnabled: backgroundMonitoringEnabled ?? this.backgroundMonitoringEnabled,
      startInBackground: startInBackground ?? this.startInBackground,
      completionNotificationsEnabled: completionNotificationsEnabled ?? this.completionNotificationsEnabled,
      completionSound: completionSound ?? this.completionSound,
      notificationPreviewEnabled: notificationPreviewEnabled ?? this.notificationPreviewEnabled,
      approvalNotificationsEnabled: approvalNotificationsEnabled ?? this.approvalNotificationsEnabled,
      inputRequiredNotificationsEnabled:
          inputRequiredNotificationsEnabled ?? this.inputRequiredNotificationsEnabled,
      actionRequiredSound: actionRequiredSound ?? this.actionRequiredSound,
    );
  }
}

class ConnectionStatus {
  const ConnectionStatus({
    required this.state,
    required this.ipcListening,
    required this.socketPath,
    required this.ideRunning,
    required this.connected,
    required this.connectedSurface,
    required this.waitingForUserInput,
    required this.pluginInstalled,
    required this.pluginPath,
    this.lastEventTimestamp,
    this.socketError,
  });

  final String state;
  final bool ipcListening;
  final String socketPath;
  final bool ideRunning;
  final bool connected;
  final String connectedSurface;
  final bool waitingForUserInput;
  final bool pluginInstalled;
  final String pluginPath;
  final String? lastEventTimestamp;
  final String? socketError;

  static const ConnectionStatus initial = ConnectionStatus(
    state: 'idle',
    ipcListening: false,
    socketPath: '',
    ideRunning: false,
    connected: false,
    connectedSurface: 'unknown',
    waitingForUserInput: false,
    pluginInstalled: false,
    pluginPath: '',
  );

  factory ConnectionStatus.fromMap(Map<Object?, Object?> map) {
    return ConnectionStatus(
      state: (map['state'] as String?) ?? 'idle',
      ipcListening: (map['ipcListening'] as bool?) ?? false,
      socketPath: (map['socketPath'] as String?) ?? '',
      ideRunning: (map['ideRunning'] as bool?) ?? false,
      connected: (map['connected'] as bool?) ?? false,
      connectedSurface: (map['connectedSurface'] as String?) ?? 'unknown',
      waitingForUserInput: (map['waitingForUserInput'] as bool?) ?? false,
      pluginInstalled: (map['pluginInstalled'] as bool?) ?? false,
      pluginPath: (map['pluginPath'] as String?) ?? '',
      lastEventTimestamp: map['lastEventTimestamp'] as String?,
      socketError: map['socketError'] as String?,
    );
  }
}

class LaunchAtLoginStatus {
  const LaunchAtLoginStatus({
    required this.supported,
    required this.enabled,
    required this.requiresApproval,
    required this.status,
  });

  final bool supported;
  final bool enabled;
  final bool requiresApproval;
  final String status;

  static const LaunchAtLoginStatus initial = LaunchAtLoginStatus(
    supported: true,
    enabled: false,
    requiresApproval: false,
    status: 'disabled',
  );

  factory LaunchAtLoginStatus.fromMap(Map<Object?, Object?> map) {
    return LaunchAtLoginStatus(
      supported: (map['supported'] as bool?) ?? true,
      enabled: (map['enabled'] as bool?) ?? false,
      requiresApproval: (map['requiresApproval'] as bool?) ?? false,
      status: (map['status'] as String?) ?? 'disabled',
    );
  }
}

class NotifierSnapshot {
  const NotifierSnapshot({
    required this.preferences,
    required this.connection,
    required this.permissionStatus,
    this.permissionError,
    required this.launchAtLogin,
  });

  final NotifierPreferences preferences;
  final ConnectionStatus connection;
  final String permissionStatus;
  final String? permissionError;
  final LaunchAtLoginStatus launchAtLogin;

  static const NotifierSnapshot initial = NotifierSnapshot(
    preferences: NotifierPreferences.defaults,
    connection: ConnectionStatus.initial,
    permissionStatus: 'not_determined',
    launchAtLogin: LaunchAtLoginStatus.initial,
  );

  factory NotifierSnapshot.fromMap(Map<Object?, Object?> map) {
    final prefsMap = (map['preferences'] as Map<Object?, Object?>?) ?? const {};
    final connMap = (map['connection'] as Map<Object?, Object?>?) ?? const {};
    final loginMap = (map['launchAtLogin'] as Map<Object?, Object?>?) ?? const {};

    return NotifierSnapshot(
      preferences: NotifierPreferences.fromMap(prefsMap),
      connection: ConnectionStatus.fromMap(connMap),
      permissionStatus: (map['permissionStatus'] as String?) ?? 'not_determined',
      permissionError: map['permissionError'] as String?,
      launchAtLogin: LaunchAtLoginStatus.fromMap(loginMap),
    );
  }
}
