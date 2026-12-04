#!/usr/bin/env node

import { createHash } from 'node:crypto';
import { spawn, spawnSync } from 'node:child_process';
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
export const WINDOWS_EXE_NAME = 'antigravity_task_notifier.exe';
export const PROCESS_NAME = 'antigravity_task_notifier';
export const VERSION = '1.1.0';
export const PLUGIN_REPO_URL = 'https://github.com/siranjeevan/task-notifier-plugin';
export const RELEASE_ZIP_URL =
  'https://github.com/siranjeevan/task-notifier-plugin/releases/download/v1.0.4/Antigravity-Task-Notifier-v1.0.4-macOS.zip';
export const RELEASE_ZIP_SHA256 =
  'c313098ead54e9363b181bd471fdb794b0786c61d3c73446bcde0ed70a898d90';
export const WINDOWS_ZIP_URL =
  'https://github.com/siranjeevan/task-notifier-plugin/releases/download/v1.1.0/Antigravity-Task-Notifier-v1.1.0-Windows.zip';
export const WINDOWS_ZIP_SHA256 = null;

const LSREGISTER_PATH =
  '/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister';

export function defaultInstallDir(platform = process.platform) {
  if (platform === 'win32') {
    const localAppData = process.env.LOCALAPPDATA || join(homedir(), 'AppData', 'Local');
    return join(localAppData, 'Programs', 'AntigravityTaskNotifier');
  }
  return '/Applications';
}

