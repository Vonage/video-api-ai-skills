#!/usr/bin/env node
// Read-only Twilio Video usage scanner for the twilio-to-vonage-video-api-web skill.
// Usage: node scripts/detect.mjs [TARGET]   (TARGET defaults to the current directory)
// Prints a JSON inventory to stdout: every line that uses Twilio, tagged with the IDs of the
// references/mapping.md rows it matches and those rows' statuses. Needs only Node.js 18+, no packages.
// Inside a git repo it lists files with `git ls-files`, so .gitignore is respected; otherwise it walks the tree.
// Scans source, HTML and JSON files only. Skips hidden files and folders (including .env), lockfiles, minified
// files, build output, and comment lines. Exits nonzero on any error, so an incomplete inventory is never printed.
// `fingerprint` hashes the path and content of every file with a hit. The plan records it, and Apply compares it
// with a fresh scan to tell whether the plan is stale.
import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { readdirSync, readFileSync, statSync } from 'node:fs';
import { join, resolve, sep } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const VERSION = '2.3.0';
const MAX_CODE = 220;
const MAPPING = fileURLToPath(new URL('../references/mapping.md', import.meta.url));

const Q = String.raw`["\x27\x60]`; // any quote or backtick
// Listening for, emitting, or counting listeners of an event (tests and mocks emit Twilio events too).
const on = names => String.raw`\??\.(?:on|once|off|addListener|removeListener|prependListener|emit|listenerCount|listeners)\(\s*${Q}(?:${names})${Q}`;
const ON_PARTICIPANT = String.raw`[Pp]articipant\w*`;
const NOT_ON_PARTICIPANT = String.raw`(?<![Pp]articipant\w*)`;
// An option or property name used as a key, a property, or shorthand, but not as a plain variable.
const opt = names => String.raw`\b(?:${names})\s*:|\.(?:${names})\b|(?<!\$)\{[^{}()]*\b(?:${names})\s*(?=[,}])`;

