import fs from 'node:fs';
import { analyzeTranscriptTurn, classifyHookEvent } from './detector.js';
import { appendDiagnosticLog, checkAndRecordDedup, getRuntimePaths, getSessionDurationMs, readSharedToken, recordSessionStart, sendIpcEvent, signEvent, } from './bridge.js';
const VALID_EVENTS = new Set(['SessionStart', 'PreToolUse', 'PostToolUse', 'Stop']);
function parseHookEventArg(argv) {
    const idx = argv.indexOf('--event');
    if (idx !== -1 && idx + 1 < argv.length) {
        const candidate = argv[idx + 1];
        if (VALID_EVENTS.has(candidate)) {
            return candidate;
        }
    }
    return null;
}
function hookSuccessResponse(eventName) {
    if (eventName === 'PreToolUse') {
        return { decision: 'allow' };
    }
    return {};
}
async function readStdinUtf8() {
    return new Promise((resolve) => {
        let data = '';
        process.stdin.setEncoding('utf8');
        process.stdin.on('data', (chunk) => {
            data += chunk;
        });
        process.stdin.on('end', () => resolve(data));
        process.stdin.on('error', () => resolve(data));
    });
}
function readTranscriptMetadata(transcriptPath) {
    let fd = null;
    try {
        const stat = fs.statSync(transcriptPath);
        const transcriptSize = stat.size;
        const maxTailBytes = 65536;
        const readSize = Math.min(transcriptSize, maxTailBytes);
        const startOffset = Math.max(0, transcriptSize - readSize);
        let tailText = '';
        if (readSize > 0) {
            fd = fs.openSync(transcriptPath, 'r');
            const buffer = Buffer.alloc(readSize);
            fs.readSync(fd, buffer, 0, readSize, startOffset);
            tailText = buffer.toString('utf8');
        }
        const analysis = analyzeTranscriptTurn(tailText);
        return {
            transcriptSize,
            lastUserInputStep: analysis.lastUserInputStep,
            hasPendingBackgroundTasks: analysis.hasPendingBackgroundTasks,
        };
    }
    catch {
        return { hasPendingBackgroundTasks: false };
    }
    finally {
        if (fd !== null) {
            try {
                fs.closeSync(fd);
            }
            catch {
                // Ignore close errors.
            }
        }
    }
}
async function main() {
    const argEvent = parseHookEventArg(process.argv.slice(2));
    const paths = getRuntimePaths();
    try {
        const rawText = await readStdinUtf8();
        if (!rawText.trim()) {
            process.stdout.write(`${JSON.stringify(hookSuccessResponse(argEvent))}\n`);
            return;
        }
        let parsed;
        try {
            parsed = JSON.parse(rawText);
        }
        catch {
            appendDiagnosticLog(paths.logPath, 'warn', 'Received invalid JSON on hook stdin');
            process.stdout.write(`${JSON.stringify(hookSuccessResponse(argEvent))}\n`);
            return;
        }
        const inferredEvent = argEvent ??
            (typeof parsed === 'object' &&
                parsed !== null &&
                typeof parsed.hookEventName === 'string' &&
                VALID_EVENTS.has(parsed.hookEventName)
                ? parsed.hookEventName
                : null);
        if (!inferredEvent) {
            appendDiagnosticLog(paths.logPath, 'warn', 'Unable to determine hookEventName');
            process.stdout.write('{}\n');
            return;
        }
        const convId = typeof parsed === 'object' &&
            parsed !== null &&
            typeof parsed.conversationId === 'string'
            ? parsed.conversationId
            : undefined;
        if (inferredEvent === 'SessionStart' && convId) {
            recordSessionStart(convId, paths.sessionTimesPath);
        }
        const durationMs = inferredEvent === 'Stop' && convId ? getSessionDurationMs(convId, paths.sessionTimesPath) : undefined;
        let transcriptSize;
        let lastUserInputStep;
        let hasPendingBackgroundTasks = false;
        if (inferredEvent === 'Stop' &&
            typeof parsed === 'object' &&
            parsed !== null &&
            typeof parsed.transcriptPath === 'string') {
            const meta = readTranscriptMetadata(parsed.transcriptPath);
            transcriptSize = meta.transcriptSize;
            lastUserInputStep = meta.lastUserInputStep;
            hasPendingBackgroundTasks = meta.hasPendingBackgroundTasks;
        }
        const detection = classifyHookEvent(inferredEvent, parsed, {
            durationMs,
            transcriptSize,
            lastUserInputStep,
            hasPendingBackgroundTasks,
        });
        if (detection.action === 'ignore') {
            if (detection.reason === 'background_tasks_active') {
                appendDiagnosticLog(paths.logPath, 'info', 'Suppressed intermediate Stop while background task active', {
                    reason: detection.reason,
                    hasPendingBackgroundTasks,
                });
            }
            process.stdout.write(`${JSON.stringify(hookSuccessResponse(inferredEvent))}\n`);
            return;
        }
        const token = readSharedToken(paths.tokenPath);
        if (!token) {
            // Desktop app has not initialized ipc.token yet; fail open cleanly.
            appendDiagnosticLog(paths.logPath, 'info', 'IPC token not present; desktop app likely not started', {
                eventType: detection.event.eventType,
            });
            process.stdout.write(`${JSON.stringify(hookSuccessResponse(inferredEvent))}\n`);
            return;
        }
        // Deduplicate local retries before sending over IPC, except session.started which
        // may be re-emitted on reconnect checks.
        if (detection.event.eventType !== 'session.started' &&
            checkAndRecordDedup(detection.event.eventId, paths.dedupCachePath)) {
            appendDiagnosticLog(paths.logPath, 'info', 'Suppressed duplicate event in plugin bridge', {
                eventId: detection.event.eventId,
                eventType: detection.event.eventType,
            });
            process.stdout.write(`${JSON.stringify(hookSuccessResponse(inferredEvent))}\n`);
            return;
        }
        if (process.platform !== 'win32' && !fs.existsSync(paths.socketPath)) {
            appendDiagnosticLog(paths.logPath, 'info', 'IPC socket unavailable; desktop app not running', {
                eventType: detection.event.eventType,
            });
            process.stdout.write(`${JSON.stringify(hookSuccessResponse(inferredEvent))}\n`);
            return;
        }
        const signed = signEvent(detection.event, token);
        const sendResult = await sendIpcEvent(signed, paths.socketPath, 800);
        if (!sendResult.delivered) {
            appendDiagnosticLog(paths.logPath, sendResult.unreachable ? 'info' : 'warn', 'IPC send incomplete', {
                eventType: signed.eventType,
                error: sendResult.error ?? 'unknown',
            });
        }
        process.stdout.write(`${JSON.stringify(hookSuccessResponse(inferredEvent))}\n`);
    }
    catch (err) {
        appendDiagnosticLog(paths.logPath, 'error', 'Unhandled error in hook-handler', {
            error: err instanceof Error ? err.message : String(err),
        });
        process.stdout.write(`${JSON.stringify(hookSuccessResponse(argEvent))}\n`);
    }
}
void main();
