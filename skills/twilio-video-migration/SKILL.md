---
name: twilio-video-migration
description: Migrate a web app from Twilio Programmable Video (twilio-video.js) to the Vonage Video API (@vonage/client-sdk-video) — scan the repo for Twilio usage, write a migration report with API mapping and flagged feature gaps, then port the client and token endpoint after approval.
compatibility: opencode
version: "1.0.0"
metadata:
  audience: developers
  workflow: twilio-video-migration
  platforms: web
---

## When to use me

- Migrate a web app from Twilio Video (`twilio-video`, `Twilio.Video`) to Vonage Video (`@vonage/client-sdk-video`, OpenTok.js).
- Assess the effort or risk of leaving Twilio Programmable Video.
- Replace a Twilio `AccessToken`/`VideoGrant` token server.

Ask first if the target repo or the part of it in scope (for example one app in a monorepo) is unclear.

## Scope

- In scope: browser apps using `twilio-video` (npm or CDN) and one Node token endpoint.
- Out of scope (list in the report, do not port): iOS, Android, React Native, and Twilio server SDKs in languages other than Node.
- Twilio REST calls inside the in-scope app (Rooms, Recordings, Compositions, status callbacks) are gap G9, not out of scope.
- Target Vonage Video with Application ID + private key auth, not legacy OpenTok API key/secret projects.

Prerequisites: `rg` (ripgrep); Node.js 22+ for the token endpoint (required by `@vonage/video@1.31.1`); a Vonage Application with the Video capability. The agent needs only the Application ID and the private key path, never the key contents.

## Rules

- Stay read-only until the user approves the report.
- Never port a gap. Remove the Twilio-only call or option, leave `// MIGRATION-GAP(Gn): <feature> not ported — see migration report`, and keep the surrounding feature working without it (for example, show the local participant on the main stage when there is no dominant speaker). Do not implement the "nearest concept".
- A Twilio API missing from `reference/concepts.md` is a gap. Do not guess an equivalent.
- Never read, print, or commit `.env` files, private keys, or tokens. Refer to them by variable name or path.
- Never touch Twilio accounts or REST resources. Decommissioning Twilio is the user's step.
- Pin exact versions: `@vonage/client-sdk-video@2.35.3`, `@vonage/video@1.31.1`. Run `npm view <pkg> version` and mention any newer version.
- Keep the app's code style, framework, bundler, and file layout. Change the smallest surface that removes Twilio.

## Workflow

1. Scan the repo and classify every hit with `reference/concepts.md`.
2. Write the report, present it, and stop.
3. Continue only after the user approves the report, including the gap decisions.
4. Port, following the steps in order.
5. Verify: build, re-scan, two-browser test.
6. Hand over the onboarding checklist.

## 1. Scan and classify

Set `TARGET` to the repo root. The scanner is read-only, respects `.gitignore`, and skips Markdown, lockfiles, and build output.

