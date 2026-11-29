class NotifierPreferences {
  const NotifierPreferences({
    required this.monitoringEnabled,
    required this.startMonitoringAutomatically,
    required this.showMenuBarIcon,
    required this.backgroundMonitoringEnabled,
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
  final bool completionNotificationsEnabled;
  final String completionSound;
  final bool notificationPreviewEnabled;
  final bool approvalNotificationsEnabled;
  final bool inputRequiredNotificationsEnabled;
  final String actionRequiredSound;

  static const NotifierPreferences defaults = NotifierPreferences(
    monitoringEnabled: true,
    startMonitoringAutomatically: true,
    showMenuBarIcon: true,
    backgroundMonitoringEnabled: true,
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
      showMenuBarIcon: (map['showMenuBarIcon'] as bool?) ?? true,
      backgroundMonitoringEnabled: (map['backgroundMonitoringEnabled'] as bool?) ?? true,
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

class NotificationStats {
  const NotificationStats({
    required this.totalCompleted,
    required this.totalActionRequired,
    required this.todayCount,
    required this.totalCount,
  });

  final int totalCompleted;
  final int totalActionRequired;
  final int todayCount;
  final int totalCount;

  static const NotificationStats empty = NotificationStats(
    totalCompleted: 0,
    totalActionRequired: 0,
    todayCount: 0,
    totalCount: 0,
  );

  factory NotificationStats.fromMap(Map<Object?, Object?> map) {
    return NotificationStats(
      totalCompleted: (map['totalCompleted'] as num?)?.toInt() ?? 0,
      totalActionRequired: (map['totalActionRequired'] as num?)?.toInt() ?? 0,
      todayCount: (map['todayCount'] as num?)?.toInt() ?? 0,
      totalCount: (map['totalCount'] as num?)?.toInt() ?? 0,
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

class NotificationRecord {
  const NotificationRecord({
    required this.id,
    required this.eventId,
    required this.eventType,
    required this.subtype,
    required this.workspaceName,
    this.modelName,
    this.taskPreview,
    required this.title,
    required this.message,
    required this.timestamp,
    required this.timestampEpochMs,
    this.durationMs,
    required this.deliveryStatus,
    this.deliveryError,
  });

  final int id;
  final String eventId;
  final String eventType;
  final String subtype;
  final String workspaceName;
  final String? modelName;
  final String? taskPreview;
  final String title;
  final String message;
  final String timestamp;
  final int timestampEpochMs;
  final int? durationMs;
  final String deliveryStatus;
  final String? deliveryError;

  bool get isActionRequired =>
      eventType == 'agent.input_required' || eventType == 'agent.approval_required';

  bool get isCompleted => eventType == 'task.completed' || eventType == 'task.failed';

  factory NotificationRecord.fromMap(Map<Object?, Object?> map) {
    return NotificationRecord(
      id: (map['id'] as num?)?.toInt() ?? 0,
      eventId: (map['eventId'] as String?) ?? '',
      eventType: (map['eventType'] as String?) ?? '',
      subtype: (map['subtype'] as String?) ?? '',
      workspaceName: (map['workspaceName'] as String?) ?? 'Workspace',
      modelName: map['modelName'] as String?,
      taskPreview: map['taskPreview'] as String?,
      title: (map['title'] as String?) ?? '',
      message: (map['message'] as String?) ?? '',
      timestamp: (map['timestamp'] as String?) ?? '',
      timestampEpochMs: (map['timestampEpochMs'] as num?)?.toInt() ?? 0,
      durationMs: (map['durationMs'] as num?)?.toInt(),
      deliveryStatus: (map['deliveryStatus'] as String?) ?? 'pending',
      deliveryError: map['deliveryError'] as String?,
    );
  }
}

class DiagnosticLogEntry {
  const DiagnosticLogEntry({
    required this.ts,
    required this.source,
    required this.level,
    required this.message,
    this.data,
  });

  final String ts;
  final String source;
  final String level;
  final String message;
  final Map<String, Object?>? data;

  factory DiagnosticLogEntry.fromMap(Map<Object?, Object?> map) {
    final rawData = map['data'];
    Map<String, Object?>? dataMap;
    if (rawData is Map) {
      dataMap = rawData.map((k, v) => MapEntry(k.toString(), v));
    }
    return DiagnosticLogEntry(
      ts: (map['ts'] as String?) ?? '',
      source: (map['source'] as String?) ?? 'app',
      level: (map['level'] as String?) ?? 'info',
      message: (map['message'] as String?) ?? '',
      data: dataMap,
    );
  }
}

class NotifierSnapshot {
  const NotifierSnapshot({
    required this.preferences,
    required this.stats,
    required this.connection,
    required this.recentHistory,
    required this.permissionStatus,
    this.permissionError,
    required this.launchAtLogin,
  });

  final NotifierPreferences preferences;
  final NotificationStats stats;
  final ConnectionStatus connection;
  final List<NotificationRecord> recentHistory;
  final String permissionStatus;
  final String? permissionError;
  final LaunchAtLoginStatus launchAtLogin;

  static const NotifierSnapshot initial = NotifierSnapshot(
    preferences: NotifierPreferences.defaults,
    stats: NotificationStats.empty,
    connection: ConnectionStatus.initial,
    recentHistory: [],
    permissionStatus: 'not_determined',
    launchAtLogin: LaunchAtLoginStatus.initial,
  );

  factory NotifierSnapshot.fromMap(Map<Object?, Object?> map) {
    final prefsMap = (map['preferences'] as Map<Object?, Object?>?) ?? const {};
    final statsMap = (map['stats'] as Map<Object?, Object?>?) ?? const {};
    final connMap = (map['connection'] as Map<Object?, Object?>?) ?? const {};
    final loginMap = (map['launchAtLogin'] as Map<Object?, Object?>?) ?? const {};
    final recentRaw = (map['recentHistory'] as List<Object?>?) ?? const [];

    return NotifierSnapshot(
      preferences: NotifierPreferences.fromMap(prefsMap),
      stats: NotificationStats.fromMap(statsMap),
      connection: ConnectionStatus.fromMap(connMap),
      recentHistory: recentRaw
          .whereType<Map<Object?, Object?>>()
          .map(NotificationRecord.fromMap)
          .toList(),
      permissionStatus: (map['permissionStatus'] as String?) ?? 'not_determined',
      permissionError: map['permissionError'] as String?,
      launchAtLogin: LaunchAtLoginStatus.fromMap(loginMap),
    );
  }
}
