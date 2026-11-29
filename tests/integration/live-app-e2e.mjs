import assert from 'node:assert/strict';
import fs from 'node:fs';
import net from 'node:net';
import os from 'node:os';
import path from 'node:path';
import { execFile, spawn } from 'node:child_process';
import { promisify } from 'node:util';
import { fileURLToPath } from 'node:url';

const execFileAsync = promisify(execFile);
const __dirname = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(__dirname, '..', '..');

const releaseAppPath = path.join(
  repoRoot,
  'app',
  'build',
  'macos',
  'Build',
  'Products',
  'Release',
  'antigravity_task_notifier.app'
);
const debugAppPath = path.join(
  repoRoot,
  'app',
  'build',
  'macos',
  'Build',
  'Products',
  'Debug',
  'antigravity_task_notifier.app'
);

const appBundlePath = fs.existsSync(releaseAppPath) ? releaseAppPath : debugAppPath;
assert.ok(fs.existsSync(appBundlePath), `Built .app not found at ${releaseAppPath} or ${debugAppPath}`);

const executablePath = path.join(appBundlePath, 'Contents', 'MacOS', 'antigravity_task_notifier');
const bundledPluginPath = path.join(appBundlePath, 'Contents', 'Resources', 'antigravity-plugin');
const bundledRunHook = path.join(bundledPluginPath, 'scripts', 'run-hook.sh');

assert.ok(fs.existsSync(executablePath), `Executable missing: ${executablePath}`);
assert.ok(fs.existsSync(bundledRunHook), `Bundled plugin run-hook.sh missing: ${bundledRunHook}`);

const testHome = fs.mkdtempSync('/tmp/agy-e2e-');
const appSupportRun = path.join(testHome, '.agynotify');
const socketPath = path.join(appSupportRun, 'events.sock');
const tokenPath = path.join(appSupportRun, 'ipc.token');
const dbPath = path.join(
  testHome,
  'Library',
  'Application Support',
  'AntigravityTaskNotifier',
  'history.db'
);

async function waitForFile(filePath, timeoutMs = 15000) {
  const start = Date.now();
  while (Date.now() - start < timeoutMs) {
    if (fs.existsSync(filePath)) return;
    await new Promise((r) => setTimeout(r, 150));
  }
  throw new Error(`Timed out waiting for ${filePath}`);
}

async function runBundledHook(eventName, payload) {
  const child = execFileAsync(bundledRunHook, ['--event', eventName], {
    cwd: bundledPluginPath,
    env: {
      ...process.env,
      HOME: testHome,
      PLUGIN_DATA: path.join(testHome, '.gemini', 'antigravity', 'plugin_data', 'task-notifier'),
    },
    timeout: 5000,
  });
  child.child.stdin.write(JSON.stringify(payload));
  child.child.stdin.end();
  const { stdout } = await child;
  return JSON.parse(stdout.trim());
}

console.log(`Testing live macOS bundle: ${appBundlePath}`);
const appProc = spawn(executablePath, [], {
  env: {
    ...process.env,
    HOME: testHome,
    ANTIGRAVITY_NOTIFIER_SKIP_AUTH_PROMPT: '1',
  },
  stdio: 'ignore',
});