```bash
TARGET="${TARGET:-.}" bash <<'SCAN'
# Read-only Twilio Video usage scanner. Needs ripgrep. Q matches any quote or backtick.
set -u
cd "$TARGET" || exit 1
Q='["\x27\x60]'
IMPORT="require\(\s*${Q}twilio(-video)?${Q}\s*\)|from\s+${Q}twilio(-video)?${Q}|Twilio\.Video|sdk\.twilio\.com"
scan() { # scan GROUP rg-args... ; rg exits 1 for no match and >1 for errors
  printf '\n### %s\n' "$1"; shift
  rg --sort path -n --no-heading --color=never --max-columns 220 --max-columns-preview \
    -g '!**/{node_modules,dist,build,coverage}/**' -g '!*.{min.js,map,md}' \
    -g '!{package-lock.json,yarn.lock,pnpm-lock.yaml}' "$@" .
  local rc=$?
  case $rc in 0) ;; 1) echo '(none)' ;; *) echo "SCAN ERROR (rg exit $rc): inventory incomplete" >&2; exit "$rc" ;; esac
}

scan DEPS      -e "\"(twilio-video|twilio|@twilio/[a-z-]+)\"\s*:|${IMPORT}|import\(\s*${Q}twilio-video|media\.twiliocdn\.com|twilio-video(\.min)?\.js"
scan CONNECT   -e "\b(Video\.)?connect\(\s*[\w.\$\"\x27\x60]*[Tt]oken|\bname\s*:\s*\w*[Rr]oom\w*|\.name\s*=\s*\w*[Rr]oom\w*"
scan SUPPORT   -e "\bisSupported\b|Logger\.getLogger|\bTwilioError\b"
scan LOCAL     -e "\b(createLocalTracks|createLocalAudioTrack|createLocalVideoTrack)\s*\(|new\s+(Video\.)?Local(Audio|Video)Track\s*\(|\b(un)?publishTracks?\s*\(|\blocalParticipant\b|\.(audioTracks|videoTracks|dataTracks)\b|\.mediaStreamTrack\b|\.(enable|disable|restart)\s*\(|\bisEnabled\b|[Tt]rack\w*\.stop\s*\("
scan REMOTE    -e "\.participants\b|\.tracks\.forEach|\.(on|once|off|addListener|removeListener)\(\s*${Q}(participantConnected|participantDisconnected|participantReconnecting|participantReconnected|trackSubscribed|trackUnsubscribed|trackPublished|trackUnpublished|trackSubscriptionFailed|trackEnabled|trackDisabled|trackStarted|trackStopped|trackDimensionsChanged|subscribed|unsubscribed|started|stopped|enabled|disabled)${Q}"
scan RENDER    -e "\.(attach|detach)\s*\("
scan LIFECYCLE -e "\b\w*[Rr]oom\w*\.disconnect\s*\(|\.(on|once)\(\s*${Q}(disconnected|reconnecting|reconnected)${Q}"
scan GAP       -e "LocalDataTrack|[Dd]ataTrack\w*\.send|\.on\(\s*${Q}(message|trackMessage)${Q}|networkQuality\w*|dominantSpeaker\w*|bandwidthProfile|clientTrackSwitchOffControl|contentPreferencesMode|maxSubscriptionBitrate|renderDimensions|trackSwitchOffMode|\.setPriority\s*\(|\.switch(On|Off)\s*\(|\bisSwitchedOff\b|setContentPreferences|renderHint|preferred(Audio|Video)Codecs|maxAudioBitrate|maxVideoBitrate|addProcessor|removeProcessor|VideoProcessor|noiseCancellation|automaticSubscription|\.getStats\s*\(|\b\w+\._signaling\b|recordingRules|\bcompositions?\b|statusCallback|\.video\.(v1\.)?(rooms|recordings|compositions|compositionHooks)"
scan TOKEN     -e "\bAccessToken\b|\bVideoGrant\b|\btoJwt\s*\(|\bTWILIO_[A-Z_]+\b|new\s+Twilio\s*\(|require\(\s*${Q}twilio${Q}\s*\)\s*\("
scan DOMAINS   -e "twilio\.com|twiliocdn\.com|twil\.io|[Cc]ontent-[Ss]ecurity-[Pp]olicy|connect-src|media-src"
scan FILES     -l -e "$IMPORT"
SCAN
```

Reading the output:

- Each `### GROUP` lists `path:line:code`. A line can appear in several groups; if it appears in `GAP`, it is a gap.
- `FILES` lists the entry points. Read each one once before classifying its hits.
- Mark false positives (for example `.enable(` on unrelated objects) as `n/a` in the report instead of dropping them.
- Port indirect usage (helpers that take a Twilio track and read `.mediaStreamTrack` or listen for `'started'`) together with its callers.

## 2. Report

Write the report to a file the user names (default `MIGRATION-REPORT.md` at the repo root, only after asking), or present it inline:

