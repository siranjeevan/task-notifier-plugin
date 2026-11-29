import test from 'node:test';
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import net from 'node:net';
import os from 'node:os';
import path from 'node:path';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { fileURLToPath } from 'node:url';

const execFileAsync = promisify(execFile);
const __dirname = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(__dirname, '..', '..');
const pluginRoot = path.join(repoRoot, 'antigravity-plugin');
const runHookScript = path.join(pluginRoot, 'scripts', 'run-hook.sh');

const { canonicalSigningString } = await import(
  path.join(pluginRoot, 'scripts', 'bridge.js')
);

function startMockSecureIpcServer(runDir, token) {
  const socketPath = path.join(runDir, 'events.sock');
  if (fs.existsSync(socketPath)) {
    fs.unlinkSync(socketPath);
  }

  const received = [];
  const seenIds = new Set();
  const seenNonces = new Set();

  const server = net.createServer((socket) => {
    let data = '';
    socket.on('data', (chunk) => {
      data += chunk.toString('utf8');
      const idx = data.indexOf('\n');
      if (idx === -1) return;
      const line = data.slice(0, idx).trim();
      let parsed;
      try {
        parsed = JSON.parse(line);
      } catch {
        socket.end(JSON.stringify({ ok: false, error: 'invalid_json' }) + '\n');
        return;
      }

      const expectedSig = crypto
        .createHmac('sha256', Buffer.from(token, 'utf8'))
        .update(canonicalSigningString(parsed), 'utf8')
        .digest('hex');

      if (parsed.signature !== expectedSig) {
        socket.end(JSON.stringify({ ok: false, error: 'hmac_verification_failed' }) + '\n');
        return;
      }
      if (seenNonces.has(parsed.nonce)) {
        socket.end(JSON.stringify({ ok: false, error: 'nonce_replayed' }) + '\n');
        return;
      }
      seenNonces.add(parsed.nonce);

      if (parsed.eventType !== 'session.started' && seenIds.has(parsed.eventId)) {
        socket.end(JSON.stringify({ ok: true, eventId: parsed.eventId, status: 'duplicate' }) + '\n');
        return;
      }
      seenIds.add(parsed.eventId);
      received.push(parsed);
      socket.end(JSON.stringify({ ok: true, eventId: parsed.eventId, status: 'accepted' }) + '\n');
    });
  });

  return new Promise((resolve) => {
    server.listen(socketPath, () => {
      fs.chmodSync(socketPath, 0o600);
      resolve({ server, socketPath, received });
    });
  });
}

async function runPluginHook(hookEvent, payloadObj, envOverrides) {
  const child = execFileAsync(runHookScript, ['--event', hookEvent], {
    cwd: pluginRoot,
    env: { ...process.env, ...envOverrides },
    timeout: 5000,
  });
  child.child.stdin.write(JSON.stringify(payloadObj));
  child.child.stdin.end();
  const { stdout } = await child;
  return JSON.parse(stdout.trim());
}

