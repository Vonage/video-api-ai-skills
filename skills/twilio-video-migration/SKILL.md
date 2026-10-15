---
name: twilio-video-migration
description: Migrate a web app from Twilio Programmable Video (twilio-video.js) to the Vonage Video API (@vonage/client-sdk-video) — scan the repo for Twilio usage, produce a migration report with API mapping and flagged feature gaps, port the client and token endpoint after approval, and run the onboarding checklist.
compatibility: opencode
version: "1.0.0"
metadata:
  audience: developers
  workflow: twilio-video-migration
  platforms: web
---

## What I do

- Scan a repository (read-only) for every Twilio Video usage: SDK imports, connect, local and remote media, events, rendering, token server, REST calls, domains.
- Classify each hit as a direct mapping to the Vonage Video Web SDK or as a feature gap.
- Write a migration report (inventory with `file:line`, mapping per hit, flagged gaps, risks, next steps).
- After the user approves the report, port the web client and replace the Twilio `AccessToken` endpoint with a Vonage token endpoint.
- Verify the port (build, re-scan) and walk through the onboarding checklist.

## When to use me

Load this skill when the user asks to:

- migrate, port, or move a web app from Twilio Video to Vonage Video;
- replace `twilio-video` / `Twilio.Video` with `@vonage/client-sdk-video` / OpenTok.js;
- assess the effort or risk of leaving Twilio Programmable Video;
- replace a Twilio Video `AccessToken`/`VideoGrant` token server.

Ask before starting if the target repo, the part of the app in scope (for example one app in a monorepo), or the Node version is unclear.

## Scope (v1)

- In scope: browser apps using `twilio-video` (npm or CDN), plus one Node token endpoint.
- Out of scope: iOS, Android, React Native, Twilio server SDKs in other languages. Report these as out-of-scope hits; do not port them.
- Twilio REST calls for Rooms, Recordings, Recording Rules, Compositions, and status callbacks found inside the in-scope app (token endpoint or client) are a gap (see G9), not out of scope — they need a replacement decision, not a skip.
- Target: the Vonage Video API with Application ID and private key authentication. Do not target legacy OpenTok API key/secret projects.

## Prerequisites

- `rg` (ripgrep) installed. Node.js 22+ for the token endpoint (required by the pinned `@vonage/video@1.31.1` server dependency).
- A Vonage account and an Application with the Video capability enabled (see the onboarding checklist). The developer needs the Application ID and the private key file path. The agent never needs the key contents.

## Rules

- The scan and the report are read-only. Do not edit files until the user explicitly approves the report.
- Never port a gap. Gap code is removed or left disabled behind a `MIGRATION-GAP(Gn)` comment so the app still builds; the replacement is a product decision the user makes later.
- Never read, print, or commit `.env` files, private keys, or tokens. Reference credentials by variable name or file path only.
- Never touch Twilio accounts, consoles, or REST resources. Decommissioning Twilio is the user's step.
- Pin exact versions when adding dependencies (verified for this skill: `@vonage/client-sdk-video@2.35.3`, `@vonage/video@1.31.1`). Run `npm view <pkg> version` and mention it if a newer version exists.
- Keep the customer's code style, framework, bundler, and file layout. Change the smallest surface that removes Twilio.
- If a Twilio API is not in the mapping tables, treat it as a gap and flag it. Do not guess an equivalent.

## Workflow

1. Scan: run the scanner below on the target repo.
2. Classify: map every hit with the tables in "Mapping" and "Gaps".
3. Report: write the migration report from the template. Present it and stop.
4. Approval gate: continue only after the user approves the report, including the gap list.
5. Port: follow "Porting steps" in order.
6. Verify: build, re-scan, and run a two-browser test if Vonage credentials are available.
7. Onboard: walk through the onboarding checklist with the user.

## Step 1 — Scan

Run from any directory and set `TARGET` to the repo root. The scanner is read-only and respects `.gitignore` (built bundles that are ignored are skipped). Markdown files are skipped on purpose.

