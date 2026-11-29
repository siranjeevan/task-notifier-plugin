import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(__dirname, '..', '..');

const { analyzeTranscriptTurn, classifyHookEvent, detectIdeSurface, extractWorkspaceName, sanitizePreview } = await import(
  path.join(repoRoot, 'antigravity-plugin', 'scripts', 'detector.js')
);
const { canonicalSigningString, checkAndRecordDedup, signEvent } = await import(
  path.join(repoRoot, 'antigravity-plugin', 'scripts', 'bridge.js')
);

test('detectIdeSurface resolves IDE, App, and CLI transcript paths', () => {
  assert.equal(
    detectIdeSurface('/Users/dev/.gemini/antigravity-ide/brain/123/.system_generated/logs/transcript.jsonl'),
    'ide'
  );
  assert.equal(
    detectIdeSurface('/Users/dev/.gemini/antigravity-cli/brain/123/.system_generated/logs/transcript.jsonl'),
    'cli'
  );
  assert.equal(
    detectIdeSurface('/Users/dev/.gemini/antigravity/brain/123/.system_generated/logs/transcript.jsonl'),
    'app'
  );
  assert.equal(detectIdeSurface(undefined), 'unknown');
});

test('extractWorkspaceName strips parent directory paths for privacy', () => {
  assert.equal(extractWorkspaceName(['/Users/alice/secret-client/notify'], '/tmp'), 'notify');
  assert.equal(extractWorkspaceName([], '/Users/alice/projects/alpha'), 'alpha');
  assert.equal(extractWorkspaceName(undefined, undefined), 'Workspace');
});

test('sanitizePreview removes code blocks, secrets, and URLs and truncates to 80 chars', () => {
  const input =
    'Fix auth ```ts\nconst k = "secret";\n``` using Bearer abcdefghijklmnopqrstuvwxyz123456 at https://internal.example.com/path and finish cleanly';
  const cleaned = sanitizePreview(input, 80);
  assert.ok(cleaned);
  assert.ok(cleaned.length <= 80);
  assert.equal(cleaned.includes('const k'), false);
  assert.equal(cleaned.includes('abcdefghijklmnopqrstuvwxyz'), false);
  assert.equal(cleaned.includes('https://internal'), false);
});

test('classifyHookEvent classifies normal Stop as task.completed with deterministic eventId', () => {
  const payload = {
    conversationId: 'conv-1111',
    workspacePaths: ['/Users/dev/work/notify'],
    transcriptPath: '/Users/dev/.gemini/antigravity-ide/brain/conv-1111/transcript.jsonl',
    modelName: 'gemini-4-hydrogen',
    lastUserInput: 'Build the notification engine',
    hookEventName: 'Stop',
    executionNum: 2,
    terminationReason: 'NO_TOOL_CALL',
    fullyIdle: true,
  };

  const res1 = classifyHookEvent('Stop', payload, {
    now: new Date('2026-11-29T10:00:00.000Z'),
    nonce: '0'.repeat(32),
    durationMs: 4200,
  });
  const res2 = classifyHookEvent('Stop', payload, {
    now: new Date('2026-11-29T10:00:05.000Z'),
    nonce: '1'.repeat(32),
    durationMs: 4200,
  });

  assert.equal(res1.action, 'emit');
  assert.equal(res2.action, 'emit');
  assert.equal(res1.event.eventType, 'task.completed');
  assert.equal(res1.event.subtype, 'normal_stop');
  assert.equal(res1.event.metadata.workspaceName, 'notify');
  assert.equal(res1.event.metadata.ideSurface, 'ide');
  assert.equal(res1.event.metadata.durationMs, 4200);
  assert.equal(res1.event.eventId, res2.event.eventId);

  // Subsequent turn in the same conversation (executionNum resets to 1) must get a fresh eventId
  const nextTurnSameConv = classifyHookEvent(
    'Stop',
    { ...payload, executionNum: 1, lastUserInput: 'hi' },
    { transcriptSize: 1024 }
  );
  const firstTurnLike = classifyHookEvent(
    'Stop',
    { ...payload, executionNum: 1 },
    { transcriptSize: 512 }
  );
  assert.equal(nextTurnSameConv.action, 'emit');
  assert.equal(firstTurnLike.action, 'emit');
  assert.notEqual(nextTurnSameConv.event.eventId, firstTurnLike.event.eventId);
});