```markdown
# Twilio Video → Vonage Video migration report

## Summary
- Repo / scope: <path, apps in scope>
- Files importing Twilio: <n>  |  Hits: <n> (mapped <n>, gaps <n>, n/a <n>, out of scope <n>)
- Effort estimate: <S/M/L> — <one-line reason>
- Recommendation: <port now | port after gap decisions | do not port yet>

## Inventory and mapping
| # | file:line | Twilio usage | Vonage replacement | Notes |
|---|---|---|---|---|

## Gaps (not ported — decision needed)
| ID | file:line | Feature | Current behavior | Behavior after port | Nearest Vonage concept |
|---|---|---|---|---|---|

## Token server
- Current: <file:line, env vars by name, auth in place?>
- Replacement: Vonage token endpoint behind the app's auth
- Room name → sessionId storage: <in-memory for dev | DB/cache for prod>

## Out of scope
- <native apps, server SDKs in other languages>

## Risks
- <behavior differences, UI changes, browser support, CSP/firewall, credentials>
```

## 3. Port

1. Dependencies: remove `twilio-video` (and `twilio` if it only issues Video tokens), add the pinned packages. CDN apps: replace the Twilio `<script>` with `https://video.standard.vonage.com/v2/js/opentok.min.js` and use the global `OT`.
2. Token endpoint: replace `AccessToken`/`VideoGrant` with the example below. The client sends the room name and reads `{ applicationId, sessionId, token, identity }`.
3. `isSupported` and `Logger`.
4. `connect(token, options)` → `OT.initSession` + `session.connect` (wrap in a Promise if the caller awaits).
5. Local track creation → `OT.initPublisher` with mapped device IDs, resolution, and frame rate. Publish after connect.
6. Participants and track subscriptions → `connectionCreated`/`connectionDestroyed` and `streamCreated`/`streamDestroyed`.
7. `attach`/`detach` → the rendering pattern in `reference/concepts.md`.
8. `enable`/`disable`/`stop`/`publishTrack`/`unpublishTrack` → publisher controls.
9. `room.disconnect()` and the `disconnected` handler.
10. Apply the gap rule to every `Gn` in the report.
11. Remove remaining Twilio strings that affect behavior (env var names, error handling). List branding and docs in the report for the user.

Pitfalls:

- Older bundlers may fail to parse the prebuilt SDK (browserify 17 fails on `??=`). It is a self-contained UMD bundle, so skip parsing: `browserify --noparse=node_modules/@vonage/client-sdk-video/dist/js/opentok.js`, webpack `module.noParse`, or load it from the CDN.
- `audioSource: null` / `videoSource: null` disables the source; `undefined` uses the default device.
- A `connectionId` can start with a digit. Prefix it (for example `p-${connectionId}`) before using it as a DOM id.

Client:

```js
const OT = require('@vonage/client-sdk-video');

async function joinRoom(roomName) {
  const res = await fetch(`/token?roomName=${encodeURIComponent(roomName)}`);
  if (!res.ok) throw new Error(`Token request failed: ${res.status}`);
  const { applicationId, sessionId, token, identity } = await res.json();

  const session = OT.initSession(applicationId, sessionId);
  session.on('streamCreated', ({ stream }) => {
    const subscriber = session.subscribe(stream, undefined, { insertDefaultUI: false });
    subscriber.on('videoElementCreated', ({ element }) => document.getElementById('remote').appendChild(element));
  });
  await new Promise((resolve, reject) => session.connect(token, err => (err ? reject(err) : resolve())));

  const publisher = OT.initPublisher(undefined, { insertDefaultUI: false, name: identity });
  publisher.on('videoElementCreated', ({ element }) => document.getElementById('local').appendChild(element));
  try {
    await new Promise((resolve, reject) => session.publish(publisher, err => (err ? reject(err) : resolve())));
  } catch (err) {
    publisher.destroy(); // release camera/mic before surfacing the error
    session.disconnect();
    throw err;
  }
  return { session, publisher };
}
```

Token endpoint (Node, Express). `requireAuth` and `userMayJoinRoom` stand for the app's existing authentication and room authorization. Never issue a token to an unauthenticated caller or let the caller choose its identity.