```bash
TARGET="${TARGET:-.}" bash <<'SCAN'
# Read-only Twilio Video usage scanner. Needs ripgrep (rg). Writes nothing.
# Q matches a single quote, double quote or backtick.
set -u
cd "$TARGET" || exit 1
Q='["\x27\x60]'
RG=(rg --sort path --line-number --no-heading --color=never --max-columns 220 --max-columns-preview
    -g '!**/node_modules/**' -g '!**/dist/**' -g '!**/build/**' -g '!**/coverage/**'
    -g '!*.min.js' -g '!*.map' -g '!*.md' -g '!package-lock.json' -g '!yarn.lock' -g '!pnpm-lock.yaml')
scan() {
  printf '\n### %s\n' "$1"
  "${RG[@]}" -e "$2" .
  local status=$?
  if [ "$status" -eq 1 ]; then echo '(none)'
  elif [ "$status" -ne 0 ]; then echo "SCAN ERROR (rg exit $status) — aborting, inventory is incomplete" >&2; exit "$status"
  fi
}

scan DEPS      "\"(twilio-video|twilio|@twilio/[a-z-]+)\"\s*:|require\(\s*${Q}twilio(-video)?${Q}\s*\)|from\s+${Q}twilio(-video)?${Q}|import\(\s*${Q}twilio-video|Twilio\.Video|sdk\.twilio\.com|media\.twiliocdn\.com|twilio-video(\.min)?\.js"
scan CONNECT   "\b(Video\.)?connect\(\s*[\w.\$\"\x27\x60]*[Tt]oken|\bname\s*:\s*\w*[Rr]oom\w*|\.name\s*=\s*\w*[Rr]oom\w*"
scan SUPPORT   "\bisSupported\b|Logger\.getLogger|\bTwilioError\b"
scan LOCAL     "\b(createLocalTracks|createLocalAudioTrack|createLocalVideoTrack)\s*\(|new\s+(Video\.)?Local(Audio|Video)Track\s*\(|\b(un)?publishTracks?\s*\(|\blocalParticipant\b|\.(audioTracks|videoTracks|dataTracks)\b|\.mediaStreamTrack\b|\.(enable|disable|restart)\s*\(|\bisEnabled\b|[Tt]rack\w*\.stop\s*\("
scan REMOTE    "\.participants\b|\.tracks\.forEach|\.(on|once|off|addListener|removeListener)\(\s*${Q}(participantConnected|participantDisconnected|participantReconnecting|participantReconnected|trackSubscribed|trackUnsubscribed|trackPublished|trackUnpublished|trackSubscriptionFailed|trackEnabled|trackDisabled|trackStarted|trackStopped|trackDimensionsChanged|subscribed|unsubscribed|started|stopped|enabled|disabled)${Q}"
scan RENDER    "\.(attach|detach)\s*\("
scan LIFECYCLE "\b\w*[Rr]oom\w*\.disconnect\s*\(|\.(on|once)\(\s*${Q}(disconnected|reconnecting|reconnected)${Q}"
scan GAP       "LocalDataTrack|[Dd]ataTrack\w*\.send|\.on\(\s*${Q}(message|trackMessage)${Q}|networkQuality\w*|dominantSpeaker\w*|bandwidthProfile|clientTrackSwitchOffControl|contentPreferencesMode|maxSubscriptionBitrate|renderDimensions|trackSwitchOffMode|\.setPriority\s*\(|\.switch(On|Off)\s*\(|\bisSwitchedOff\b|setContentPreferences|renderHint|preferred(Audio|Video)Codecs|maxAudioBitrate|maxVideoBitrate|addProcessor|removeProcessor|VideoProcessor|noiseCancellation|automaticSubscription|\.getStats\s*\(|\b\w+\._signaling\b|recordingRules|\bcompositions?\b|statusCallback|\.video\.(v1\.)?(rooms|recordings|compositions|compositionHooks)"
scan TOKEN     "\bAccessToken\b|\bVideoGrant\b|\btoJwt\s*\(|\bTWILIO_[A-Z_]+\b|new\s+Twilio\s*\(|require\(\s*${Q}twilio${Q}\s*\)\s*\("
scan DOMAINS   "twilio\.com|twiliocdn\.com|twil\.io|[Cc]ontent-[Ss]ecurity-[Pp]olicy|connect-src|media-src"

printf '\n### FILES (import or load Twilio)\n'
"${RG[@]}" -l -e "require\(\s*${Q}twilio(-video)?${Q}\s*\)|from\s+${Q}twilio(-video)?${Q}|Twilio\.Video|sdk\.twilio\.com" . | sort
status=${PIPESTATUS[0]}
if [ "$status" -eq 1 ]; then echo '(none)'
elif [ "$status" -ne 0 ]; then echo "SCAN ERROR (rg exit $status) — aborting, inventory is incomplete" >&2; exit "$status"
fi
SCAN
```