test('classifyHookEvent ignores USER_CANCELED Stop events', () => {
  const res = classifyHookEvent('Stop', {
    conversationId: 'conv-2222',
    terminationReason: 'USER_CANCELED',
  });
  assert.equal(res.action, 'ignore');
  assert.equal(res.reason, 'user_canceled');
});

test('classifyHookEvent classifies ERROR Stop as task.failed', () => {
  const res = classifyHookEvent('Stop', {
    conversationId: 'conv-3333',
    terminationReason: 'ERROR',
    error: 'network timeout',
    executionNum: 1,
  });
  assert.equal(res.action, 'emit');
  assert.equal(res.event.eventType, 'task.failed');
  assert.equal(res.event.subtype, 'error');
});

test('classifyHookEvent classifies ask_question and ask_permission and rejects run_command', () => {
  const qRes = classifyHookEvent('PreToolUse', {
    conversationId: 'conv-4444',
    stepIdx: 5,
    toolCall: {
      id: 'tool_q1',
      name: 'ask_question',
      args: { questions: [{ question: 'Which environment should we deploy to?' }] },
    },
  });
  assert.equal(qRes.action, 'emit');
  assert.equal(qRes.event.eventType, 'agent.input_required');
  assert.equal(qRes.event.metadata.toolName, 'ask_question');
  assert.equal(qRes.event.metadata.taskPreview, 'Which environment should we deploy to?');

  const pRes = classifyHookEvent('PreToolUse', {
    conversationId: 'conv-4444',
    stepIdx: 6,
    toolCall: {
      id: 'tool_p1',
      name: 'ask_permission',
      args: { Action: 'write_file', Reason: 'Update ~/.zshrc' },
    },
  });
  assert.equal(pRes.action, 'emit');
  assert.equal(pRes.event.eventType, 'agent.approval_required');
  assert.equal(pRes.event.metadata.toolName, 'ask_permission');

  // Critical false-positive prevention check
  const cmdRes = classifyHookEvent('PreToolUse', {
    conversationId: 'conv-4444',
    stepIdx: 7,
    toolCall: {
      id: 'tool_cmd1',
      name: 'run_command',
      args: { CommandLine: 'npm test' },
    },
  });
  assert.equal(cmdRes.action, 'ignore');
  assert.equal(cmdRes.reason, 'unsupported_implicit_approval_tool');
});

test('signEvent generates valid HMAC-SHA256 matching canonical string', () => {
  const res = classifyHookEvent('SessionStart', { conversationId: 'conv-5555' });
  assert.equal(res.action, 'emit');
  const token = 'ab'.repeat(32);
  const signed = signEvent(res.event, token);
  const expected = crypto
    .createHmac('sha256', Buffer.from(token, 'utf8'))
    .update(canonicalSigningString(res.event), 'utf8')
    .digest('hex');
  assert.equal(signed.signature, expected);
});

test('checkAndRecordDedup suppresses repeated eventId within TTL', () => {
  const tempDir = fs.mkdtempSync(path.join(os.tmpdir(), 'agy-dedup-'));
  const cachePath = path.join(tempDir, 'dedup.json');
  try {
    const id = 'a'.repeat(64);
    assert.equal(checkAndRecordDedup(id, cachePath, 1000), false);
    assert.equal(checkAndRecordDedup(id, cachePath, 2000), true);
    assert.equal(checkAndRecordDedup('b'.repeat(64), cachePath, 2000), false);
  } finally {
    fs.rmSync(tempDir, { recursive: true, force: true });
  }
});

