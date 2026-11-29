#!/usr/bin/env node

import { createHash } from 'node:crypto';
import { spawnSync } from 'node:child_process';
import {
  chmodSync,
  cpSync,
  createReadStream,
  existsSync,
  mkdirSync,
  mkdtempSync,
  realpathSync,
  rmSync,
} from 'node:fs';
import { homedir, tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

export const APP_NAME = 'Antigravity Task Notifier.app';
export const PROCESS_NAME = 'antigravity_task_notifier';
export const VERSION = '1.0.2';
export const PLUGIN_REPO_URL = 'https://github.com/siranjeevan/task-notifier-plugin';
export const RELEASE_ZIP_URL =
  'https://github.com/siranjeevan/task-notifier-plugin/releases/download/v1.0.2/Antigravity-Task-Notifier-v1.0.2-macOS.zip';
export const RELEASE_ZIP_SHA256 =
  'a2f0c65acd5aee91f9b39dcda5fb47cbfa38da177008d8bed3113d1237af5f6c';

const LSREGISTER_PATH =
  '/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister';

export function parseArgs(argv) {
  const options = {
    help: false,
    version: false,
    appOnly: false,
    pluginOnly: false,
    openApp: true,
    installDir: '/Applications',
  };

  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    switch (arg) {
      case '-h':
      case '--help':
        options.help = true;
        break;
      case '-v':
      case '--version':
        options.version = true;
        break;
      case '--app-only':
        options.appOnly = true;
        break;
      case '--plugin-only':
        options.pluginOnly = true;
        break;
      case '--no-open':
        options.openApp = false;
        break;
      case '--dir': {
        const next = argv[i + 1];
        if (!next || next.startsWith('-')) {
          throw new Error('Missing directory path after --dir');
        }
        options.installDir = resolve(next);
        i += 1;
        break;
      }
      default:
        throw new Error(`Unknown option: ${arg}`);
    }
  }

  if (options.appOnly && options.pluginOnly) {
    throw new Error('Cannot combine --app-only and --plugin-only');
  }

  return options;
}

export function printHelp() {
  console.log(`antigravity-task-notifier v${VERSION}

Install Antigravity Task Notifier (macOS app) and the Antigravity hook plugin.

Usage:
  npx antigravity-task-notifier [options]

Options:
  --app-only       Install only Antigravity Task Notifier.app
  --plugin-only    Install only the Antigravity plugin
  --no-open        Do not launch the app after installing
  --dir <path>     Custom destination directory for the .app (default: /Applications)
  -v, --version    Show installer version
  -h, --help       Show this help message
`);
}

function run(cmd, args, opts = {}) {
  const result = spawnSync(cmd, args, {
    encoding: 'utf8',
    stdio: opts.stdio ?? 'pipe',
    ...opts,
  });
  if (result.error) {
    throw new Error(`Failed to run ${cmd}: ${result.error.message}`);
  }
  if (result.status !== 0 && !opts.allowFailure) {
    const detail = (result.stderr || result.stdout || '').trim();
    throw new Error(
      `${cmd} ${args.join(' ')} exited with code ${result.status}${detail ? `: ${detail}` : ''}`,
    );
  }
  return result;
}

function sha256File(filePath) {
  return new Promise((resolveHash, rejectHash) => {
    const hash = createHash('sha256');
    const stream = createReadStream(filePath);
    stream.on('data', (chunk) => hash.update(chunk));
    stream.on('error', rejectHash);
    stream.on('end', () => resolveHash(hash.digest('hex')));
  });
}

function findAgyBinary() {
  const which = spawnSync('which', ['agy'], { encoding: 'utf8' });
  if (which.status === 0 && which.stdout.trim()) {
    return which.stdout.trim();
  }
  const candidates = [
    '/opt/homebrew/bin/agy',
    '/usr/local/bin/agy',
    join(homedir(), '.local', 'bin', 'agy'),
  ];
  return candidates.find((candidate) => existsSync(candidate)) ?? null;
}