How to read the output:

- Each `### GROUP` lists `path:line:code`. A line can appear in more than one group. If a line appears in `GAP`, classify it as a gap regardless of its other groups.
- `FILES` is the list of entry points. Read each file once before classifying its hits.
- Expect a few false positives (for example `.enable(` on unrelated objects). Mark them as `n/a` in the report rather than dropping them silently.
- The scanner finds indirect usage too, such as helper functions that receive a Twilio track and read `.mediaStreamTrack` or listen for `'started'`. Port those with their callers.
- Native apps (`.swift`, `.kt`, `.java`) or Twilio server SDKs in other languages are out of scope: list them under "Out of scope" in the report.

## Step 2 — Classify

Read `reference/concepts.md` for the Concepts, API, Events, and Gaps mapping tables. Map every scanner hit against those tables.

How to handle a gap during the port: remove the Twilio-only option or call, add `// MIGRATION-GAP(Gn): <feature> not ported — see migration report`, and keep the surrounding feature working without it (for example, show the local participant on the main stage when there is no dominant speaker). Do not implement the "nearest concept".

## Step 3 — Report

Write the report to a file the user names (default `MIGRATION-REPORT.md` at the repo root, only after asking), or present it inline. Use this template:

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
- Current: <file:line, env vars by name>
- Replacement: Vonage token endpoint (Application ID + private key path from env)
- Room name → sessionId storage: <in-memory for dev | DB/cache for prod>

## Out of scope
- <native apps, other server SDKs, REST automation>

## Risks
- <behavior differences, UI changes, browser support, CSP/firewall, credentials>

## Next steps
1. Approve this report (including the gap decisions).
2. Port (client, token server), verify, onboarding checklist.
```

Present the report and stop. Do not edit code before approval.

## Step 4 — Porting steps

Follow these in order. Keep each change small and match the existing code style.

1. Dependencies. Remove `twilio-video` (and `twilio` if it is only used for Video tokens). Add `@vonage/client-sdk-video@2.35.3` (client) and `@vonage/video@1.31.1` (server) with exact versions. For CDN apps, replace the Twilio `<script>` with `https://video.standard.vonage.com/v2/js/opentok.min.js` and use the global `OT`.
2. Token endpoint. Replace `AccessToken`/`VideoGrant` with the example below. Change the client fetch to send the room name and read the JSON response.
3. Support check and logging. Replace `isSupported` and `Logger`.
4. Session and connect. Replace `connect(token, options)` with `OT.initSession` and `session.connect`. Wrap the callback in a Promise if the caller uses `await`.
5. Publisher. Replace local track creation with `OT.initPublisher`, mapping device IDs, resolution, and frame rate. Publish after connect.
6. Subscribers. Replace participant and track subscription handling with `streamCreated` / `streamDestroyed` and `connectionCreated` / `connectionDestroyed`.
7. Rendering. Replace `attach`/`detach` with the rendering pattern above.
8. Local media controls. Replace `enable`/`disable`/`stop`/`publishTrack`/`unpublishTrack`.
9. Disconnect and cleanup. Replace `room.disconnect()` and the `disconnected` handler.
10. Gaps. Apply the gap handling rule for every `Gn` in the report.
11. Remove remaining Twilio-only strings that affect behavior (env var names, error handling). Leave branding and docs to the user, and list them in the report.