try {
  await waitForFile(socketPath, 15000);
  await waitForFile(tokenPath, 5000);
  await waitForFile(dbPath, 5000);

  // Verify strict 0600 permissions on socket, token, and db
  assert.equal(fs.statSync(socketPath).mode & 0o777, 0o600);
  assert.equal(fs.statSync(tokenPath).mode & 0o777, 0o600);
  assert.equal(fs.statSync(dbPath).mode & 0o777, 0o600);

  // 1. SessionStart
  assert.deepEqual(
    await runBundledHook('SessionStart', {
      conversationId: 'live-conv-1',
      workspacePaths: ['/Users/alice/private/my-app'],
      transcriptPath: `${testHome}/.gemini/antigravity-ide/brain/live-conv-1/transcript.jsonl`,
      modelName: 'gemini-4-hydrogen',
    }),
    {}
  );

  // 2. Task completion (Stop)
  const stopPayload = {
    conversationId: 'live-conv-1',
    workspacePaths: ['/Users/alice/private/my-app'],
    transcriptPath: `${testHome}/.gemini/antigravity-ide/brain/live-conv-1/transcript.jsonl`,
    modelName: 'gemini-4-hydrogen',
    lastUserInput: 'Verify live macOS bundle ```const secret = 1;``` pipeline',
    executionNum: 1,
    terminationReason: 'NO_TOOL_CALL',
    fullyIdle: true,
  };
  assert.deepEqual(await runBundledHook('Stop', stopPayload), {});

  // 3. Duplicate Stop -> must not create a 2nd DB row
  assert.deepEqual(await runBundledHook('Stop', stopPayload), {});

  // 4. Input required (ask_question)
  assert.deepEqual(
    await runBundledHook('PreToolUse', {
      conversationId: 'live-conv-1',
      workspacePaths: ['/Users/alice/private/my-app'],
      stepIdx: 2,
      toolCall: {
        id: 'q-1',
        name: 'ask_question',
        args: { questions: [{ question: 'Deploy to staging?' }] },
      },
    }),
    { decision: 'allow' }
  );

  // 5. Approval required (ask_permission)
  assert.deepEqual(
    await runBundledHook('PreToolUse', {
      conversationId: 'live-conv-1',
      workspacePaths: ['/Users/alice/private/my-app'],
      stepIdx: 3,
      toolCall: {
        id: 'p-1',
        name: 'ask_permission',
        args: { Action: 'write_file', Reason: 'Update config' },
      },
    }),
    { decision: 'allow' }
  );

  // 6. General tool (run_command) -> must be ignored (zero false positives)
  assert.deepEqual(
    await runBundledHook('PreToolUse', {
      conversationId: 'live-conv-1',
      workspacePaths: ['/Users/alice/private/my-app'],
      stepIdx: 4,
      toolCall: {
        id: 'cmd-1',
        name: 'run_command',
        args: { CommandLine: 'echo hi' },
      },
    }),
    { decision: 'allow' }
  );

  // 7. Forged HMAC rejection directly against Swift IPCServer
  const forgedAck = await new Promise((resolve, reject) => {
    const sock = net.createConnection({ path: socketPath });
    let buf = '';
    sock.on('connect', () => {
      sock.write(
        JSON.stringify({
          schemaVersion: '1.0',
          eventId: 'c'.repeat(64),
          eventType: 'task.completed',
          subtype: 'normal_stop',
          sourceHook: 'Stop',
          timestamp: new Date().toISOString(),
          nonce: 'd'.repeat(32),
          signature: '0'.repeat(64),
          metadata: {
            conversationId: 'forged',
            workspaceName: 'forged',
            ideSurface: 'ide',
          },
        }) + '\n'
      );
    });
    sock.on('data', (chunk) => {
      buf += chunk.toString('utf8');
    });
    sock.on('end', () => resolve(JSON.parse(buf.trim())));
    sock.on('error', reject);
  });
  assert.equal(forgedAck.ok, false);
  assert.equal(forgedAck.error, 'hmac_verification_failed');

  // Allow async UNUserNotificationCenter callback to finalize delivery_status
  await new Promise((r) => setTimeout(r, 800));

  // Query SQLite database
  const { stdout: sqliteOut } = await execFileAsync('sqlite3', [
    '-json',
    dbPath,
    'SELECT event_type, subtype, workspace_name, task_preview, delivery_status, delivery_error FROM notification_history ORDER BY id ASC;',
  ]);
  const rows = JSON.parse(sqliteOut.trim());
  assert.equal(rows.length, 3, `Expected 3 rows, got ${rows.length}: ${sqliteOut}`);
  assert.deepEqual(
    rows.map((r) => r.event_type),
    ['task.completed', 'agent.input_required', 'agent.approval_required']
  );
  assert.equal(rows[0].workspace_name, 'my-app');
  assert.equal(rows[0].task_preview.includes('const secret'), false);
  assert.equal(JSON.stringify(rows).includes('/Users/alice/private'), false);

  // Check zero network ports/connections opened by the app process
  try {
    const { stdout: lsofOut } = await execFileAsync('lsof', ['-nP', '-i', '-a', '-p', String(appProc.pid)]);
    assert.equal(lsofOut.trim(), '', `Expected zero network sockets, found:\n${lsofOut}`);
  } catch (err) {
    // lsof exits with code 1 when no matching network files exist — that's expected and good!
    assert.equal(err.code, 1);
  }

  console.log('LIVE APP E2E PASSED:', JSON.stringify(rows, null, 2));
} finally {
  appProc.kill('SIGTERM');
  await new Promise((r) => setTimeout(r, 400));
  if (!appProc.killed) {
    appProc.kill('SIGKILL');
  }
  fs.rmSync(testHome, { recursive: true, force: true });
}
