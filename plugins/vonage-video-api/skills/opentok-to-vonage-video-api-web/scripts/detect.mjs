#!/usr/bin/env node
// Read-only OpenTok usage scanner for the opentok-to-vonage-video-api-web skill.
// Usage: node scripts/detect.mjs [TARGET]   (TARGET defaults to the current directory)
// Prints a JSON inventory to stdout: every line that uses OpenTok credentials, server SDK calls, client packages or
// REST endpoints, tagged with the IDs of the references/mapping.md rows it matches and those rows' statuses.
// Needs only Node.js 18+, no packages. Inside a git repo it lists files with `git ls-files`, so .gitignore is
// respected; otherwise it walks the tree. Skips hidden files and folders (including .env), lockfiles, minified
// files, build output and comment lines. Never prints secrets: on credential lines every value is redacted, and
// lines with key material are dropped to `[redacted]`.
// After a port, `@vonage/video` calls that share a name with an `opentok` call (createSession, startArchive,
// forceMuteAll, ...) still match. In files that use `@vonage/video` and not `opentok`, those hits are marked
// `expected` and left out of `byStatus`, so a finished port re-scans clean.
// Exits nonzero on any error, so an incomplete inventory is never printed.
// `fingerprint` hashes the path and content of every file with a hit. The plan records it, and Apply compares it
// with a fresh scan to tell whether the plan is stale.
import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { readdirSync, readFileSync, statSync } from 'node:fs';
import { join, resolve, sep } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const VERSION = '0.2.0';
const MAX_CODE = 220;
const MAPPING = fileURLToPath(new URL('../references/mapping.md', import.meta.url));

const Q = String.raw`["\x27\x60]`; // any quote or backtick
// A server SDK method in camelCase (Node, Java, PHP), PascalCase (.NET) or snake_case (Python, Ruby), as a call.
const call = (...names) => String.raw`\.(?:${names.flatMap(n => [
  n,
  n[0].toUpperCase() + n.slice(1),
  n.replace(/[A-Z]/g, c => `_${c.toLowerCase()}`),
]).join('|')})\s*\(`;

// [mapping ID(s), regex]. A line gets the IDs of every rule it matches.
const RULES = [
  // Server: package and credentials
  ['server-package', String.raw`"opentok"\s*:|require\(\s*${Q}opentok${Q}\s*\)|\bfrom\s+${Q}opentok${Q}|\b(?:jest|vi)\.mock\(\s*${Q}opentok${Q}`],
  ['server-init', String.raw`\bnew\s+OpenTok\s*\(|\bOpenTok::OpenTok\.new\b|\bopentok\.Client\s*\(|\bfrom\s+opentok\s+import\b|\bnew\s+OpenTok\\OpenTok\s*\(|\buse\s+OpenTok\\`],
  ['credentials', String.raw`\b(?:OPENTOK|TOKBOX|OT)_API_(?:KEY|SECRET)\b|\bTOKBOX_[A-Z_]+\b|\bapi_?[Ss]ecret\b|\bAPI_SECRET\b`],
  [['credentials', 'client-identifier'], String.raw`\bapi_?[Kk]ey\b|\bAPI_KEY\b`],
  ['other-sdk', String.raw`^\s*opentok\b|gem\s+${Q}opentok${Q}|"opentok/opentok"\s*:|<artifactId>opentok-server-sdk<|com\.tokbox:opentok-server-sdk|Include="OpenTok"|pod\s+${Q}(?:OpenTok|OTXCFramework)${Q}|com\.opentok\.android:opentok-android-sdk|"opentok-react-native"\s*:`],

  // Server: sessions and tokens
  ['create-session', call('createSession') + String.raw`|\bmediaMode\b|\barchiveMode\b`],
  ['token', call('generateToken')],

  // Server: REST features
  ['archive', call('startArchive', 'stopArchive', 'getArchive', 'deleteArchive', 'listArchives', 'addArchiveStream', 'removeArchiveStream', 'setArchiveLayout')],
  ['broadcast', call('startBroadcast', 'stopBroadcast', 'getBroadcast', 'listBroadcasts', 'setBroadcastLayout', 'addBroadcastStream', 'removeBroadcastStream')],
  ['moderation', call('forceDisconnect', 'forceMuteStream', 'forceMuteAll', 'disableForceMute')],
  // Server-side signal(sessionId, connectionId, payload). Client-side session.signal(...) is not this row.
  ['server-signal', String.raw`(?<![Ss]ession)\.signal\s*\(\s*(?!\{)[\w.$]`],
  ['streams', call('getStream', 'listStreams', 'setStreamClassLists')],
  ['sip', call('dial', 'playDTMF')],
  ['audio-connector', call('websocketConnect')],
  ['captions', call('startCaptions', 'stopCaptions')],
  ['render', call('startRender', 'stopRender', 'getRender', 'listRenders')],
  ['callbacks-api', call('registerCallback', 'unregisterCallback', 'listCallbacks')],
  ['rest-direct', String.raw`api\.opentok\.com|X-OPENTOK-AUTH|X-TB-PARTNER-AUTH|` + call('generateJwt')],
  ['callback-handler', String.raw`\bpartnerId\b|\bpartner_id\b`],

  // Client
  ['client-identifier', String.raw`\binitSession\s*\((?![^)]*(?:applicationId|appId|APPLICATION_ID))`],
  ['client-package', String.raw`"@opentok/client"\s*:|require\(\s*${Q}@opentok/client${Q}\s*\)|\bfrom\s+${Q}@opentok/client${Q}`],
  ['client-cdn', String.raw`static\.opentok\.com|tokbox\.com/v2/js`],
  ['network-test', String.raw`opentok-network-test-js`],
].map(([ids, src]) => [[].concat(ids), new RegExp(src)]);