```js
// Env: VONAGE_APPLICATION_ID, VONAGE_PRIVATE_KEY (path to private.key or its contents)
const { Video } = require('@vonage/video');

const video = new Video({
  applicationId: process.env.VONAGE_APPLICATION_ID,
  privateKey: process.env.VONAGE_PRIVATE_KEY,
});

// Twilio creates rooms by name on connect; Vonage needs a sessionId per room.
// Dev only: use a shared store (DB/cache) in production.
const sessions = new Map();
function sessionIdFor(roomName) {
  if (!sessions.has(roomName)) sessions.set(roomName, video.createSession({}).then(s => s.sessionId));
  return sessions.get(roomName);
}

app.get('/token', requireAuth, async (req, res) => {
  const roomName = String(req.query.roomName || '');
  if (!roomName) return res.status(400).json({ error: 'roomName is required' });
  if (!(await userMayJoinRoom(req.user, roomName))) return res.status(403).json({ error: 'Not allowed in this room' });
  const identity = String(req.user.id); // from the authenticated principal, never from the client
  try {
    const sessionId = await sessionIdFor(roomName);
    const token = video.generateClientToken(sessionId, {
      role: 'publisher',
      data: identity.slice(0, 1000), // visible to other participants
      expireTime: Math.floor(Date.now() / 1000) + 4 * 60 * 60, // epoch seconds, max 24 h
    });
    res.json({ applicationId: process.env.VONAGE_APPLICATION_ID, sessionId, token, identity });
  } catch {
    sessions.delete(roomName);
    res.status(500).json({ error: 'Could not create session or token' });
  }
});
```

## 4. Verify

1. Install with the project's package manager and run its build, tests, and lint. Fix errors before continuing.
2. Re-run the scanner. `DEPS` and `FILES` must show no Twilio imports. Every remaining hit must be a `MIGRATION-GAP` comment, branding, docs, an out-of-scope item from the report, or Vonage code that kept a Twilio-style name (`localParticipant`, `isSupported`, `session.connect(token, ...)`).
3. If the user has set Vonage credentials, open two tabs in the same room and confirm both see and hear each other. Otherwise report the live call as unverified.

## 5. Onboarding checklist

Give this to the user and track it in the report:

```markdown
## Vonage Video onboarding
- [ ] Vonage account (https://developer.vonage.com) and billing/plan confirmed
- [ ] Application with Video capability; private key in a secret manager, never in the repo
- [ ] VONAGE_APPLICATION_ID and VONAGE_PRIVATE_KEY set per environment
- [ ] Session strategy: room name → sessionId store, routed vs relayed, location
- [ ] Token policy: role per user type, TTL (max 24 h), refresh before reconnects, `/token` behind app auth
- [ ] G9 replacements if used: application callbacks for status callbacks, archiving for recordings/compositions
- [ ] CSP and firewall allow the Vonage SDK origin and media/signaling traffic; Twilio origins removed after cutover
- [ ] Gap decisions (G1–G13) recorded with owners
- [ ] Pre-call network test run from customer networks
- [ ] Staged cutover with monitoring and a rollback plan
- [ ] Twilio credentials, API keys, webhooks, and dependencies removed after cutover
```

## References

- Vonage Video getting started: https://developer.vonage.com/en/video/getting-started
- Vonage Video Web SDK reference: https://vonage.github.io/video-docs/video-js-reference/latest/
- Vonage Web SDK overview and install: https://developer.vonage.com/en/video/client-sdks/web/overview
- Vonage token creation: https://developer.vonage.com/en/video/guides/create-token
- Vonage Node server SDK (`@vonage/video`): https://github.com/Vonage/vonage-node-sdk
- Vonage network connectivity requirements: https://api.support.vonage.com/hc/en-us/articles/11117874324508
- Twilio Video JS API docs: https://sdk.twilio.com/js/video/latest/docs
- Twilio → Vonage migration guides: https://developer.vonage.com/en/blog/migration-from-twilio-to-vonage-video-guides-for-web-ios-android
