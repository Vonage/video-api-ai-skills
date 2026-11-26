#!/usr/bin/env node
// Read-only go-live scanner for the vonage-video-api-go-live skill (web apps).
// Usage: node scripts/audit-web.mjs [TARGET]   (TARGET defaults to the current directory)
// Prints JSON to stdout: Vonage/Twilio package versions (declared in package.json and resolved in lockfiles),
// CDN script tags, and the lines that matter for each checklist item. It reports places to look, not verdicts.
// Needs only Node.js 18+, no packages. Inside a git repo it lists files with `git ls-files`, so .gitignore is
// respected. Skips hidden files and folders (including .env), node_modules, build output, minified files and
// comment lines. Never prints secrets: lines that look like key material are redacted.
// Exits nonzero on any error, so an incomplete result is never printed.
import { execFileSync } from 'node:child_process';
import { existsSync, readdirSync, readFileSync, statSync } from 'node:fs';
import { dirname, join, resolve, sep } from 'node:path';
import { pathToFileURL } from 'node:url';

const VERSION = '0.2.0';
const MAX_CODE = 200;

// package name → role. Roles are what the checklist talks about. The two web client packages ship the same
// build, so both are `client-sdk`; the server SDK and credentials decide the platform (see `platform`).
const PACKAGES = {
  '@vonage/client-sdk-video': 'client-sdk',
  '@opentok/client': 'client-sdk',
  '@vonage/video-client-network-test': 'network-test',
  'opentok-network-test-js': 'network-test',
  '@vonage/video': 'server-sdk',
  '@vonage/server-sdk': 'server-sdk',
  opentok: 'server-sdk-opentok',
  'twilio-video': 'twilio-client',
  twilio: 'twilio-server',
  '@capacitor/core': 'webview-runtime',
  '@capacitor/ios': 'webview-runtime',
  'cordova-ios': 'webview-runtime',
  'react-native-webview': 'webview-runtime',
  electron: 'desktop-runtime',
};

const Q = String.raw`["\x27\x60]`;
const on = names => String.raw`\??\.(?:on|once|addEventListener)\(\s*${Q}(?:${names})${Q}`;

// [check ID, regex]. IDs match the "scanner" notes in references/checklist.md.
const RULES = [
  ['session-init', String.raw`\binitSession\s*\(`],
  ['session-migration', String.raw`\bsessionMigration\b`],
  ['opentok-credentials', String.raw`\binitSession\s*\(\s*[\w.$]*(?:api_?[Kk]ey|API_?KEY)\b|\b(?:OPENTOK|TOKBOX)_API_(?:KEY|SECRET)\b|\bnew\s+OpenTok\s*\(`],
  ['vonage-credentials', String.raw`\bapplicationId\s*[:,)]|\bAPPLICATION_ID\b|\bnew\s+Video\s*\(\s*\{`],
  ['reconnect-events', on('sessionReconnecting|sessionReconnected|sessionDisconnected')],
  ['exception-handler', on('exception')],
  ['publish-retry', String.raw`\b(?:maxPublishTimeout|onRetry|fallbackOnPartialPermission)\b`],
  ['proxy-url', String.raw`\bsetProxyUrl\s*\(|\bproxyUrl\s*:`],
  ['ice-config', String.raw`\b(?:iceConfig|transportPolicy|customServers|includeServers)\b`],
  ['ip-allowlist', String.raw`\bipWhitelist\b`],
  ['single-peer-connection', String.raw`\bsinglePeerConnection\b`],
  ['e2ee', String.raw`\bencryptionSecret\b|\bsetEncryptionSecret\s*\(`],
  ['log-level', String.raw`\bsetLogLevel\s*\(`],
  ['report-issue', String.raw`\breportIssue\s*\(`],
  ['network-test', String.raw`video-client-network-test|opentok-network-test-js|\bnew\s+NetworkTest\s*\(|\.test(?:Connectivity|Quality)\s*\(`],
  ['screen-extension', String.raw`\bregisterScreenSharingExtension\s*\(`],
  ['session-creation', String.raw`\bcreateSession\s*\(|\bmediaMode\b|\barchiveMode\b`],
  ['token-generation', String.raw`\bgenerateClientToken\s*\(|\bgenerateToken\s*\(|\bexpireTime\b`],
  ['csp', String.raw`Content-Security-Policy|contentSecurityPolicy`],
  ['key-material', String.raw`-----BEGIN [A-Z ]*PRIVATE KEY-----|\b(?:privateKey|private_key)\s*[:=]\s*${Q}`],
].map(([id, src]) => [id, new RegExp(src)]);
const RECONNECT_RE = RULES.find(([id]) => id === 'reconnect-events')[1];

