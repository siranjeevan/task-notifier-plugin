import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import net from 'node:net';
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
assert.ok(fs.existsSync(releaseAppPath), `Release .app not found at ${releaseAppPath}`);

const executablePath = path.join(releaseAppPath, 'Contents', 'MacOS', 'antigravity_task_notifier');
const bundledPluginPath = path.join(releaseAppPath, 'Contents', 'Resources', 'antigravity-plugin');
const bundledRunHook = path.join(bundledPluginPath, 'scripts', 'run-hook.sh');
const { canonicalSigningString } = await import(path.join(bundledPluginPath, 'scripts', 'bridge.js'));

const testHome = fs.mkdtempSync('/tmp/agy-e2e-');
const runDir = path.join(testHome, '.agynotify');
const socketPath = path.join(runDir, 'events.sock');
const tokenPath = path.join(runDir, 'ipc.token');
const dbPath = path.join(testHome, 'Library', 'Application Support', 'AntigravityTaskNotifier', 'history.db');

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

async function sendDirectSignedEvent(token, unsignedEvent) {
  const signature = crypto
    .createHmac('sha256', Buffer.from(token, 'utf8'))
    .update(canonicalSigningString(unsignedEvent), 'utf8')
    .digest('hex');

  return new Promise((resolve, reject) => {
    const sock = net.createConnection({ path: socketPath });
    let buf = '';
    sock.on('connect', () => sock.write(JSON.stringify({ ...unsignedEvent, signature }) + '\n'));
    sock.on('data', (chunk) => {
      buf += chunk.toString('utf8');
    });
    sock.on('end', () => resolve(JSON.parse(buf.trim())));
    sock.on('error', reject);
  });
}

console.log(`Testing live macOS bundle (no-history mode): ${releaseAppPath}`);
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

  assert.equal(fs.statSync(socketPath).mode & 0o777, 0o600);
  assert.equal(fs.statSync(tokenPath).mode & 0o777, 0o600);
  const token = fs.readFileSync(tokenPath, 'utf8').trim();

  // 1. Run real bundled hook scripts end-to-end
  assert.deepEqual(
    await runBundledHook('SessionStart', {
      conversationId: 'live-conv-1',
      workspacePaths: ['/Users/alice/private/my-app'],
      transcriptPath: `${testHome}/.gemini/antigravity-ide/brain/live-conv-1/transcript.jsonl`,
    }),
    {}
  );
  assert.deepEqual(
    await runBundledHook('Stop', {
      conversationId: 'live-conv-1',
      workspacePaths: ['/Users/alice/private/my-app'],
      lastUserInput: 'Verify no-history pipeline',
      executionNum: 1,
      terminationReason: 'NO_TOOL_CALL',
      fullyIdle: true,
    }),
    {}
  );
  assert.deepEqual(
    await runBundledHook('PreToolUse', {
      conversationId: 'live-conv-1',
      stepIdx: 2,
      toolCall: {
        id: 'q-1',
        name: 'ask_question',
        args: { questions: [{ question: 'Continue?' }] },
      },
    }),
    { decision: 'allow' }
  );

  // 2. Verify server-side deduplication directly over IPC
  const dupSeed = 'e'.repeat(64);
  const dupEvent1 = {
    schemaVersion: '1.0',
    eventId: dupSeed,
    eventType: 'task.completed',
    subtype: 'normal_stop',
    sourceHook: 'Stop',
    timestamp: new Date().toISOString(),
    nonce: crypto.randomBytes(16).toString('hex'),
    metadata: { conversationId: 'conv-dup', workspaceName: 'notify', ideSurface: 'ide' },
  };
  const dupAck1 = await sendDirectSignedEvent(token, dupEvent1);
  assert.equal(dupAck1.ok, true);
  assert.equal(dupAck1.status, 'accepted');

  const dupAck2 = await sendDirectSignedEvent(token, {
    ...dupEvent1,
    nonce: crypto.randomBytes(16).toString('hex'),
  });
  assert.equal(dupAck2.ok, true);
  assert.equal(dupAck2.status, 'duplicate');

  // 3. Forged HMAC rejection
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
          metadata: { conversationId: 'forged', workspaceName: 'forged', ideSurface: 'ide' },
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

  // 4. Verify zero persistent notification history database is created on disk
  assert.equal(fs.existsSync(dbPath), false, 'history.db should not exist in zero-history mode');

  // 5. Verify zero network ports opened by the running app
  try {
    const { stdout: lsofOut } = await execFileAsync('lsof', ['-nP', '-i', '-a', '-p', String(appProc.pid)]);
    assert.equal(lsofOut.trim(), '', `Expected zero network sockets, found:\n${lsofOut}`);
  } catch (err) {
    assert.equal(err.code, 1);
  }

  console.log('LIVE APP E2E PASSED (zero persistent history, dedup + HMAC + zero network verified)');
} finally {
  appProc.kill('SIGTERM');
  await new Promise((r) => setTimeout(r, 400));
  if (!appProc.killed) {
    appProc.kill('SIGKILL');
  }
  fs.rmSync(testHome, { recursive: true, force: true });
}
