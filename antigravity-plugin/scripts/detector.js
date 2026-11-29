import crypto from 'node:crypto';
import path from 'node:path';
const FAILURE_TERMINATION_REASONS = new Set([
    'ERROR',
    'MAX_INVOCATIONS',
    'MAX_FORCED_INVOCATIONS',
    'MAX_TOKEN_BUDGET_EXCEEDED',
]);
const SUPPORTED_INPUT_TOOLS = new Set(['ask_question', 'ask_permission']);
export function detectIdeSurface(transcriptPath) {
    if (!transcriptPath || typeof transcriptPath !== 'string') {
        return 'unknown';
    }
    const normalized = transcriptPath.replace(/\\/g, '/');
    if (normalized.includes('/.gemini/antigravity-ide/')) {
        return 'ide';
    }
    if (normalized.includes('/.gemini/antigravity-cli/')) {
        return 'cli';
    }
    if (normalized.includes('/.gemini/antigravity/')) {
        return 'app';
    }
    return 'unknown';
}
export function extractWorkspaceName(workspacePaths, cwd) {
    if (Array.isArray(workspacePaths)) {
        for (const candidate of workspacePaths) {
            if (typeof candidate === 'string' && candidate.trim().length > 0) {
                const base = path.basename(candidate.trim());
                if (base.length > 0) {
                    return base.slice(0, 128);
                }
            }
        }
    }
    if (typeof cwd === 'string' && cwd.trim().length > 0) {
        const base = path.basename(cwd.trim());
        if (base.length > 0) {
            return base.slice(0, 128);
        }
    }
    return 'Workspace';
}
/**
 * Produces a short, privacy-safe single-line preview without code blocks,
 * long paths, or credential-like tokens.
 */
