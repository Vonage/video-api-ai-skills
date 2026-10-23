---
name: twilio-video-js-migration
description: Migrate a web app from Twilio Programmable Video (twilio-video.js) to the Vonage Video API (@vonage/client-sdk-video) — scan the repo for Twilio usage, write a migration report with API mapping and flagged feature gaps, then port the client and token endpoint after approval.
compatibility: opencode
version: "1.0.0"
metadata:
  audience: developers
  workflow: twilio-video-js-migration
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
- Twilio REST calls inside the in-scope app (Rooms, Recordings, Compositions, status callbacks) are a gap (G9), not out of scope.
- Target Vonage Video with Application ID + private key auth, not legacy OpenTok API key/secret projects.

Gaps are Twilio features with no direct Vonage equivalent. Each has a stable ID, G1–G13 (for example G9 = Twilio REST: Rooms, Recordings, Compositions, status callbacks), defined in the Gaps table of `references/concepts.md`. Reports, code comments, and the onboarding checklist refer to gaps by that ID.

Prerequisites: `rg` (ripgrep); for the token endpoint, the Node.js version required by `@vonage/video` (`npm view @vonage/video engines`, 22+ as of 1.31.1); a Vonage Application with the Video capability. The agent needs only the Application ID and the private key path, never the key contents.

Last verified with `twilio-video@2.36.1`, `@vonage/client-sdk-video@2.35.3`, `@vonage/video@1.31.1`. Update this line and `references/concepts.md` together when re-verifying.

## Files

- `scripts/scan.sh`: read-only Twilio usage scanner (step 1).
- `references/concepts.md`: concept, API, event, and gap mapping used to classify and port.
- `assets/client.js`, `assets/token-endpoint.js`: Vonage client and token endpoint templates (step 3).

## Rules

- Stay read-only until the user approves the report.
- Never port a gap. Remove the Twilio-only call or option, leave `// MIGRATION-GAP(<ID>): <feature> not ported — see migration report`, and keep the surrounding feature working without it (for example, show the local participant on the main stage when there is no dominant speaker). Do not implement the "nearest concept".
- A Twilio API missing from `references/concepts.md` (for example, one added after the verified `twilio-video` version) is unmapped. Look it up in the Vonage Web SDK reference. List it in the report's Gaps table with ID `U1`, `U2`, … and, if Vonage documents an equivalent, the proposed replacement with its doc link. Treat it as a gap unless the user approves that mapping. Never invent a Vonage API.
- Never read, print, or commit `.env` files, private keys, or tokens. Refer to them by variable name or path.
- Never touch Twilio accounts or REST resources. Decommissioning Twilio is the user's step.
- Pin exact versions. At port time, resolve the latest release with `npm view <pkg> version` and install that exact version (`npm install --save-exact`). If its major version is newer than the verified one, check the SDK release notes against the APIs used before porting. Record the installed versions in the report.
- Keep the app's code style, framework, bundler, and file layout. Change the smallest surface that removes Twilio.

## Workflow

1. Scan the repo and classify every hit with `references/concepts.md`.
2. Write the report, present it, and stop.
3. Continue only after the user approves the report, including the gap decisions.
4. Port, following the steps in order.
5. Verify: build, re-scan, two-browser test.
6. Hand over the onboarding checklist.

## 1. Scan and classify

Run the bundled scanner against the repo root (`<skill-dir>` is this skill's directory). It is read-only, respects `.gitignore`, skips Markdown, lockfiles, and build output, and exits nonzero (never `(none)`) if `rg` fails.

```bash
bash <skill-dir>/scripts/scan.sh <target-repo>
```

Reading the output:

- Each `### GROUP` lists `path:line:code`. A line can appear in several groups; if it appears in `GAP`, it is a gap.
- `FILES` lists the entry points. Read each one once before classifying its hits, and list any Twilio API call no group caught as unmapped (see Rules).
- Mark false positives (for example `.enable(` on unrelated objects) as `n/a` in the report instead of dropping them.
- Port indirect usage (helpers that take a Twilio track and read `.mediaStreamTrack` or listen for `'started'`) together with its callers.

## 2. Report

Write the report to a file the user names (default `MIGRATION-REPORT.md` at the repo root, only after asking), or present it inline:

```markdown
# Twilio Video → Vonage Video migration report

## Summary
- Repo / scope: <path, apps in scope>
- Files importing Twilio: <n>  |  Hits: <n> (mapped <n>, gaps <n>, unmapped <n>, n/a <n>, out of scope <n>)
- Effort estimate: <S/M/L> — <one-line reason>
- Recommendation: <port now | port after gap decisions | do not port yet>
- Versions: <twilio-video in use> → <Vonage packages to install>

## Inventory and mapping
| # | file:line | Twilio usage | Vonage replacement | Notes |
|---|---|---|---|---|

## Gaps (not ported — decision needed)
| ID (Gn or Un) | file:line | Feature | Current behavior | Behavior after port | Nearest Vonage concept (doc link for Un) |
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

1. Dependencies: remove `twilio-video` (and `twilio` if it only issues Video tokens), add the Vonage packages pinned as described in Rules. CDN apps: replace the Twilio `<script>` with `https://video.standard.vonage.com/v2/js/opentok.min.js` and use the global `OT`.
2. Token endpoint: replace `AccessToken`/`VideoGrant` with `assets/token-endpoint.js`. The client sends the room name and reads `{ applicationId, sessionId, token, identity }`.
3. `isSupported` and `Logger`.
4. `connect(token, options)` → `OT.initSession` + `session.connect` (wrap in a Promise if the caller awaits).
5. Local track creation → `OT.initPublisher` with mapped device IDs, resolution, and frame rate. Publish after connect.
6. Participants and track subscriptions → `connectionCreated`/`connectionDestroyed` and `streamCreated`/`streamDestroyed`.
7. `attach`/`detach` → the rendering pattern in `references/concepts.md`.
8. `enable`/`disable`/`stop`/`publishTrack`/`unpublishTrack` → publisher controls.
9. `room.disconnect()` and the `disconnected` handler.
10. Apply the gap rule to every `Gn` and unapproved `Un` in the report.
11. Remove remaining Twilio strings that affect behavior (env var names, error handling). List branding and docs in the report for the user.

Pitfalls:

- Older bundlers may fail to parse the prebuilt SDK (browserify 17 fails on `??=`). It is a self-contained UMD bundle, so skip parsing: `browserify --noparse=node_modules/@vonage/client-sdk-video/dist/js/opentok.js`, webpack `module.noParse`, or load it from the CDN.
- `audioSource: null` / `videoSource: null` disables the source; `undefined` uses the default device.
- A `connectionId` can start with a digit. Prefix it (for example `p-${connectionId}`) before using it as a DOM id.

Templates: start from `assets/client.js` (join, subscribe, publish with cleanup on failure) and `assets/token-endpoint.js` (token endpoint behind the app's auth; identity from the authenticated user, never the client). Adapt them to the app instead of copying them verbatim.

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
- [ ] Gap decisions (Gn and Un from the report) recorded with owners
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