export function parseArgs(argv) {
  const options = {
    help: false,
    version: false,
    appOnly: false,
    pluginOnly: false,
    openApp: true,
    installDir: defaultInstallDir(),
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

Install Antigravity Task Notifier (macOS & Windows) and the Antigravity hook plugin.

Usage:
  npx antigravity-task-notifier [options]

Options:
  --app-only       Install only the desktop app
  --plugin-only    Install only the Antigravity plugin
  --no-open        Do not launch the app after installing
  --dir <path>     Custom destination directory for the app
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
  const whichCmd = process.platform === 'win32' ? 'where' : 'which';
  const which = spawnSync(whichCmd, ['agy'], { encoding: 'utf8', shell: process.platform === 'win32' });
  if (which.status === 0 && which.stdout.trim()) {
    return which.stdout.trim().split(/\r?\n/)[0].trim();
  }
  if (process.platform === 'win32') {
    const localAppData = process.env.LOCALAPPDATA || join(homedir(), 'AppData', 'Local');
    const candidates = [
      join(homedir(), '.local', 'bin', 'agy.exe'),
      join(homedir(), '.local', 'bin', 'agy.cmd'),
      join(localAppData, 'Programs', 'Antigravity', 'bin', 'agy.cmd'),
    ];
    return candidates.find((candidate) => existsSync(candidate)) ?? null;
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

async function installWindowsApp(installDir) {
  const workDir = mkdtempSync(join(tmpdir(), 'agy-task-notifier-win-'));
  const zipPath = join(workDir, 'Antigravity-Task-Notifier-Windows.zip');
  const extractDir = join(workDir, 'extracted');

  try {
    console.log('1/4 Downloading Antigravity Task Notifier for Windows...');
    run(
      'powershell.exe',
      [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        `Invoke-WebRequest -UseBasicParsing -Uri '${WINDOWS_ZIP_URL}' -OutFile '${zipPath.replace(/'/g, "''")}'`,
      ],
      { stdio: 'inherit' },
    );

    if (WINDOWS_ZIP_SHA256) {
      console.log('2/4 Verifying release checksum...');
      const actualHash = await sha256File(zipPath);
      if (actualHash !== WINDOWS_ZIP_SHA256) {
        throw new Error(
          `Checksum mismatch for downloaded archive.\nExpected: ${WINDOWS_ZIP_SHA256}\nActual:   ${actualHash}`,
        );
      }
    } else {
      console.log('2/4 Preparing Windows bundle...');
    }

    mkdirSync(extractDir, { recursive: true });
    run('powershell.exe', [
      '-NoProfile',
      '-NonInteractive',
      '-Command',
      `Expand-Archive -Force -Path '${zipPath.replace(/'/g, "''")}' -DestinationPath '${extractDir.replace(/'/g, "''")}'`,
    ]);

    const exeCandidate = existsSync(join(extractDir, WINDOWS_EXE_NAME))
      ? extractDir
      : join(extractDir, 'AntigravityTaskNotifier');
    const exeInExtract = join(exeCandidate, WINDOWS_EXE_NAME);
    if (!existsSync(exeInExtract)) {
      throw new Error(`Expected ${WINDOWS_EXE_NAME} inside Windows release archive.`);
    }

    spawnSync('taskkill', ['/F', '/IM', WINDOWS_EXE_NAME], { stdio: 'ignore' });

    console.log(`3/4 Installing to ${installDir}...`);
    rmSync(installDir, { recursive: true, force: true });
    mkdirSync(installDir, { recursive: true });
    cpSync(exeCandidate, installDir, { recursive: true });

    const installedExe = join(installDir, WINDOWS_EXE_NAME);
    const startMenuDir = join(
      process.env.APPDATA || join(homedir(), 'AppData', 'Roaming'),
      'Microsoft',
      'Windows',
      'Start Menu',
      'Programs',
    );
    const shortcutPath = join(startMenuDir, 'Antigravity Task Notifier.lnk');
    const shortcutScript =
      `$ws = New-Object -ComObject WScript.Shell; ` +
      `$sc = $ws.CreateShortcut('${shortcutPath.replace(/'/g, "''")}'); ` +
      `$sc.TargetPath = '${installedExe.replace(/'/g, "''")}'; ` +
      `$sc.WorkingDirectory = '${installDir.replace(/'/g, "''")}'; ` +
      `$sc.Save()`;
    spawnSync('powershell.exe', ['-NoProfile', '-NonInteractive', '-Command', shortcutScript], {
      stdio: 'ignore',
    });

    return installedExe;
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
      shell: process.platform === 'win32',
    });
    if (res.status === 0) {
      return;
    }
    console.warn('Warning: `agy plugin install` failed; falling back to local plugin copy.');
  }

  let bundledPlugin;
  if (process.platform === 'win32') {
    const baseDir = installedAppPath
      ? resolve(installedAppPath, '..')
      : defaultInstallDir('win32');
    bundledPlugin = join(baseDir, 'data', 'antigravity-plugin');
  } else {
    bundledPlugin = join(
      installedAppPath ?? join('/Applications', APP_NAME),
      'Contents',
      'Resources',
      'antigravity-plugin',
    );
  }

  if (!existsSync(join(bundledPlugin, 'plugin.json'))) {
    throw new Error(
      `Could not install plugin automatically because \`agy\` was not found and bundled plugin was missing at ${bundledPlugin}. Run: agy plugin install ${PLUGIN_REPO_URL}`,
    );
  }

  const targetDir = join(homedir(), '.gemini', 'config', 'plugins', 'task-notifier');
  mkdirSync(join(homedir(), '.gemini', 'config', 'plugins'), { recursive: true });
  rmSync(targetDir, { recursive: true, force: true });
  cpSync(bundledPlugin, targetDir, { recursive: true });

  if (process.platform !== 'win32') {
    for (const rel of ['run-hook.sh', 'run-hook.cmd']) {
      const p = join(targetDir, 'scripts', rel);
      if (existsSync(p)) chmodSync(p, 0o755);
    }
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

  if (process.platform !== 'darwin' && process.platform !== 'win32') {
    throw new Error('Antigravity Task Notifier currently supports macOS and Windows only.');
  }

  let installedTarget = null;
  if (!options.pluginOnly) {
    installedTarget =
      process.platform === 'win32'
        ? await installWindowsApp(options.installDir)
        : await installMacApp(options.installDir);
  }

  if (!options.appOnly) {
    installPlugin(installedTarget);
  }

  if (installedTarget && options.openApp) {
    console.log('Launching Antigravity Task Notifier...');
    if (process.platform === 'win32') {
      const child = spawn(installedTarget, [], { detached: true, stdio: 'ignore' });
      child.unref();
    } else {
      run('open', [installedTarget]);
    }
  }

  console.log('\nDone! Antigravity Task Notifier is installed.');
  if (process.platform === 'win32') {
    console.log('Tip: Open "Antigravity Task Notifier" from Start Menu anytime to configure sounds or Launch at login.');
  } else {
    console.log('Tip: Allow macOS Notifications when prompted, and enable "Launch at login" in the app.');
  }
}

const entryPath = process.argv[1] ? realpathSync(process.argv[1]) : null;
const selfPath = realpathSync(fileURLToPath(import.meta.url));
if (entryPath === selfPath) {
  main().catch((error) => {
    console.error(`\nInstall failed: ${error.message}`);
    process.exit(1);
  });
}