async function installMacApp(installDir) {
  const workDir = mkdtempSync(join(tmpdir(), 'agy-task-notifier-'));
  const zipPath = join(workDir, 'Antigravity-Task-Notifier.zip');
  const extractDir = join(workDir, 'extracted');
  const destAppPath = join(installDir, APP_NAME);

  try {
    console.log('1/4 Downloading Antigravity Task Notifier for macOS...');
    run('curl', ['-fsSL', '--retry', '2', RELEASE_ZIP_URL, '-o', zipPath], {
      stdio: 'inherit',
    });

    console.log('2/4 Verifying release checksum...');
    const actualHash = await sha256File(zipPath);
    if (actualHash !== RELEASE_ZIP_SHA256) {
      throw new Error(
        `Checksum mismatch for downloaded archive.\nExpected: ${RELEASE_ZIP_SHA256}\nActual:   ${actualHash}`,
      );
    }

    mkdirSync(extractDir, { recursive: true });
    run('ditto', ['-x', '-k', zipPath, extractDir]);

    const extractedAppPath = join(extractDir, APP_NAME);
    if (!existsSync(extractedAppPath)) {
      throw new Error(`Expected ${APP_NAME} inside release archive.`);
    }

    if (installDir === '/Applications') {
      spawnSync('pkill', ['-x', PROCESS_NAME], { stdio: 'ignore' });
    }

    console.log(`3/4 Installing to ${destAppPath}...`);
    mkdirSync(installDir, { recursive: true });
    rmSync(destAppPath, { recursive: true, force: true });
    run('ditto', [extractedAppPath, destAppPath]);

    spawnSync('xattr', ['-dr', 'com.apple.quarantine', destAppPath], {
      stdio: 'ignore',
    });
    if (existsSync(LSREGISTER_PATH)) {
      spawnSync(LSREGISTER_PATH, ['-f', destAppPath], { stdio: 'ignore' });
    }

    return destAppPath;
  } finally {
    rmSync(workDir, { recursive: true, force: true });
  }
}

function installPlugin(installedAppPath) {
  console.log('4/4 Installing Antigravity task-notifier plugin...');
  const agyBin = findAgyBinary();
  if (agyBin) {
    const res = spawnSync(agyBin, ['plugin', 'install', PLUGIN_REPO_URL], {
      encoding: 'utf8',
      stdio: 'inherit',
    });
    if (res.status === 0) {
      return;
    }
    console.warn('Warning: `agy plugin install` failed; falling back to local plugin copy.');
  }

  const bundledPlugin = join(
    installedAppPath ?? join('/Applications', APP_NAME),
    'Contents',
    'Resources',
    'antigravity-plugin',
  );
  if (!existsSync(join(bundledPlugin, 'plugin.json'))) {
    throw new Error(
      `Could not install plugin automatically because \`agy\` was not found and bundled plugin was missing at ${bundledPlugin}. Run: agy plugin install ${PLUGIN_REPO_URL}`,
    );
  }

  const targetDir = join(homedir(), '.gemini', 'config', 'plugins', 'task-notifier');
  mkdirSync(join(homedir(), '.gemini', 'config', 'plugins'), { recursive: true });
  rmSync(targetDir, { recursive: true, force: true });
  cpSync(bundledPlugin, targetDir, { recursive: true });

  const runHookPath = join(targetDir, 'scripts', 'run-hook.sh');
  if (existsSync(runHookPath)) {
    chmodSync(runHookPath, 0o755);
  }
  console.log(`Installed plugin files to ${targetDir}`);
}

export async function main(argv = process.argv.slice(2)) {
  const options = parseArgs(argv);
  if (options.help) {
    printHelp();
    return;
  }
  if (options.version) {
    console.log(VERSION);
    return;
  }

  if (process.platform !== 'darwin') {
    throw new Error('Antigravity Task Notifier currently supports macOS only.');
  }

  let installedAppPath = null;
  if (!options.pluginOnly) {
    installedAppPath = await installMacApp(options.installDir);
  }

  if (!options.appOnly) {
    installPlugin(installedAppPath);
  }

  if (installedAppPath && options.openApp) {
    console.log('Launching Antigravity Task Notifier...');
    run('open', [installedAppPath]);
  }

  console.log('\nDone! Antigravity Task Notifier is installed.');
  console.log('Tip: Allow macOS Notifications when prompted, and enable "Launch at login" in the app.');
}

const entryPath = process.argv[1] ? realpathSync(process.argv[1]) : null;
const selfPath = realpathSync(fileURLToPath(import.meta.url));
if (entryPath === selfPath) {
  main().catch((error) => {
    console.error(`\nInstall failed: ${error.message}`);
    process.exit(1);
  });
}