Pitfalls found when porting real apps:

- Older bundlers can fail to parse the prebuilt SDK (for example browserify 17 fails on `??=` in `dist/js/opentok.js`). The SDK is a self-contained UMD bundle, so skip parsing it: `browserify --noparse=node_modules/@vonage/client-sdk-video/dist/js/opentok.js ...`. With webpack, add it to `module.noParse` or exclude it from transpilation. Another option is to load it from the CDN as global `OT`.
- `audioSource: null` or `videoSource: null` disables that source. Pass `undefined` to use the default device.
- A `connectionId` can start with a digit, which is not a valid CSS id selector. Prefix it (for example `p-${connectionId}`) before using it as a DOM id.
- If `session.publish` fails after `session.connect` succeeded, destroy the publisher and call `session.disconnect()` before showing the error.
- Twilio Rooms auto-create on connect; the token endpoint must create or look up the session for the room name before issuing the token.
- With `insertDefaultUI: false`, do not pass a target element to `OT.initPublisher` or `session.subscribe`. Pass `undefined`.

Client connect skeleton:

```js
const OT = require('@vonage/client-sdk-video');

async function joinRoom(roomName) {
  // identity is derived server-side from the authenticated session; do not send it from the client.
  const res = await fetch(`/token?roomName=${encodeURIComponent(roomName)}`, { credentials: 'include' });
  if (!res.ok) throw new Error(`Token request failed: ${res.status}`);
  const { applicationId, sessionId, token, identity } = await res.json();

  const session = OT.initSession(applicationId, sessionId);
  session.on('streamCreated', ({ stream }) => {
    const subscriber = session.subscribe(stream, undefined, { insertDefaultUI: false });
    subscriber.on('videoElementCreated', ({ element }) => {
      document.getElementById('remote').appendChild(element);
    });
  });

  await new Promise((resolve, reject) => session.connect(token, err => (err ? reject(err) : resolve())));

  const publisher = OT.initPublisher(undefined, { insertDefaultUI: false, name: identity });
  publisher.on('videoElementCreated', ({ element }) => {
    document.getElementById('local').appendChild(element);
  });
  try {
    await new Promise((resolve, reject) => session.publish(publisher, err => (err ? reject(err) : resolve())));
  } catch (err) {
    publisher.destroy();
    session.disconnect();
    throw err;
  }
  return { session, publisher };
}
```

Token endpoint (Node, Express). It replaces `AccessToken` + `VideoGrant`. Gate it behind the app's own authentication/authorization middleware (for example a session or JWT check that resolves the caller's own user id and the rooms they are allowed to join) — do not trust client-supplied `identity` or `roomName` alone:

```js
// Env (names only, never commit values):
//   VONAGE_APPLICATION_ID  - Application ID from the Vonage Dashboard
//   VONAGE_PRIVATE_KEY     - path to the downloaded private.key file (or its contents)
const { Video } = require('@vonage/video');

const video = new Video({
  applicationId: process.env.VONAGE_APPLICATION_ID,
  privateKey: process.env.VONAGE_PRIVATE_KEY,
});

// Twilio creates rooms by name on first connect; Vonage needs a sessionId per room.
// In-memory map is for development only — use a shared store (DB/cache) in production.
const sessions = new Map();

async function sessionIdFor(roomName) {
  if (!sessions.has(roomName)) {
    sessions.set(roomName, video.createSession({}).then(s => s.sessionId)); // routed by default
  }
  return sessions.get(roomName);
}

// requireAuth is the app's existing auth middleware; it must populate req.user
// and reject the request (401/403) before this handler runs.
app.get('/token', requireAuth, async (req, res) => {
  const { roomName } = req.query;
  if (!roomName) return res.status(400).json({ error: 'roomName is required' });
  // Derive identity from the authenticated principal, never from client input.
  const identity = req.user.id;
  if (!(await userMayJoinRoom(req.user, String(roomName)))) {
    return res.status(403).json({ error: 'Not authorized for this room' });
  }
  try {
    const sessionId = await sessionIdFor(String(roomName));
    const token = video.generateClientToken(sessionId, {
      role: 'publisher',
      data: String(identity).slice(0, 1000), // visible to other participants; no personal data
      expireTime: Math.floor(Date.now() / 1000) + 4 * 60 * 60, // absolute epoch seconds, max 24 h
    });
    res.json({ applicationId: process.env.VONAGE_APPLICATION_ID, sessionId, token, identity });
  } catch (err) {
    sessions.delete(String(roomName));
    res.status(500).json({ error: 'Could not create session or token' });
  }
});
```

