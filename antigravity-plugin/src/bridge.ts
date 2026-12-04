import crypto from 'node:crypto';
import fs from 'node:fs';
import net from 'node:net';
import os from 'node:os';
import path from 'node:path';
import type { IpcAckResponse, SignedNotifierEvent, UnsignedNotifierEvent } from './types.js';

export interface RuntimePaths {
  runDir: string;
  socketPath: string;
  tokenPath: string;
  stateDir: string;
  dedupCachePath: string;
  sessionTimesPath: string;
  logPath: string;
}

export function getRuntimePaths(overrideRunDir?: string): RuntimePaths {
  const isWindows = process.platform === 'win32';
  const appSupportDir = isWindows
    ? path.join(process.env.LOCALAPPDATA || path.join(os.homedir(), 'AppData', 'Local'), 'AntigravityTaskNotifier')
    : path.join(os.homedir(), 'Library', 'Application Support', 'AntigravityTaskNotifier');
  const runDir =
    overrideRunDir ?? process.env.ANTIGRAVITY_NOTIFIER_RUN_DIR ?? path.join(os.homedir(), '.agynotify');
  const stateDir = process.env.PLUGIN_DATA || path.join(appSupportDir, 'plugin-state');
  const logDir = isWindows
    ? path.join(appSupportDir, 'Logs')
    : path.join(os.homedir(), 'Library', 'Logs', 'AntigravityTaskNotifier');
  const defaultRunDir = path.join(os.homedir(), '.agynotify');
  const pipeSuffix =
    runDir === defaultRunDir
      ? 'events'
      : crypto.createHash('sha256').update(runDir).digest('hex').slice(0, 12);
  const socketPath = isWindows ? `\\\\.\\pipe\\agynotify-${pipeSuffix}` : path.join(runDir, 'events.sock');
  return {
    runDir,
    socketPath,
    tokenPath: path.join(runDir, 'ipc.token'),
    stateDir,
    dedupCachePath: path.join(stateDir, 'dedup-cache.json'),
    sessionTimesPath: path.join(stateDir, 'session-starts.json'),
    logPath: path.join(logDir, 'plugin-bridge.log'),
  };
}

export function canonicalSigningString(event: UnsignedNotifierEvent): string {
  const m = event.metadata;
  return [
    event.schemaVersion,
    event.eventId,
    event.eventType,
    event.subtype,
    event.sourceHook,
    event.timestamp,
    event.nonce,
    m.conversationId,
    m.workspaceName,
    m.modelName ?? '',
    m.taskPreview ?? '',
    m.toolName ?? '',
    m.terminationReason ?? '',
    m.fullyIdle === undefined ? '' : String(m.fullyIdle),
    m.durationMs === undefined ? '' : String(m.durationMs),
    m.ideSurface,
  ].join('\n');
}

export function signEvent(event: UnsignedNotifierEvent, token: string): SignedNotifierEvent {
  const payload = canonicalSigningString(event);
  const signature = crypto.createHmac('sha256', Buffer.from(token, 'utf8')).update(payload, 'utf8').digest('hex');
  return {
    ...event,
    signature,
  };
}

export function readSharedToken(tokenPath: string): string | null {
  try {
    const raw = fs.readFileSync(tokenPath, 'utf8').trim();
    return /^[a-f0-9]{64}$/i.test(raw) ? raw : null;
  } catch {
    return null;
  }
}

interface DedupEntry {
  eventId: string;
  seenAtMs: number;
}

const DEDUP_TTL_MS = 10 * 60 * 1000;
const DEDUP_MAX_ENTRIES = 200;

export function checkAndRecordDedup(eventId: string, cachePath: string, nowMs = Date.now()): boolean {
  let entries: DedupEntry[] = [];
  try {
    const raw = fs.readFileSync(cachePath, 'utf8');
    const parsed = JSON.parse(raw);
    if (Array.isArray(parsed)) {
      entries = parsed.filter(
        (item): item is DedupEntry =>
          typeof item === 'object' &&
          item !== null &&
          typeof item.eventId === 'string' &&
          typeof item.seenAtMs === 'number' &&
          nowMs - item.seenAtMs < DEDUP_TTL_MS
      );
    }
  } catch {
    entries = [];
  }

  if (entries.some((entry) => entry.eventId === eventId)) {
    return true;
  }

  entries.push({ eventId, seenAtMs: nowMs });
  if (entries.length > DEDUP_MAX_ENTRIES) {
    entries = entries.slice(entries.length - DEDUP_MAX_ENTRIES);
  }

  try {
    fs.mkdirSync(path.dirname(cachePath), { recursive: true, mode: 0o700 });
    fs.writeFileSync(cachePath, JSON.stringify(entries), { mode: 0o600 });
  } catch {
    // Best-effort local cache; server enforces authoritative deduplication.
  }

  return false;
}

