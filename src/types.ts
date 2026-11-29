export type HookEventName = 'SessionStart' | 'PreToolUse' | 'PostToolUse' | 'Stop';

export type NotifierEventType =
  | 'task.completed'
  | 'task.failed'
  | 'agent.input_required'
  | 'agent.approval_required'
  | 'agent.input_resolved'
  | 'session.started';

export type IdeSurface = 'ide' | 'app' | 'cli' | 'unknown';

export interface CommonHookPayload {
  conversationId: string;
  workspacePaths?: string[];
  transcriptPath?: string;
  artifactDirectoryPath?: string;
  modelName?: string;
  lastUserInput?: string;
  hookEventName?: string;
  cwd?: string;
}

export interface ToolCallInfo {
  id?: string;
  name: string;
  args?: Record<string, unknown>;
}

export interface PreToolUsePayload extends CommonHookPayload {
  toolCall: ToolCallInfo;
  stepIdx?: number;
}

export interface PostToolUsePayload extends CommonHookPayload {
  toolCall: ToolCallInfo;
  stepIdx?: number;
  error?: string;
}

export interface StopPayload extends CommonHookPayload {
  executionNum?: number;
  terminationReason?: string;
  error?: string;
  fullyIdle?: boolean;
  continuationActive?: boolean;
}

export interface NotifierEventMetadata {
  conversationId: string;
  workspaceName: string;
  modelName?: string;
  taskPreview?: string;
  toolName?: 'ask_question' | 'ask_permission';
  terminationReason?: string;
  fullyIdle?: boolean;
  durationMs?: number;
  ideSurface: IdeSurface;
}

export interface UnsignedNotifierEvent {
  schemaVersion: '1.0';
  eventId: string;
  eventType: NotifierEventType;
  subtype: string;
  sourceHook: HookEventName;
  timestamp: string;
  nonce: string;
  metadata: NotifierEventMetadata;
}

export interface SignedNotifierEvent extends UnsignedNotifierEvent {
  signature: string;
}

export type DetectionResult =
  | {
      action: 'emit';
      event: UnsignedNotifierEvent;
    }
  | {
      action: 'ignore';
      reason: string;
    };

export interface IpcAckResponse {
  ok: boolean;
  eventId?: string;
  status?: 'accepted' | 'duplicate' | 'suppressed';
  error?: string;
}