`requireAuth` and `userMayJoinRoom` are placeholders for the app's existing authentication and room-authorization logic — wire them to what the app already uses (session cookie, JWT, OAuth, etc.). Never issue a token to an unauthenticated caller or let the caller choose its own identity.

## Step 5 — Verify

1. Install with the project's package manager and run its build (and tests and lint if present). Fix errors before continuing.
2. Re-run the scanner. `DEPS` and `FILES` must show no `twilio-video` imports. Remaining hits must be `MIGRATION-GAP` comments, branding, docs, or out-of-scope items listed in the report. Ported Vonage code that keeps Twilio-style names (`localParticipant`, `isSupported`, `session.connect(token, ...)`) still matches; confirm each one is Vonage code.
3. Start the app. If Vonage credentials are available (set as env vars by the user), open two browser tabs in the same room and confirm both see and hear each other. If credentials are not available, say the live call is unverified.

## Step 6 — Onboarding checklist

Give this checklist to the user and track it in the report:

```markdown
## Vonage Video onboarding
- [ ] Vonage account created (https://developer.vonage.com) and billing/plan confirmed
- [ ] Application created in the Vonage Dashboard → Applications, Video capability enabled
- [ ] Public/private key generated; private key stored in a secret manager (never in the repo)
- [ ] VONAGE_APPLICATION_ID and VONAGE_PRIVATE_KEY configured per environment (dev/staging/prod)
- [ ] Session strategy decided: room name → sessionId storage, routed vs relayed media mode, location
- [ ] Token policy decided: role per user type, TTL (max 24 h), refresh before reconnects, `/token` behind app auth
- [ ] Callbacks/webhooks configured on the application if the app used Twilio status callbacks (G9)
- [ ] Recording: archive mode and storage configured if the app used Twilio recordings/compositions (G9)
- [ ] CSP and firewall updated: allow the Vonage Video SDK script origin and media/signaling traffic (see Vonage "network connectivity requirements"); remove Twilio origins after cutover
- [ ] Gap decisions (G1–G13) recorded with owners
- [ ] Pre-call/network test run from customer networks
- [ ] Staged cutover: feature flag or percentage rollout, monitoring, rollback plan
- [ ] Twilio decommission: remove Twilio credentials, API keys, webhooks, and dependencies after cutover
```

## References

- Vonage Video getting started: https://developer.vonage.com/en/video/getting-started
- Vonage Video Web SDK reference: https://vonage.github.io/video-docs/video-js-reference/latest/
- Vonage Web SDK overview and install: https://developer.vonage.com/en/video/client-sdks/web/overview
- Vonage token creation: https://developer.vonage.com/en/video/guides/create-token
- Vonage Node server SDK (`@vonage/video`): https://github.com/Vonage/vonage-node-sdk
- Vonage network connectivity requirements: https://api.support.vonage.com/hc/en-us/articles/11117874324508
- Twilio Video JS API docs: https://sdk.twilio.com/js/video/latest/docs
- Vonage blog, Twilio → Vonage migration guides: https://developer.vonage.com/en/blog/migration-from-twilio-to-vonage-video-guides-for-web-ios-android