export function recordSessionStart(conversationId: string, sessionTimesPath: string, nowMs = Date.now()): void {
  let map: Record<string, number> = {};
  try {
    const parsed = JSON.parse(fs.readFileSync(sessionTimesPath, 'utf8'));
    if (typeof parsed === 'object' && parsed !== null && !Array.isArray(parsed)) {
      map = parsed as Record<string, number>;
    }
  } catch {
    map = {};
  }

  // Prune sessions older than 24h to keep file tiny.
  const cutoff = nowMs - 24 * 60 * 60 * 1000;
  for (const [key, ts] of Object.entries(map)) {
    if (typeof ts !== 'number' || ts < cutoff) {
      delete map[key];
    }
  }

  if (!(conversationId in map)) {
    map[conversationId] = nowMs;
  }

  try {
    fs.mkdirSync(path.dirname(sessionTimesPath), { recursive: true, mode: 0o700 });
    fs.writeFileSync(sessionTimesPath, JSON.stringify(map), { mode: 0o600 });
  } catch {
    // Non-fatal
  }
}

export function getSessionDurationMs(conversationId: string, sessionTimesPath: string, nowMs = Date.now()): number | undefined {
  try {
    const parsed = JSON.parse(fs.readFileSync(sessionTimesPath, 'utf8'));
    if (typeof parsed === 'object' && parsed !== null && typeof parsed[conversationId] === 'number') {
      const delta = nowMs - parsed[conversationId];
      return delta >= 0 ? delta : undefined;
    }
  } catch {
    return undefined;
  }
  return undefined;
}

export interface SendResult {
  delivered: boolean;
  unreachable: boolean;
  response?: IpcAckResponse;
  error?: string;
}

export function sendIpcEvent(
  signedEvent: SignedNotifierEvent,
  socketPath: string,
  timeoutMs = 800
): Promise<SendResult> {
  return new Promise((resolve) => {
    let settled = false;
    const finish = (result: SendResult) => {
      if (!settled) {
        settled = true;
        resolve(result);
      }
    };

    const socket = net.createConnection({ path: socketPath });
    let buffer = '';

    const timer = setTimeout(() => {
      socket.destroy();
      finish({ delivered: false, unreachable: true, error: 'ipc_timeout' });
    }, timeoutMs);

    socket.on('connect', () => {
      const line = `${JSON.stringify(signedEvent)}\n`;
      if (Buffer.byteLength(line, 'utf8') > 16384) {
        clearTimeout(timer);
        socket.destroy();
        finish({ delivered: false, unreachable: false, error: 'payload_too_large' });
        return;
      }
      socket.write(line, 'utf8');
    });

    socket.on('data', (chunk) => {
      buffer += chunk.toString('utf8');
      const newlineIdx = buffer.indexOf('\n');
      if (newlineIdx !== -1) {
        clearTimeout(timer);
        const rawLine = buffer.slice(0, newlineIdx).trim();
        socket.destroy();
        try {
          const ack = JSON.parse(rawLine) as IpcAckResponse;
          finish({
            delivered: Boolean(ack.ok),
            unreachable: false,
            response: ack,
            ...(ack.error ? { error: ack.error } : {}),
          });
        } catch {
          finish({ delivered: false, unreachable: false, error: 'malformed_ack' });
        }
      }
    });

    socket.on('error', (err: NodeJS.ErrnoException) => {
      clearTimeout(timer);
      const unreachable = err.code === 'ENOENT' || err.code === 'ECONNREFUSED';
      finish({ delivered: false, unreachable, error: err.code ?? err.message });
    });

    socket.on('close', () => {
      clearTimeout(timer);
      if (!settled) {
        finish({ delivered: false, unreachable: false, error: 'connection_closed_without_ack' });
      }
    });
  });
}

export function appendDiagnosticLog(logPath: string, level: 'info' | 'warn' | 'error', message: string, data?: Record<string, unknown>): void {
  try {
    fs.mkdirSync(path.dirname(logPath), { recursive: true, mode: 0o700 });
    const entry = {
      ts: new Date().toISOString(),
      source: 'antigravity-plugin',
      level,
      message,
      ...(data ? { data } : {}),
    };
    fs.appendFileSync(logPath, `${JSON.stringify(entry)}\n`, { mode: 0o600 });
  } catch {
    // Never fail hook execution due to logging
  }
}