const KEY_MATERIAL = /-----BEGIN [A-Z ]*PRIVATE KEY-----/;
// Lines that can hold a credential value: every value on them is redacted before printing.
const SENSITIVE_IDS = new Set(['credentials', 'server-init', 'client-identifier', 'rest-direct']);
const SENSITIVE_TEXT = /secret|private_?key|password/i;
// Quoted strings, matched left to right so a key's closing quote never starts a match.
const QUOTED = /(["'`])((?:\\.|(?!\1)[^\\])*)\1/g;
// NAME=value or NAME: value (env files, YAML, shell) where NAME looks like a credential and the value is a literal.
const NAMED_VALUE = /\b([\w.-]*(?:SECRET|[Ss]ecret|KEY|[Kk]ey|TOKEN|[Tt]oken|PASSWORD|[Pp]assword)[\w.-]*["'`]?)(\s*[:=]\s*)(?!["'`]|process\.env|os\.environ|ENV\[|\$\{|getenv|System\.getenv|Environment\.)([^\s,;)}\]]+)/g;

function redact(text, ids) {
  if (KEY_MATERIAL.test(text)) return '[redacted]';
  if (!ids.some(id => SENSITIVE_IDS.has(id)) && !SENSITIVE_TEXT.test(text)) return text;
  return text
    // Keep object keys and strings that look like variable names (OPENTOK_API_KEY); redact every other string.
    .replace(QUOTED, (m, q, body, offset, line) =>
      (/^\s*:/.test(line.slice(offset + m.length)) || /^[A-Z][A-Z0-9_]*$/.test(body) ? m : `${q}[redacted]${q}`))
    .replace(NAMED_VALUE, '$1$2[redacted]');
}

// Hits in a file that uses @vonage/video and not opentok, on calls named the same in both SDKs, are expected.
const SAME_NAME_IDS = new Set(['create-session', 'archive', 'broadcast', 'moderation', 'streams', 'sip']);
const OPENTOK_ONLY = /\.(?:listArchives|setArchiveLayout|listBroadcasts|setBroadcastLayout|addBroadcastStream|removeBroadcastStream|forceDisconnect|forceMuteStream|getStream|listStreams|dial)\s*\(|\bmediaMode\s*:\s*["'`](?:routed|relayed)["'`]/;
const USES_VONAGE_SERVER = /require\(\s*["'`]@vonage\/(?:video|server-sdk)["'`]\s*\)|\bfrom\s+["'`]@vonage\/(?:video|server-sdk)["'`]/;
const USES_OPENTOK_SERVER = /require\(\s*["'`]opentok["'`]\s*\)|\bfrom\s+["'`]opentok["'`]/;
const CODE_EXT = /\.(?:[cm]?js|jsx|ts|tsx|vue|svelte|astro|html?|ejs|hbs|json|py|rb|php|java|kt|kts|cs|swift|gradle|ya?ml|toml)$/;
const MANIFESTS = /^(?:requirements[\w.-]*\.txt|Pipfile|pyproject\.toml|Gemfile|composer\.json|pom\.xml|build\.gradle(?:\.kts)?|[\w.-]+\.csproj|Podfile|Package\.swift)$/;
const HASH_COMMENTS = /\.(?:py|rb|ya?ml|toml|txt)$|^(?:Pipfile|Gemfile|Podfile)$/;
const SKIP_DIRS = new Set(['node_modules', 'dist', 'build', 'coverage', 'vendor', 'Pods', 'venv', '__pycache__']);
const SKIP_FILES = new Set(['package-lock.json', 'npm-shrinkwrap.json', 'yarn.lock', 'pnpm-lock.yaml', 'composer.lock', 'Gemfile.lock', 'Podfile.lock', 'poetry.lock']);
const COMMENT = /^\s*(?:\/\/|\/\*|\*|<!--)/;
const HASH_COMMENT = /^\s*#/;

const STATUSES = new Set(['direct', 'decide', 'none']);

// Reads ID → { status } from every table in mapping.md that has ID and Status columns.
export function readMapping(path = MAPPING) {
  const mapping = {};
  let cols = null;
  for (const line of readFileSync(path, 'utf8').split('\n')) {
    if (!line.startsWith('|')) { cols = null; continue; }
    // Split on unescaped pipes only: a cell may contain `\|` (for example `on('a' \| 'b')`).
    const cells = line.split(/(?<!\\)\|/).slice(1, -1).map(c => c.trim().replace(/^`|`$/g, ''));
    if (!cols) {
      cols = { id: cells.indexOf('ID'), status: cells.indexOf('Status') };
      if (cols.id < 0 || cols.status < 0) cols = { skip: true };
    } else if (!cols.skip && !/^-+$/.test(cells[0])) {
      mapping[cells[cols.id]] = { status: cells[cols.status] };
    }
  }
  for (const [id, { status }] of Object.entries(mapping)) if (!STATUSES.has(status)) throw new Error(`mapping.md row "${id}" has status "${status}"; expected one of ${[...STATUSES].join(', ')}`);
  for (const [ids] of RULES) for (const id of ids) if (!mapping[id]) throw new Error(`rule ID "${id}" is not in mapping.md`);
  return mapping;
}

function skipped(relPath) {
  const parts = relPath.split('/');
  const name = parts[parts.length - 1];
  return parts.some(p => p.startsWith('.')) ||
    parts.slice(0, -1).some(p => SKIP_DIRS.has(p)) ||
    SKIP_FILES.has(name) ||
    !(CODE_EXT.test(name) || MANIFESTS.test(name)) ||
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
    return out.split('\0').filter(Boolean)
      .filter(p => !skipped(p))
      .filter(p => {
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

export function scan(root) {
  const files = listFiles(root).map(p => p.split(sep).join('/')).sort();
  const hits = [];
  const fingerprint = createHash('sha256');
  for (const file of files) {
    const buf = readFileSync(join(root, file));
    if (buf.subarray(0, 8000).includes(0)) continue; // binary
    const name = file.split('/').pop();
    const hashComments = HASH_COMMENTS.test(name);
    const before = hits.length;
    const content = buf.toString('utf8');
    const ported = USES_VONAGE_SERVER.test(content) && !USES_OPENTOK_SERVER.test(content);
    content.split(/\r?\n/).forEach((text, i) => {
      if (COMMENT.test(text) || (hashComments && HASH_COMMENT.test(text))) return;
      // `other-sdk`'s bare `opentok` line only means something in a Python requirements file.
      const ids = [...new Set(RULES.filter(([ruleIds, re]) =>
        re.test(text) && !(ruleIds[0] === 'other-sdk' && /^\s*opentok\b/.test(text) && !/^requirements|^Pipfile$|^pyproject\.toml$/.test(name)),
      ).flatMap(([ruleIds]) => ruleIds))];
      if (!ids.length) return;
      const code = redact(text, ids).trim();
      const hit = { file, line: i + 1, ids, code: code.length > MAX_CODE ? `${code.slice(0, MAX_CODE)}…` : code };
      if (ported && ids.every(id => SAME_NAME_IDS.has(id)) && !OPENTOK_ONLY.test(text)) hit.expected = 'same name in @vonage/video';
      hits.push(hit);
    });
    if (hits.length > before) fingerprint.update(`${file}\0${createHash('sha256').update(buf).digest('hex')}\n`);
  }
  return { files, hits, fingerprint: `sha256:${fingerprint.digest('hex').slice(0, 16)}` };
}

function main() {
  const root = resolve(process.argv[2] || '.');
  if (!statSync(root).isDirectory()) throw new Error(`target is not a directory: ${root}`);
  const mapping = readMapping();
  const { files, hits, fingerprint } = scan(root);
  const ids = {};
  for (const h of hits) if (!h.expected) for (const id of h.ids) (ids[id] ||= { ...mapping[id], hits: 0 }).hits++;
  const byStatus = {};
  for (const { status, hits: n } of Object.values(ids)) byStatus[status] = (byStatus[status] || 0) + n;
  const filesWithHits = [...new Set(hits.map(h => h.file))];
  const report = {
    scanner: `detect.mjs ${VERSION}`,
    target: root,
    head: git(root, ['rev-parse', 'HEAD'])?.trim() || null,
    fingerprint,
    filesScanned: files.length,
    filesWithHits,
    byStatus,
    expected: hits.filter(h => h.expected).length,
    ids,
    hits: '__HITS__',
  };
  const hitLines = hits.length ? `[\n${hits.map(h => `    ${JSON.stringify(h)}`).join(',\n')}\n  ]` : '[]';
  process.stdout.write(`${JSON.stringify(report, null, 2).replace('"__HITS__"', hitLines)}\n`);
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  try {
    main();
  } catch (e) {
    process.stderr.write(`DETECT ERROR: ${e.message}. Inventory incomplete.\n`);
    process.exit(1);
  }
}