const KEY_MATERIAL = RULES.find(([id]) => id === 'key-material')[1];
const SENSITIVE_IDS = new Set(['opentok-credentials']);
const SENSITIVE_TEXT = /secret|private_?key|password/i;
const QUOTED = /(["'`])((?:\\.|(?!\1)[^\\])*)\1/g;
const NAMED_VALUE = /\b([\w.-]*(?:SECRET|[Ss]ecret|KEY|[Kk]ey|TOKEN|[Tt]oken|PASSWORD|[Pp]assword)[\w.-]*["'`]?)(\s*[:=]\s*)(?!["'`]|process\.env|import\.meta\.env|\$\{)([^\s,;)}\]]+)/g;

function redact(text, ids) {
  if (KEY_MATERIAL.test(text)) return '[redacted]';
  if (!ids.some(id => SENSITIVE_IDS.has(id)) && !SENSITIVE_TEXT.test(text)) return text;
  return text
    // Keep object keys and strings that look like variable names (OPENTOK_API_KEY); redact every other string.
    .replace(QUOTED, (m, q, body, offset, line) =>
      (/^\s*:/.test(line.slice(offset + m.length)) || /^[A-Z][A-Z0-9_]*$/.test(body) ? m : `${q}[redacted]${q}`))
    .replace(NAMED_VALUE, '$1$2[redacted]');
}

const TWILIO_RE = /require\(\s*["'`]twilio-video["'`]\s*\)|from\s+["'`]twilio-video["'`]|\bTwilio\.Video\b|twilio-video(?:\.min)?\.js/;
const VONAGE_RE = /require\(\s*["'`](?:@vonage\/client-sdk-video|@opentok\/client)["'`]\s*\)|from\s+["'`](?:@vonage\/client-sdk-video|@opentok\/client)["'`]|\bOT\.(?:initSession|initPublisher)\b|opentok(?:\.min)?\.js/;
const CDN_RE = /https?:\/\/[^\s"'`<>]*opentok(?:\.min)?\.js/;
const TIMER_RE = /\bset(?:Timeout|Interval)\s*\(/;
const REJOIN_RE = /\binitSession\s*\(|\.connect\s*\(/;
// A connect or initSession within this many lines after a reconnection handler is reported as a possible
// app-driven rejoin. Timers anywhere in such a file are reported.
const REJOIN_WINDOW = 15;
const ENV_RE = /\b(?:process\.env|import\.meta\.env)(?:\.|\[\s*["'`])([A-Z0-9_]*(?:VONAGE|OPENTOK|TOKBOX|VIDEO|APPLICATION_ID)[A-Z0-9_]*)/g;

const SCANNED = /\.(?:[cm]?js|jsx|ts|tsx|vue|svelte|astro|html?|ejs|hbs|php|erb|json)$/;
const SKIP_DIRS = new Set(['node_modules', 'dist', 'build', 'coverage', 'vendor']);
const LOCKFILES = ['package-lock.json', 'npm-shrinkwrap.json', 'yarn.lock', 'pnpm-lock.yaml'];
const COMMENT = /^\s*(?:\/\/|\/\*|\*|<!--|#)/;

function skipped(relPath) {
  const parts = relPath.split('/');
  const name = parts[parts.length - 1];
  return parts.some(p => p.startsWith('.')) ||
    parts.slice(0, -1).some(p => SKIP_DIRS.has(p)) ||
    LOCKFILES.includes(name) ||
    !SCANNED.test(name) ||
    /\.min\.js$/.test(name);
}

function git(root, args) {
  try {
    return execFileSync('git', ['-C', root, ...args], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'], maxBuffer: 256 << 20 });
  } catch {
    return null;
  }
}

function listFiles(root) {
  if (git(root, ['rev-parse', '--is-inside-work-tree'])?.trim() === 'true') {
    const out = git(root, ['ls-files', '-z', '--cached', '--others', '--exclude-standard']);
    if (out === null) throw new Error('git ls-files failed');
    return out.split('\0').filter(Boolean).filter(p => !skipped(p)).filter(p => {
      try { return statSync(join(root, p)).isFile(); } catch (e) { if (e.code === 'ENOENT') return false; throw e; }
    });
  }
  const files = [];
  (function walk(dir, rel) {
    for (const entry of readdirSync(dir, { withFileTypes: true })) {
      const relPath = rel ? `${rel}/${entry.name}` : entry.name;
      if (entry.isDirectory()) {
        if (!entry.name.startsWith('.') && !SKIP_DIRS.has(entry.name)) walk(join(dir, entry.name), relPath);
      } else if (entry.isFile() && !skipped(relPath)) {
        files.push(relPath);
      }
    }
  })(root, '');
  return files;
}

function escapeRe(s) {
  return s.replace(/[.*+?^${}()|[\]\\/]/g, '\\$&');
}

// Resolved version of `name` in the lockfile next to a package.json, or null.
function lockedVersion(dir, name) {
  for (const lock of LOCKFILES) {
    const path = join(dir, lock);
    if (!existsSync(path)) continue;
    const text = readFileSync(path, 'utf8');
    if (lock.endsWith('.json')) {
      const data = JSON.parse(text);
      const entry = data.packages?.[`node_modules/${name}`] || data.dependencies?.[name];
      if (entry?.version) return { lockfile: lock, version: entry.version };
    } else if (lock === 'yarn.lock') {
      const m = text.match(new RegExp(String.raw`^"?${escapeRe(name)}@[^\n]*:\n(?:[ \t]+[^\n]*\n)*?[ \t]+version:?\s+"?([^"\s]+)`, 'm'));
      if (m) return { lockfile: lock, version: m[1] };
    } else {
      const m = text.match(new RegExp(String.raw`^\s+["']?/?${escapeRe(name)}[@/](\d+\.\d+\.\d+[^:'"(\s]*)`, 'm'));
      if (m) return { lockfile: lock, version: m[1] };
    }
  }
  return null;
}

// Which platform the project's credentials are on: Vonage Video (Application ID + private key) or OpenTok
// (API key + API secret). Only strong evidence decides `detected`; `mixed` needs strong evidence for both, which
// the checklist treats as its own finding (A6). Package and variable names alone are `hints`:
// - both web client packages ship the same build, so the client package never counts;
// - the `opentok` Node package also runs on Vonage Video when given an Application ID and a private key, so the
//   constructor's arguments decide, not the package;
// - `@vonage/server-sdk` and generic names (API_KEY, applicationId) are used by other APIs and services too.
const VONAGE_ARGS = /APPLICATION_ID|applicationId|application_id|PRIVATE_KEY|privateKey|private_key/;
function detectPlatform(packages, checks, credentialVars, source) {
  const evidence = { vonage: [], opentok: [] };
  const hints = { vonage: [], opentok: [] };
  for (const p of packages) {
    if (p.name === '@vonage/video') evidence.vonage.push(`${p.file}: ${p.name}`);
    else if (p.role === 'server-sdk') hints.vonage.push(`${p.file}: ${p.name}`);
    if (p.role === 'server-sdk-opentok') hints.opentok.push(`${p.file}: ${p.name} (also runs on Vonage credentials)`);
  }
  for (const name of credentialVars) {
    if (/OPENTOK|TOKBOX/.test(name)) evidence.opentok.push(`variable ${name}`);
    else if (/APPLICATION_ID/.test(name)) hints.vonage.push(`variable ${name}`);
  }
  for (const h of checks['vonage-credentials'] || []) {
    (/\bnew\s+Video\s*\(/.test(source(h)) ? evidence : hints).vonage.push(`${h.file}:${h.line}`);
  }
  for (const h of checks['opentok-credentials'] || []) {
    const where = `${h.file}:${h.line}`;
    const code = source(h);
    if (/\bnew\s+OpenTok\s*\(/.test(code)) (VONAGE_ARGS.test(code) ? evidence.vonage : evidence.opentok).push(where);
    else if (/\b(?:OPENTOK|TOKBOX)_/.test(code)) evidence.opentok.push(where);
    else hints.opentok.push(where);
  }
  for (const h of checks['token-generation'] || []) {
    if (/\bgenerateClientToken\s*\(/.test(source(h))) evidence.vonage.push(`${h.file}:${h.line}`);
    else if (/\bgenerateToken\s*\(/.test(source(h))) hints.opentok.push(`${h.file}:${h.line}`);
  }
  const strong = { vonage: evidence.vonage.length > 0, opentok: evidence.opentok.length > 0 };
  const weak = { vonage: hints.vonage.length > 0, opentok: hints.opentok.length > 0 };
  let detected = strong.vonage && strong.opentok ? 'mixed' : strong.vonage ? 'vonage' : strong.opentok ? 'opentok' : 'unknown';
  let basis = detected === 'unknown' ? 'none' : 'evidence';
  if (detected === 'unknown' && weak.vonage !== weak.opentok) {
    detected = weak.vonage ? 'vonage' : 'opentok';
    basis = 'hints only: confirm by reading the server code';
  }
  return { detected, basis, evidence, hints };
}

export function audit(root) {
  const files = listFiles(root).map(p => p.split(sep).join('/')).sort();
  const packages = [];
  const cdn = [];
  const checks = Object.fromEntries(RULES.map(([id]) => [id, []]));
  const reconnectTimerCandidates = [];
  const credentialVars = new Set();
  const mixedFiles = [];
  const unredacted = new WeakMap();

  for (const file of files) {
    const buf = readFileSync(join(root, file));
    if (buf.subarray(0, 8000).includes(0)) continue;
    const text = buf.toString('utf8');

    if (file === 'package.json' || file.endsWith('/package.json')) {
      const pkg = JSON.parse(text);
      for (const field of ['dependencies', 'devDependencies', 'peerDependencies', 'optionalDependencies']) {
        for (const [name, declared] of Object.entries(pkg[field] || {})) {
          if (!PACKAGES[name]) continue;
          const locked = lockedVersion(join(root, dirname(file)), name);
          packages.push({ file, name, role: PACKAGES[name], field, declared, locked: locked?.version ?? null, lockfile: locked?.lockfile ?? null });
        }
      }
      continue;
    }
    if (file.endsWith('.json')) continue;

    const lines = text.split(/\r?\n/);
    let twilio = false;
    let vonage = false;
    let reconnects = false;
    let lastReconnectLine = -Infinity;
    const timers = [];
    lines.forEach((line, i) => {
      if (COMMENT.test(line)) return;
      const ids = RULES.filter(([, re]) => re.test(line)).map(([id]) => id);
      const redacted = redact(line.trim(), ids);
      const code = redacted.length > MAX_CODE ? `${redacted.slice(0, MAX_CODE)}…` : redacted;
      if (TWILIO_RE.test(line)) twilio = true;
      if (VONAGE_RE.test(line)) vonage = true;
      const url = line.match(CDN_RE)?.[0];
      if (url) {
        const version = url.match(/@(\d+\.\d+\.\d+)/)?.[1] ?? url.match(/\/v(\d+\.\d+\.\d+)\//)?.[1] ?? null;
        cdn.push({ file, line: i + 1, url, version, pinned: version !== null });
      }
      for (const id of ids) {
        const hit = { file, line: i + 1, code };
        unredacted.set(hit, line.trim());
        checks[id].push(hit);
      }
      if (RECONNECT_RE.test(line)) { reconnects = true; lastReconnectLine = i; }
      if (TIMER_RE.test(line) || (REJOIN_RE.test(line) && i - lastReconnectLine <= REJOIN_WINDOW && i > lastReconnectLine)) {
        timers.push({ file, line: i + 1, code });
      }
      for (const m of line.matchAll(ENV_RE)) credentialVars.add(m[1]);
    });
    if (reconnects) reconnectTimerCandidates.push(...timers);
    if (twilio && vonage) mixedFiles.push(file);
  }

  const clientSources = new Set([
    ...packages.filter(p => p.role.startsWith('client-sdk')).map(p => p.name),
    ...cdn.map(c => c.url.replace(/[?#].*$/, '')),
  ]);
  return {
    files,
    platform: detectPlatform(packages, checks, [...credentialVars], h => unredacted.get(h)),
    packages,
    cdn,
    clientSdkSources: [...clientSources],
    sessionMigrationFound: checks['session-migration'].length > 0,
    checks: Object.fromEntries(Object.entries(checks).filter(([, hits]) => hits.length)),
    reconnectTimerCandidates,
    credentialVars: [...credentialVars].sort(),
    mixedFiles,
  };
}

function main() {
  const root = resolve(process.argv[2] || '.');
  if (!statSync(root).isDirectory()) throw new Error(`target is not a directory: ${root}`);
  const { files, ...result } = audit(root);
  process.stdout.write(`${JSON.stringify({
    scanner: `audit-web.mjs ${VERSION}`,
    target: root,
    head: git(root, ['rev-parse', 'HEAD'])?.trim() || null,
    filesScanned: files.length,
    ...result,
  }, null, 2)}\n`);
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  try {
    main();
  } catch (e) {
    process.stderr.write(`AUDIT ERROR: ${e.message}. Result incomplete.\n`);
    process.exit(1);
  }
}