export function sanitizePreview(raw, maxLen = 80) {
    if (typeof raw !== 'string') {
        return undefined;
    }
    let text = raw
        .replace(/```[\s\S]*?```/g, ' ')
        .replace(/`[^`]*`/g, ' ')
        .replace(/\b(?:Bearer\s+)?[A-Za-z0-9_-]{24,}\b/g, '[redacted]')
        .replace(/https?:\/\/\S+/g, '[url]')
        .replace(/\s+/g, ' ')
        .trim();
    if (text.length === 0) {
        return undefined;
    }
    if (text.length > maxLen) {
        text = `${text.slice(0, maxLen - 1).trimEnd()}…`;
    }
    return text;
}
export function computeEventId(seed) {
    return crypto.createHash('sha256').update(seed, 'utf8').digest('hex');
}
function isPlainObject(value) {
    return typeof value === 'object' && value !== null && !Array.isArray(value);
}
function extractQuestionPreview(args) {
    if (!args)
        return undefined;
    const questions = args.questions;
    if (!Array.isArray(questions) || questions.length === 0)
        return undefined;
    const first = questions[0];
    if (isPlainObject(first) && typeof first.question === 'string') {
        return sanitizePreview(first.question, 80);
    }
    return undefined;
}
function extractPermissionPreview(args) {
    if (!args)
        return undefined;
    const action = typeof args.Action === 'string' ? args.Action.trim() : '';
    const reason = typeof args.Reason === 'string' ? args.Reason.trim() : '';
    const combined = [action, reason].filter(Boolean).join(': ');
    return combined.length > 0 ? sanitizePreview(combined, 80) : undefined;
}
export function analyzeTranscriptTurn(tailText) {
    if (!tailText || tailText.trim().length === 0) {
        return { hasPendingBackgroundTasks: false };
    }
    let lastUserInputStep;
    const pendingTasks = new Set();
    let ignoreNextDaemonTask = false;
    for (const rawLine of tailText.split('\n')) {
        const trimmed = rawLine.trim();
        if (!trimmed.startsWith('{')) {
            continue;
        }
        let entry;
        try {
            const parsed = JSON.parse(trimmed);
            if (!isPlainObject(parsed)) {
                continue;
            }
            entry = parsed;
        }
        catch {
            continue;
        }
        const stepType = typeof entry.type === 'string' ? entry.type : '';
        const stepIndex = typeof entry.step_index === 'number' && Number.isFinite(entry.step_index)
            ? Math.floor(entry.step_index)
            : undefined;
        if (stepType === 'USER_INPUT') {
            pendingTasks.clear();
            ignoreNextDaemonTask = false;
            if (stepIndex !== undefined) {
                lastUserInputStep = stepIndex;
            }
            continue;
        }
        if (stepType === 'PLANNER_RESPONSE' && Array.isArray(entry.tool_calls)) {
            let sawRunCommand = false;
            let sawNonDaemonAsync = false;
            for (const tc of entry.tool_calls) {
                if (!isPlainObject(tc) || typeof tc.name !== 'string')
                    continue;
                if (tc.name === 'run_command') {
                    sawRunCommand = true;
                    const args = isPlainObject(tc.args) ? tc.args : undefined;
                    const isDaemon = args?.IsDaemon === true || args?.IsDaemon === 'true';
                    if (!isDaemon) {
                        sawNonDaemonAsync = true;
                    }
                }
                else if (tc.name === 'invoke_subagent') {
                    sawNonDaemonAsync = true;
                }
            }
            ignoreNextDaemonTask = sawRunCommand && !sawNonDaemonAsync;
            continue;
        }
        if (stepType === 'GENERIC' && typeof entry.content === 'string') {
            const bgRegex = /Tool is running as a background task with task id:\s*([^\s\n]+)/g;
            let match;
            while ((match = bgRegex.exec(entry.content)) !== null) {
                if (!ignoreNextDaemonTask && match[1]) {
                    pendingTasks.add(match[1].trim());
                }
            }
            continue;
        }
        if (stepType === 'SYSTEM_MESSAGE' && typeof entry.content === 'string') {
            const finishedRegex = /Task id "([^"]+)" finished/g;
            let match;
            while ((match = finishedRegex.exec(entry.content)) !== null) {
                if (match[1]) {
                    pendingTasks.delete(match[1].trim());
                }
            }
            const senderRegex = /\bsender=([^\s\n]+)/g;
            while ((match = senderRegex.exec(entry.content)) !== null) {
                if (match[1]) {
                    pendingTasks.delete(match[1].trim());
                }
            }
        }
    }
    return {
        ...(lastUserInputStep !== undefined ? { lastUserInputStep } : {}),
        hasPendingBackgroundTasks: pendingTasks.size > 0,
    };
}
export function classifyHookEvent(hookEventName, rawPayload, options) {
    if (!isPlainObject(rawPayload)) {
        return { action: 'ignore', reason: 'malformed_payload_not_object' };
    }
    const payload = rawPayload;
    if (typeof payload.conversationId !== 'string' || payload.conversationId.trim().length === 0) {
        return { action: 'ignore', reason: 'missing_conversation_id' };
    }
    if (typeof payload.hookEventName === 'string' &&
        payload.hookEventName.length > 0 &&
        payload.hookEventName !== hookEventName) {
        return { action: 'ignore', reason: 'hook_event_mismatch' };
    }
    const conversationId = payload.conversationId.trim().slice(0, 128);
    const workspaceName = extractWorkspaceName(payload.workspacePaths, payload.cwd);
    const ideSurface = detectIdeSurface(payload.transcriptPath);
    const modelName = typeof payload.modelName === 'string' && payload.modelName.trim().length > 0
        ? payload.modelName.trim().slice(0, 128)
        : undefined;
    const timestamp = (options?.now ?? new Date()).toISOString();
    const nonce = options?.nonce ?? crypto.randomBytes(16).toString('hex');
    const baseMetadata = {
        conversationId,
        workspaceName,
        ...(modelName ? { modelName } : {}),
        ideSurface,
    };
    if (hookEventName === 'SessionStart') {
        const event = {
            schemaVersion: '1.0',
            eventId: computeEventId(`session_start:${conversationId}`),
            eventType: 'session.started',
            subtype: 'session_start',
            sourceHook: 'SessionStart',
            timestamp,
            nonce,
            metadata: baseMetadata,
        };
        return { action: 'emit', event };
    }
    if (hookEventName === 'PreToolUse') {
        const pre = rawPayload;
        if (!isPlainObject(pre.toolCall) || typeof pre.toolCall.name !== 'string') {
            return { action: 'ignore', reason: 'missing_tool_call' };
        }
        const toolName = pre.toolCall.name.trim();
        if (!SUPPORTED_INPUT_TOOLS.has(toolName)) {
            // Critical guardrail: Antigravity's PreToolUse does not expose whether
            // general tools (e.g. run_command, write_to_file) will prompt the user or
            // auto-run. Do not emit false-positive approval notifications.
            return { action: 'ignore', reason: 'unsupported_implicit_approval_tool' };
        }
        const stepIdx = typeof pre.stepIdx === 'number' && Number.isFinite(pre.stepIdx) ? pre.stepIdx : 0;
        const callKey = typeof pre.toolCall.id === 'string' && pre.toolCall.id.length > 0 ? pre.toolCall.id : toolName;
        const args = isPlainObject(pre.toolCall.args) ? pre.toolCall.args : undefined;
        if (toolName === 'ask_question') {
            const taskPreview = extractQuestionPreview(args) ?? sanitizePreview(payload.lastUserInput, 80);
            return {
                action: 'emit',
                event: {
                    schemaVersion: '1.0',
                    eventId: computeEventId(`pre_tool:${conversationId}:${stepIdx}:${callKey}`),
                    eventType: 'agent.input_required',
                    subtype: 'ask_question',
                    sourceHook: 'PreToolUse',
                    timestamp,
                    nonce,
                    metadata: {
                        ...baseMetadata,
                        toolName: 'ask_question',
                        ...(taskPreview ? { taskPreview } : {}),
                    },
                },
            };
        }
        const taskPreview = extractPermissionPreview(args) ?? sanitizePreview(payload.lastUserInput, 80);
        return {
            action: 'emit',
            event: {
                schemaVersion: '1.0',
                eventId: computeEventId(`pre_tool:${conversationId}:${stepIdx}:${callKey}`),
                eventType: 'agent.approval_required',
                subtype: 'ask_permission',
                sourceHook: 'PreToolUse',
                timestamp,
                nonce,
                metadata: {
                    ...baseMetadata,
                    toolName: 'ask_permission',
                    ...(taskPreview ? { taskPreview } : {}),
                },
            },
        };
    }
    if (hookEventName === 'PostToolUse') {
        const post = rawPayload;
        if (!isPlainObject(post.toolCall) || typeof post.toolCall.name !== 'string') {
            return { action: 'ignore', reason: 'missing_tool_call' };
        }
        const toolName = post.toolCall.name.trim();
        if (!SUPPORTED_INPUT_TOOLS.has(toolName)) {
            return { action: 'ignore', reason: 'untracked_post_tool' };
        }
        const stepIdx = typeof post.stepIdx === 'number' && Number.isFinite(post.stepIdx) ? post.stepIdx : 0;
        const callKey = typeof post.toolCall.id === 'string' && post.toolCall.id.length > 0 ? post.toolCall.id : toolName;
        return {
            action: 'emit',
            event: {
                schemaVersion: '1.0',
                eventId: computeEventId(`post_tool:${conversationId}:${stepIdx}:${callKey}`),
                eventType: 'agent.input_resolved',
                subtype: toolName,
                sourceHook: 'PostToolUse',
                timestamp,
                nonce,
                metadata: {
                    ...baseMetadata,
                    toolName: toolName,
                },
            },
        };
    }
    // Stop hook
    const stop = rawPayload;
    const terminationReason = typeof stop.terminationReason === 'string' && stop.terminationReason.trim().length > 0
        ? stop.terminationReason.trim().slice(0, 64)
        : 'UNKNOWN';
    if (terminationReason === 'USER_CANCELED') {
        return { action: 'ignore', reason: 'user_canceled' };
    }
    const executionNum = typeof stop.executionNum === 'number' && Number.isFinite(stop.executionNum) ? stop.executionNum : 0;
    const hasErrorText = typeof stop.error === 'string' && stop.error.trim().length > 0;
    const isFailure = FAILURE_TERMINATION_REASONS.has(terminationReason) || hasErrorText;
    if (!isFailure && (stop.fullyIdle === false || options?.hasPendingBackgroundTasks === true)) {
        return { action: 'ignore', reason: 'background_tasks_active' };
    }
    const taskPreview = sanitizePreview(payload.lastUserInput, 80);
    const inputHash = computeEventId(typeof payload.lastUserInput === 'string' ? payload.lastUserInput : '').slice(0, 16);
    const transcriptSize = typeof options?.transcriptSize === 'number' && Number.isFinite(options.transcriptSize)
        ? Math.max(0, Math.floor(options.transcriptSize))
        : 0;
    const turnKey = typeof options?.lastUserInputStep === 'number' && Number.isFinite(options.lastUserInputStep)
        ? `turn:${Math.floor(options.lastUserInputStep)}:${terminationReason}`
        : `${executionNum}:${terminationReason}:${inputHash}:${transcriptSize}`;
    return {
        action: 'emit',
        event: {
            schemaVersion: '1.0',
            eventId: computeEventId(`stop:${conversationId}:${turnKey}`),
            eventType: isFailure ? 'task.failed' : 'task.completed',
            subtype: isFailure
                ? terminationReason.toLowerCase()
                : terminationReason === 'NO_TOOL_CALL' || terminationReason === 'model_stop'
                    ? 'normal_stop'
                    : terminationReason.toLowerCase(),
            sourceHook: 'Stop',
            timestamp,
            nonce,
            metadata: {
                ...baseMetadata,
                terminationReason,
                ...(typeof stop.fullyIdle === 'boolean' ? { fullyIdle: stop.fullyIdle } : {}),
                ...(typeof options?.durationMs === 'number' && options.durationMs >= 0
                    ? { durationMs: Math.round(options.durationMs) }
                    : {}),
                ...(taskPreview ? { taskPreview } : {}),
            },
        },
    };
}