test('Stop suppresses premature completion while fullyIdle is false or background tasks remain active', () => {
  const basePayload = {
    conversationId: 'conv-bg-1',
    terminationReason: 'NO_TOOL_CALL',
    lastUserInput: 'Fix design and run lint build',
    executionNum: 1,
  };

  const notIdle = classifyHookEvent('Stop', { ...basePayload, fullyIdle: false });
  assert.equal(notIdle.action, 'ignore');
  assert.equal(notIdle.reason, 'background_tasks_active');

  const pendingTurn = analyzeTranscriptTurn(
    [
      JSON.stringify({ step_index: 441, type: 'USER_INPUT', content: 'Fix design' }),
      JSON.stringify({
        step_index: 445,
        type: 'PLANNER_RESPONSE',
        tool_calls: [{ name: 'run_command', args: { CommandLine: 'npm run lint && npm run build' } }],
      }),
      JSON.stringify({
        step_index: 447,
        type: 'GENERIC',
        content: 'Tool is running as a background task with task id: conv-bg-1/task-447',
      }),
      JSON.stringify({ step_index: 448, type: 'PLANNER_RESPONSE', content: 'Waiting for build...' }),
    ].join('\n')
  );
  assert.equal(pendingTurn.lastUserInputStep, 441);
  assert.equal(pendingTurn.hasPendingBackgroundTasks, true);

  const premature = classifyHookEvent('Stop', { ...basePayload, fullyIdle: true }, pendingTurn);
  assert.equal(premature.action, 'ignore');
  assert.equal(premature.reason, 'background_tasks_active');

  const completedTurn = analyzeTranscriptTurn(
    [
      JSON.stringify({ step_index: 441, type: 'USER_INPUT', content: 'Fix design' }),
      JSON.stringify({
        step_index: 445,
        type: 'PLANNER_RESPONSE',
        tool_calls: [{ name: 'run_command', args: { CommandLine: 'npm run lint && npm run build' } }],
      }),
      JSON.stringify({
        step_index: 447,
        type: 'GENERIC',
        content: 'Tool is running as a background task with task id: conv-bg-1/task-447',
      }),
      JSON.stringify({
        step_index: 449,
        type: 'SYSTEM_MESSAGE',
        content: 'Task id "conv-bg-1/task-447" finished with result: exit 0',
      }),
      JSON.stringify({ step_index: 450, type: 'PLANNER_RESPONSE', content: 'Build passed.' }),
    ].join('\n')
  );
  assert.equal(completedTurn.lastUserInputStep, 441);
  assert.equal(completedTurn.hasPendingBackgroundTasks, false);

  const finalStop = classifyHookEvent('Stop', { ...basePayload, fullyIdle: true }, completedTurn);
  assert.equal(finalStop.action, 'emit');
  assert.equal(finalStop.event.eventType, 'task.completed');

  // A repeated Stop for the same USER_INPUT step produces the same eventId (deduped),
  // whereas a new USER_INPUT step with identical prompt text emits a fresh eventId.
  const duplicateStopSameTurn = classifyHookEvent(
    'Stop',
    { ...basePayload, fullyIdle: true, executionNum: 2 },
    { lastUserInputStep: 441, hasPendingBackgroundTasks: false }
  );
  assert.equal(duplicateStopSameTurn.action, 'emit');
  assert.equal(duplicateStopSameTurn.event.eventId, finalStop.event.eventId);

  const nextUserTurn = classifyHookEvent(
    'Stop',
    { ...basePayload, fullyIdle: true, executionNum: 1 },
    { lastUserInputStep: 451, hasPendingBackgroundTasks: false }
  );
  assert.equal(nextUserTurn.action, 'emit');
  assert.notEqual(nextUserTurn.event.eventId, finalStop.event.eventId);

  // Explicit IsDaemon background servers should not block task completion alerts.
  const daemonTurn = analyzeTranscriptTurn(
    [
      JSON.stringify({ step_index: 500, type: 'USER_INPUT', content: 'Start server' }),
      JSON.stringify({
        step_index: 501,
        type: 'PLANNER_RESPONSE',
        tool_calls: [{ name: 'run_command', args: { CommandLine: 'npm run dev', IsDaemon: true } }],
      }),
      JSON.stringify({
        step_index: 502,
        type: 'GENERIC',
        content: 'Tool is running as a background task with task id: conv-bg-1/task-502',
      }),
    ].join('\n')
  );
  assert.equal(daemonTurn.hasPendingBackgroundTasks, false);
});