// [mapping ID(s), regex]. A line gets the IDs of every rule it matches. A rule with several IDs means
// the line could be either one; the agent picks during Analyze.
const RULES = [
  // Packages, imports, server
  ['import', String.raw`"twilio-video"\s*:|require\(\s*${Q}twilio-video${Q}\s*\)|from\s+${Q}(?:[^"\x27\x60]*/)?twilio-video${Q}|\b(?:jest|vi)\.(?:do)?[mM]ock\(\s*${Q}twilio-video${Q}|\bdeclare\s+module\s+${Q}twilio-video${Q}|import\(\s*${Q}twilio-video|\bTwilio\.Video\b|sdk\.twilio\.com|media\.twiliocdn\.com|twilio-video(\.min)?\.js`],
  ['other-package', String.raw`"@twilio(?:-labs)?/(?!video-processors|krisp)[\w-]+"\s*:|require\(\s*${Q}@twilio(?:-labs)?/(?!video-processors|krisp)|from\s+${Q}@twilio(?:-labs)?/(?!video-processors|krisp)`],
  ['token', String.raw`"twilio"\s*:|require\(\s*${Q}twilio${Q}\s*\)(?!\s*\()|\bfrom\s+${Q}twilio${Q}|\b(?:jest|vi)\.mock\(\s*${Q}twilio${Q}|\bAccessToken\b|\bVideoGrant\b|\btoJwt\s*\(|\.addGrant\s*\(|\btoken\.identity\s*=|\bTWILIO_[A-Z_]+\b|${Q}/token\b`],
  ['rest-api', String.raw`require\(\s*${Q}twilio${Q}\s*\)\s*\(|new\s+Twilio\s*\(|statusCallback|\.video\.(?:v1\.)?rooms\b`],
  ['recording', String.raw`recordingRules|\brecordParticipantsOnConnect\b|\bcompositions?\b|\.video\.(?:v1\.)?(?:recordings|compositions|compositionHooks)|\.isRecording\b|` + on('recordingStarted|recordingStopped')],
  ['post-call-transcription', String.raw`\.intelligence\.(?:v2\.)?(?:transcripts|services)\b`],
  ['twilio-url', String.raw`(?<!sdk\.)twilio\.com|(?<!media\.)twiliocdn\.com|twil\.io`],

  // Room and connection
  ['is-supported', String.raw`\bisSupported\b`],
  ['logger', String.raw`\bLogger\.getLogger\(|\.getLogger\(\s*${Q}twilio-video|\b\w*[Ll]ogger\.setLevel\(`],
  ['connect', String.raw`\b(?:Video\.)?connect\(\s*[\w.$"\x27\x60]*[Tt]oken|\bVideo\.connect\b(?!\s*\()|\bname\s*:\s*(?:\w*[Rr]oom\w*|${Q}[^"\x27\x60]*room[^"\x27\x60]*${Q})|\.name\s*=\s*\w*[Rr]oom\w*|\btracks\s*:\s*\[\s*\]`],
  ['disconnect', String.raw`\b\w*[Rr]oom\w*[!?]?\.disconnect\b`],
  ['room-name', String.raw`\b\w*[Rr]oom\w*[!?]?\.(?:name|sid)\b`],
  ['room-state', String.raw`\b\w*[Rr]oom\w*[!?]?\.state\b`],
  ['connect-region', String.raw`\bregion\s*:`],
  ['room-disconnected', NOT_ON_PARTICIPANT + on('disconnected')],
  ['room-reconnecting', NOT_ON_PARTICIPANT + on('reconnecting|reconnected')],

  // Participants
  ['local-participant', String.raw`\.localParticipant\b|\{[^}]*\blocalParticipant\b[^}]*\}\s*=`],
  ['participants', String.raw`\.participants\b`],
  ['participant-sid', String.raw`\b\w*(?:[Pp]articipant|[Ss]peaker)\w*\.sid\b|\{[^}]*\bsid\b[^}]*\}\s*=\s*\w*[Pp]articipant`],
  ['identity', String.raw`\b\w*(?:[Pp]articipant|[Ss]peaker)\w*\.identity\b|\{[^}]*\bidentity\b[^}]*\}\s*=\s*\w*[Pp]articipant`],
  ['participant-tracks', String.raw`\.(?:audioTracks|videoTracks|tracks)\b(?!\s*:)`],
  ['participant-state', String.raw`\b\w*[Pp]articipant\w*\.state\b`],
  ['participant-connected', on('participantConnected')],
  ['participant-disconnected', on('participantDisconnected') + '|' + ON_PARTICIPANT + on('disconnected')],
  ['participant-reconnecting', on('participantReconnecting|participantReconnected') + '|' + ON_PARTICIPANT + on('reconnecting|reconnected')],

  // Local media
  [['local-tracks', 'preview-tracks'], String.raw`\b(?:createLocalTracks|createLocalAudioTrack|createLocalVideoTrack)\s*[(:]|\.(?:createLocalTracks|createLocalAudioTrack|createLocalVideoTrack)\b`],
  ['local-tracks', String.raw`\btracks\s*:\s*\[?\s*(?!\w*[Dd]ata)[A-Za-z_$]`],
  ['track-from-media', String.raw`new\s+(?:Video\.)?LocalAudioTrack\s*\(`],
  [['track-from-media', 'screen-share'], String.raw`new\s+(?:Video\.)?LocalVideoTrack\s*\(`],
  ['screen-share', String.raw`\.getDisplayMedia\s*\(`],
  ['device-options', String.raw`\bdeviceId\s*[:=]\s*\{|(?<!\$)\{\s*deviceId\s*\}`],
  ['capture-options', String.raw`\bvideo\s*:\s*\{[^}]*\b(?:width|height|frameRate)\b`],
  ['publish-track', String.raw`\b(?:un)?publishTracks?\b`],
  ['local-track-published', String.raw`\b\w*[Ll]ocalParticipant` + on('trackPublished|trackUnpublished|trackPublicationFailed')],
  ['track-enable', String.raw`(?<!noiseCancellation\??)\.(?:enable|disable)\b(?!d)`],
  ['track-restart', String.raw`\.restart\b`],
  ['track-stop', String.raw`\b\w*[Tt]racks?\w*(?:\[[^\]]+\])?[!?]?\.stop\b`],
  ['media-stream-track', opt('mediaStreamTrack')],

  // Remote media
  ['track-subscribed', String.raw`(?<![Ll]ocalParticipant\??)` + on('trackSubscribed|trackPublished|subscribed|trackSubscriptionFailed') + String.raw`|\bautomaticSubscription\b`],
  ['track-unsubscribed', String.raw`(?<![Ll]ocalParticipant\??)` + on('trackUnsubscribed|trackUnpublished|unsubscribed')],
  ['publication', String.raw`\b\w*[Pp]ub(?:lication)?\w*\.(?:track|isSubscribed|trackSid)\b|\btrackSid\s*:|\}\s*=\s*\w*[Pp]ublication\b|\{\s*track\b[^}]*\}\s*=|\]\.track\b`],
  ['track-kind', String.raw`\b\w*(?:[Tt]rack|[Pp]ublication)\??\.kind\b|\.kind\s*[!=]==?\s*${Q}(?:audio|video|data)${Q}|\bkind\s*:\s*${Q}(?:audio|video|data)${Q}`],
  ['video-dimensions', String.raw`\.dimensions\b`],
  ['track-name', String.raw`\.trackName\b|\btrackName\s*:|\b\w*[Tt]rack\.name\b`],
  ['attach', String.raw`\.(?:attach|detach)\b`],
  ['remote-enabled', String.raw`(?<!noiseCancellation\??)\.isEnabled\b|\bisEnabled\s*:|\.isTrackEnabled\b`],
  ['track-enabled-event', on('trackEnabled|trackDisabled|enabled|disabled')],
  ['track-started', on('trackStarted|started')],
  ['track-stopped', on('trackStopped|stopped')],
  ['track-dimensions', on('trackDimensionsChanged|dimensionsChanged')],

  // Twilio-only features
  ['data-track', String.raw`\bLocalDataTrack\b|[Dd]ataTrack\w*\.send\s*\(|\.dataTracks\b|\btracks\s*:\s*\[\s*\w*[Dd]ata|` + on('message|trackMessage')],
  ['dominant-speaker', opt('dominantSpeaker') + '|' + on('dominantSpeakerChanged')],
  ['network-quality', opt('networkQuality|networkQualityLevel|networkQualityStats') + String.raw`|\.setNetworkQualityConfiguration\s*\(|` + on('networkQualityLevelChanged')],
  ['bandwidth-profile', opt('bandwidthProfile|clientTrackSwitchOffControl|contentPreferencesMode|maxSubscriptionBitrate|renderDimensions|trackSwitchOffMode|dominantSpeakerPriority|renderHints?') + String.raw`|\.setPriority\b|\.switch(?:On|Off)\s*\(|\.isSwitchedOff\b|\.setContentPreferences\s*\(|` + on('switchedOff|switchedOn|trackSwitchedOff|trackSwitchedOn')],
  ['codec-preferences', opt('preferredAudioCodecs|preferredVideoCodecs')],
  ['bitrate-caps', opt('maxAudioBitrate|maxVideoBitrate') + String.raw`|\.setParameters\s*\(`],
  ['video-processors', String.raw`\.(?:add|remove)Processor\b|\b(?:add|remove)Processor\s*:|VideoProcessor|\b[A-Z]\w*BackgroundProcessor\b|\bprocessFrame\s*\(|\.processor\b|@twilio/video-processors`],
  ['noise-cancellation', opt('noiseCancellation\\w*') + String.raw`|\bnoiseCancellation\??\.\w+|@twilio/krisp`],
  ['transcriptions', opt('receiveTranscriptions') + '|' + on('transcription')],
  ['stats', String.raw`\.getStats\s*\(|\b(?:local|remote)(?:Audio|Video)TrackStats\b`],
  ['error-codes', String.raw`\bTwilioError\b|\.code\s*===?\s*[25]\d{4}\b`],
  ['sdk-internals', String.raw`\b\w+\._signaling\b`],
  ['preflight', String.raw`\brunPreflight\b|\bPreflightTest\b`],
  ['ice-config', String.raw`\b(?:iceServers|iceTransportPolicy|rtcConfiguration)\s*:`],
  ['rtc-peer-connection', String.raw`\bRTCPeerConnection\s*:`],
].map(([ids, src]) => [[].concat(ids), new RegExp(src)]);

