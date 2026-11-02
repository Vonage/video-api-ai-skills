#!/usr/bin/env node
// Read-only Twilio Video usage scanner for the twilio-to-vonage-video-web skill.
// Usage: node scripts/detect.mjs [TARGET]   (TARGET defaults to the current directory)
// Prints a JSON inventory to stdout. Needs only Node.js 18+, no packages.
// Inside a git repo it lists files with `git ls-files`, so .gitignore is respected; otherwise it walks the tree.
// Skips hidden files and folders (including .env), Markdown, lockfiles, minified files, source maps,
// binaries, and build output. Exits nonzero on any error, so an incomplete inventory is never printed.
import { execFileSync } from 'node:child_process';
import { readdirSync, readFileSync, statSync } from 'node:fs';
import { basename, join, resolve, sep } from 'node:path';

const VERSION = '1.0.0';
const MAX_CODE = 220;

const Q = String.raw`["\x27\x60]`; // any quote or backtick
const IMPORT = String.raw`require\(\s*${Q}twilio(-video)?${Q}\s*\)|from\s+${Q}twilio(-video)?${Q}|Twilio\.Video|sdk\.twilio\.com`;

// One regex per group. A line can match several groups; if it matches GAP, it is a Twilio-only feature.
const GROUPS = {
  DEPS: String.raw`"(twilio-video|twilio|@twilio/[a-z-]+)"\s*:|${IMPORT}|import\(\s*${Q}twilio-video|media\.twiliocdn\.com|twilio-video(\.min)?\.js`,
  CONNECT: String.raw`\b(Video\.)?connect\(\s*[\w.$"\x27\x60]*[Tt]oken|\bname\s*:\s*\w*[Rr]oom\w*|\.name\s*=\s*\w*[Rr]oom\w*`,
  SUPPORT: String.raw`\bisSupported\b|Logger\.getLogger|\bTwilioError\b`,
  LOCAL: String.raw`\b(createLocalTracks|createLocalAudioTrack|createLocalVideoTrack)\s*\(|new\s+(Video\.)?Local(Audio|Video)Track\s*\(|\b(un)?publishTracks?\s*\(|\blocalParticipant\b|\.(audioTracks|videoTracks|dataTracks)\b|\.mediaStreamTrack\b|\.(enable|disable|restart)\s*\(|\bisEnabled\b|[Tt]rack\w*\.stop\s*\(`,
  REMOTE: String.raw`\.participants\b|\.tracks\.forEach|\.(on|once|off|addListener|removeListener)\(\s*${Q}(participantConnected|participantDisconnected|participantReconnecting|participantReconnected|trackSubscribed|trackUnsubscribed|trackPublished|trackUnpublished|trackSubscriptionFailed|trackEnabled|trackDisabled|trackStarted|trackStopped|trackDimensionsChanged|subscribed|unsubscribed|started|stopped|enabled|disabled)${Q}`,
  RENDER: String.raw`\.(attach|detach)\s*\(`,
  LIFECYCLE: String.raw`\b\w*[Rr]oom\w*\.disconnect\s*\(|\.(on|once)\(\s*${Q}(disconnected|reconnecting|reconnected)${Q}`,
  GAP: String.raw`LocalDataTrack|[Dd]ataTrack\w*\.send|\.on\(\s*${Q}(message|trackMessage)${Q}|networkQuality\w*|dominantSpeaker\w*|bandwidthProfile|clientTrackSwitchOffControl|contentPreferencesMode|maxSubscriptionBitrate|renderDimensions|trackSwitchOffMode|\.setPriority\s*\(|\.switch(On|Off)\s*\(|\bisSwitchedOff\b|setContentPreferences|renderHint|preferred(Audio|Video)Codecs|maxAudioBitrate|maxVideoBitrate|addProcessor|removeProcessor|VideoProcessor|noiseCancellation|automaticSubscription|\.getStats\s*\(|\b\w+\._signaling\b|recordingRules|\bcompositions?\b|statusCallback|\.video\.(v1\.)?(rooms|recordings|compositions|compositionHooks)`,
  TOKEN: String.raw`\bAccessToken\b|\bVideoGrant\b|\btoJwt\s*\(|\bTWILIO_[A-Z_]+\b|new\s+Twilio\s*\(|require\(\s*${Q}twilio${Q}\s*\)\s*\(`,
  DOMAINS: String.raw`twilio\.com|twiliocdn\.com|twil\.io|[Cc]ontent-[Ss]ecurity-[Pp]olicy|connect-src|media-src`,
};
const PATTERNS = Object.entries(GROUPS).map(([group, src]) => [group, new RegExp(src)]);
const IMPORT_RE = new RegExp(IMPORT);

const SKIP_DIRS = new Set(['node_modules', 'dist', 'build', 'coverage']);
const SKIP_FILES = new Set(['package-lock.json', 'yarn.lock', 'pnpm-lock.yaml']);

function skipped(relPath) {
  const parts = relPath.split('/');
  const name = parts[parts.length - 1];
  return parts.some(p => p.startsWith('.')) ||
    parts.slice(0, -1).some(p => SKIP_DIRS.has(p)) ||
    SKIP_FILES.has(name) ||
    /\.(min\.js|map|md)$/.test(name);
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
      .filter(p => { // tracked files can be deleted on disk; submodules are directories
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

function scan(root) {
  const files = listFiles(root).map(p => p.split(sep).join('/')).sort();
  const hits = [];
  const importing = [];
  for (const file of files) {
    const buf = readFileSync(join(root, file));
    if (buf.subarray(0, 8000).includes(0)) continue; // binary
    const lines = buf.toString('utf8').split(/\r?\n/);
    let imports = false;
    lines.forEach((text, i) => {
      const groups = PATTERNS.filter(([, re]) => re.test(text)).map(([group]) => group);
      if (!groups.length) return;
      if (IMPORT_RE.test(text)) imports = true;
      const code = text.trim();
      hits.push({ file, line: i + 1, groups, code: code.length > MAX_CODE ? `${code.slice(0, MAX_CODE)}…` : code });
    });
    if (imports) importing.push(file);
  }
  const counts = Object.fromEntries(Object.keys(GROUPS).map(g => [g, hits.filter(h => h.groups.includes(g)).length]));
  return { files, importing, hits, counts };
}

try {
  const root = resolve(process.argv[2] || '.');
  if (!statSync(root).isDirectory()) throw new Error(`target is not a directory: ${root}`);
  const { files, importing, hits, counts } = scan(root);
  const report = {
    scanner: `detect.mjs ${VERSION}`,
    target: root,
    head: git(root, ['rev-parse', 'HEAD'])?.trim() || null,
    filesScanned: files.length,
    counts,
    importing,
    hits: '__HITS__',
  };
  // One hit per line keeps the output short enough to read.
  const hitLines = hits.length ? `[\n${hits.map(h => `    ${JSON.stringify(h)}`).join(',\n')}\n  ]` : '[]';
  process.stdout.write(`${JSON.stringify(report, null, 2).replace('"__HITS__"', hitLines)}\n`);
} catch (e) {
  process.stderr.write(`DETECT ERROR: ${e.message}. Inventory incomplete.\n`);
  process.exit(1);
}
