import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import test from 'node:test';
import { resolve } from 'node:path';
import {
  defaultInstallDir,
  parseArgs,
  RELEASE_ZIP_SHA256,
  RELEASE_ZIP_URL,
  VERSION,
  WINDOWS_ZIP_URL,
} from '../../npm-package/bin/install.mjs';

const CLI_PATH = resolve(import.meta.dirname, '../../npm-package/bin/install.mjs');

test('parseArgs handles defaults and flags', () => {
  assert.deepEqual(parseArgs([]), {
    help: false,
    version: false,
    appOnly: false,
    pluginOnly: false,
    openApp: true,
    installDir: '/Applications',
  });

  const parsed = parseArgs(['--app-only', '--no-open', '--dir', '/tmp/custom-apps']);
  assert.equal(parsed.appOnly, true);
  assert.equal(parsed.pluginOnly, false);
  assert.equal(parsed.openApp, false);
  assert.equal(parsed.installDir, resolve('/tmp/custom-apps'));
});

test('parseArgs rejects conflicting or invalid flags', () => {
  assert.throws(() => parseArgs(['--app-only', '--plugin-only']), /Cannot combine/);
  assert.throws(() => parseArgs(['--dir']), /Missing directory path/);
  assert.throws(() => parseArgs(['--bogus']), /Unknown option/);
});

test('CLI prints version and help cleanly', () => {
  const versionOut = execFileSync(process.execPath, [CLI_PATH, '--version'], {
    encoding: 'utf8',
  }).trim();
  assert.equal(versionOut, VERSION);

  const helpOut = execFileSync(process.execPath, [CLI_PATH, '--help'], {
    encoding: 'utf8',
  });
  assert.match(helpOut, /npx antigravity-task-notifier/);
  assert.match(RELEASE_ZIP_URL, /^https:\/\/github\.com\/siranjeevan\/task-notifier-plugin\/releases\/download\//);
  assert.match(WINDOWS_ZIP_URL, /^https:\/\/github\.com\/siranjeevan\/task-notifier-plugin\/releases\/download\//);
  assert.match(RELEASE_ZIP_SHA256, /^[a-f0-9]{64}$/);
  assert.match(defaultInstallDir('win32'), /AntigravityTaskNotifier$/);
});