const IMPORT_RE = RULES.find(([ids]) => ids[0] === 'import')[1];
// Vonage Video API Client SDK in the same file: a file that still has Twilio and already has Vonage is reported in `mixed`.
const VONAGE_RE = /require\(\s*["'`](?:@vonage\/client-sdk-video|@opentok\/client)["'`]\s*\)|from\s+["'`](?:@vonage\/client-sdk-video|@opentok\/client)["'`]|\bOT\.(?:initSession|initPublisher)\b/;
const SCANNED = /\.(?:[cm]?js|jsx|ts|tsx|vue|svelte|astro|html?|ejs|hbs|json)$/;
const SKIP_DIRS = new Set(['node_modules', 'dist', 'build', 'coverage']);
const SKIP_FILES = new Set(['package-lock.json', 'yarn.lock', 'pnpm-lock.yaml']);
const COMMENT = /^\s*(?:\/\/|\/\*|\*|<!--)/;
// The title of a test (`it('should call track.stop', …)`) names APIs without using them: blank it before matching.
const TEST_TITLE = /^(\s*(?:it|test|describe|context)(?:\.(?:only|skip|todo|concurrent))?\(\s*)(["'`])(?:\\.|(?!\2)[^\\])*\2/;

const STATUSES = new Set(['direct', 'recipe', 'decide', 'none']);

// Reads ID → { status, recipe } from every table in mapping.md that has ID and Status columns.
export function readMapping(path = MAPPING) {
  const mapping = {};
  let cols = null;
  for (const line of readFileSync(path, 'utf8').split('\n')) {
    if (!line.startsWith('|')) { cols = null; continue; }
    // Split on unescaped pipes only: a cell may contain `\|` (for example `on('a' \| 'b')`).
    const cells = line.split(/(?<!\\)\|/).slice(1, -1).map(c => c.trim().replace(/^`|`$/g, ''));
    if (!cols) {
      cols = { id: cells.indexOf('ID'), status: cells.indexOf('Status'), recipe: cells.indexOf('Recipe') };
      if (cols.id < 0 || cols.status < 0) cols = { skip: true };
    } else if (!cols.skip && !/^-+$/.test(cells[0])) {
      mapping[cells[cols.id]] = { status: cells[cols.status], recipe: cells[cols.recipe] || null };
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

export function scan(root) {
  const files = listFiles(root).map(p => p.split(sep).join('/')).sort();
  const hits = [];
  const importing = [];
  const mixed = [];
  const fingerprint = createHash('sha256');
  for (const file of files) {
    const buf = readFileSync(join(root, file));
    if (buf.subarray(0, 8000).includes(0)) continue; // binary
    let imports = false;
    let vonage = false;
    const before = hits.length;
    buf.toString('utf8').split(/\r?\n/).forEach((text, i) => {
      if (COMMENT.test(text)) return;
      if (VONAGE_RE.test(text)) vonage = true;
      const matched = text.replace(TEST_TITLE, '$1$2$2');
      const ids = [...new Set(RULES.filter(([, re]) => re.test(matched)).flatMap(([ruleIds]) => ruleIds))];
      if (!ids.length) return;
      if (IMPORT_RE.test(text) && !file.endsWith('.json')) imports = true;
      const code = text.trim();
      hits.push({ file, line: i + 1, ids, code: code.length > MAX_CODE ? `${code.slice(0, MAX_CODE)}…` : code });
    });
    if (imports) importing.push(file);
    if (imports && vonage) mixed.push(file);
    if (hits.length > before) fingerprint.update(`${file}\0${createHash('sha256').update(buf).digest('hex')}\n`);
  }
  return { files, importing, mixed, hits, fingerprint: `sha256:${fingerprint.digest('hex').slice(0, 16)}` };
}

function main() {
  const root = resolve(process.argv[2] || '.');
  if (!statSync(root).isDirectory()) throw new Error(`target is not a directory: ${root}`);
  const mapping = readMapping();
  const { files, importing, mixed, hits, fingerprint } = scan(root);
  const ids = {};
  for (const h of hits) for (const id of h.ids) (ids[id] ||= { ...mapping[id], hits: 0 }).hits++;
  const byStatus = {};
  for (const { status, hits: n } of Object.values(ids)) byStatus[status] = (byStatus[status] || 0) + n;
  const report = {
    scanner: `detect.mjs ${VERSION}`,
    target: root,
    head: git(root, ['rev-parse', 'HEAD'])?.trim() || null,
    fingerprint,
    filesScanned: files.length,
    byStatus,
    ids,
    importing,
    mixed,
    hits: '__HITS__',
  };
  // One hit per line keeps the output short enough to read.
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