test('Integration: Task Completion, Input Required, Deduplication, IDE Restart, and Privacy', async () => {
  const tempRoot = fs.mkdtempSync(path.join(os.tmpdir(), 'agy-int-'));
  const runDir = path.join(tempRoot, 'run');
  const pluginData = path.join(tempRoot, 'plugin-data');
  fs.mkdirSync(runDir, { recursive: true, mode: 0o700 });
  fs.mkdirSync(pluginData, { recursive: true, mode: 0o700 });

  const token = crypto.randomBytes(32).toString('hex');
  const tokenPath = path.join(runDir, 'ipc.token');
  fs.writeFileSync(tokenPath, token, { mode: 0o600 });

  const env = {
    ANTIGRAVITY_NOTIFIER_RUN_DIR: runDir,
    PLUGIN_DATA: pluginData,
  };

  let mock = await startMockSecureIpcServer(runDir, token);

  try {
    // 1. SessionStart + Task Completion (Stop)
    const sessionOut = await runPluginHook(
      'SessionStart',
      {
        conversationId: 'int-conv-1',
        workspacePaths: ['/Users/dev/repos/secret-project'],
        transcriptPath: '/Users/dev/.gemini/antigravity-ide/brain/int-conv-1/transcript.jsonl',
        modelName: 'gemini-4-hydrogen',
      },
      env
    );
    assert.deepEqual(sessionOut, {});

    const stopPayload = {
      conversationId: 'int-conv-1',
      workspacePaths: ['/Users/dev/repos/secret-project'],
      transcriptPath: '/Users/dev/.gemini/antigravity-ide/brain/int-conv-1/transcript.jsonl',
      modelName: 'gemini-4-hydrogen',
      lastUserInput: 'Implement feature X without storing ```const a = 1;``` source code',
      executionNum: 1,
      terminationReason: 'NO_TOOL_CALL',
      fullyIdle: true,
    };
    const stopOut = await runPluginHook('Stop', stopPayload, env);
    assert.deepEqual(stopOut, {});

    // 2. Duplicate Prevention: send exact same Stop twice
    const dupStopOut = await runPluginHook('Stop', stopPayload, env);
    assert.deepEqual(dupStopOut, {});

    // 2b. Second turn in the SAME conversationId (executionNum: 1) must NOT be suppressed
    const turn2Out = await runPluginHook(
      'Stop',
      {
        ...stopPayload,
        lastUserInput: 'hi',
      },
      env
    );
    assert.deepEqual(turn2Out, {});

    // 3. Input Required (ask_question) + Non-false-positive (run_command)
    const questionOut = await runPluginHook(
      'PreToolUse',
      {
        conversationId: 'int-conv-1',
        stepIdx: 3,
        toolCall: {
          id: 'call_q1',
          name: 'ask_question',
          args: { questions: [{ question: 'Proceed with database migration?' }] },
        },
      },
      env
    );
    assert.deepEqual(questionOut, { decision: 'allow' });

    const cmdOut = await runPluginHook(
      'PreToolUse',
      {
        conversationId: 'int-conv-1',
        stepIdx: 4,
        toolCall: {
          id: 'call_cmd1',
          name: 'run_command',
          args: { CommandLine: 'git status' },
        },
      },
      env
    );
    assert.deepEqual(cmdOut, { decision: 'allow' });

    assert.equal(mock.received.length, 4); // session.started, task.completed (turn 1), task.completed (turn 2), agent.input_required
    assert.equal(mock.received[0].eventType, 'session.started');
    assert.equal(mock.received[1].eventType, 'task.completed');
    assert.equal(mock.received[2].eventType, 'task.completed');
    assert.equal(mock.received[3].eventType, 'agent.input_required');

    // Privacy check: no full workspace path, no code block
    const stopMeta = mock.received[1].metadata;
    assert.equal(stopMeta.workspaceName, 'secret-project');
    assert.equal(JSON.stringify(mock.received).includes('/Users/dev/repos'), false);
    assert.equal(JSON.stringify(mock.received).includes('const a = 1'), false);

    // 4. Forged message rejection
    await new Promise((resolve) => {
      const sock = net.createConnection({ path: mock.socketPath });
      let buf = '';
      sock.on('connect', () => {
        const forged = { ...mock.received[1], nonce: 'f'.repeat(32), signature: '0'.repeat(64) };
        sock.write(JSON.stringify(forged) + '\n');
      });
      sock.on('data', (chunk) => {
        buf += chunk.toString('utf8');
      });
      sock.on('end', () => {
        const ack = JSON.parse(buf.trim());
        assert.equal(ack.ok, false);
        assert.equal(ack.error, 'hmac_verification_failed');
        resolve();
      });
    });

    // 5. IDE Restart simulation: restart IPC server and ensure hook reconnects automatically
    await new Promise((resolve) => mock.server.close(resolve));
    mock = await startMockSecureIpcServer(runDir, token);

    const stopAfterRestart = await runPluginHook(
      'Stop',
      {
        conversationId: 'int-conv-2',
        workspacePaths: ['/Users/dev/repos/secret-project'],
        executionNum: 1,
        terminationReason: 'NO_TOOL_CALL',
        fullyIdle: true,
      },
      env
    );
    assert.deepEqual(stopAfterRestart, {});
    assert.equal(mock.received.length, 1);
    assert.equal(mock.received[0].eventType, 'task.completed');
  } finally {
    await new Promise((resolve) => mock.server.close(resolve));
    fs.rmSync(tempRoot, { recursive: true, force: true });
  }
});
