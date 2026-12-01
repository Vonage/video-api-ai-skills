# Migration plan template

Fill this in during the Plan phase. Keep every section, and write `None` in a section that has nothing in it.

Every Twilio hit from the scan appears in exactly one place: Files to change, or Out of scope (which includes the false positives marked `n/a`). Each `decide` and unmapped hit is also listed under Open decisions. Use the IDs and statuses from `mapping.md`.

```markdown
# Twilio Video → Vonage Video migration plan

Status: DRAFT
Written: <date>
Repo: <path>
Scanned at: <`head` from detect.mjs, or "not a git repo">
Fingerprint: <`fingerprint` from detect.mjs>

## Summary and scope
- In scope: <apps or folders in this repo being migrated>
- Files importing Twilio: <n>  |  Hits: <n> (direct <n>, recipe <n>, decide <n>, none <n>, unmapped <n>, out of scope <n>, n/a <n>)
- Effort estimate: <S/M/L> — <one-line reason>
- Recommendation: <port now | port after decisions | do not port yet>

## Dependencies
Versions are exact, resolved with `npm view <pkg> version` when this plan was written. Apply installs these versions, not newer ones.

| Action | Package | Version | Where |
|---|---|---|---|
| remove | twilio-video | <version in use> | package.json |
| remove | twilio | <version in use> | <only if it issues Video tokens and nothing else> |
| add | @vonage/client-sdk-video | <exact version> | package.json |
| add | @vonage/video | <exact version> | <token server package.json> |

## Files to change
One row per hit. Consecutive lines in the same file with the same ID can share a row (`src/room.js:40-52`). `none` rows and `decide` rows whose default is kept are changes too: the Twilio code is removed and a `MIGRATION-GAP(<id>)` comment is left behind.

| # | file:line | Twilio usage | ID | Status | Recipe | Change | Risk |
|---|---|---|---|---|---|---|---|
| 1 | src/joinroom.js:235 | `Video.connect(token, …)` | connect | recipe | connect-disconnect | `OT.initSession` + `session.connect`, wrapped in a Promise | low |
| 2 | src/room.js:120 | `room.on('dominantSpeakerChanged')` | dominant-speaker | decide | — | See D1 | medium |

Risk is `low` (direct swap), `medium` (behavior or UI changes), or `high` (feature lost or reworked). Explain every `high` under Risks.

## Order of changes
Steps follow Apply in `SKILL.md`. Leave out steps with no rows.

1. Dependencies: <rows>
2. Token endpoint: <rows>
3. `is-supported`, `logger`: <rows>
4. Connect: <rows>
5. Local tracks and publishing: <rows>
6. Participants and subscriptions: <rows>
7. Rendering (`attach`): <rows>
8. Publisher controls: <rows>
9. Disconnect: <rows>
10. Open decisions and `none` rows: <rows>
11. Remaining Twilio strings that affect behavior, and Twilio branding changed to Vonage (page title, `manifest.json`, product names and logos in the UI): <rows>

## Vonage settings
Settings with no Twilio equivalent. The scanner cannot find them, so decide them here.

| Setting | Value | Why |
|---|---|---|
| Session migration | on (default) / off | Without it, server rotation disconnects every client and the app must rejoin |
| Client SDK version | <exact version>, at or above the minimum in `vonage-video-api-go-live` known issues | Older versions have known publish, reconnection and AMR issues |
| Application ID per environment | <variable name per environment; never the value> | Production must be tested on its own Application ID; staging results do not carry over |
| Network test | <not used / `@vonage/video-client-network-test` exact 5.x version> | Older major versions behave differently |
| App-level reconnection logic replaced | <file:line → what replaces it, or "none found"> | The SDK owns reconnection; app timers must not compete with it |

## Token server
Ported with `recipe-token-server.md`.
- Current: <file:line, env vars by name, auth in front of it or not, Twilio `ttl`, `VideoGrant` room restriction or not>
- Replacement: Vonage token endpoint from `recipe-token-server.md` (or `assets/token-endpoint.js` when the app has login), behind the app's auth
- Identity: <where the authenticated user comes from; never from the request body> → token `data`
- Role: <`publisher` for everyone (Twilio behavior) | per user type>
- Expiry: <`expireTime` = now + <seconds>, at most 24 h>
- Session options: <`createSession({})` (routed) | mediaMode / archiveMode / location, with the decision that set them>
- Room name → sessionId storage: <shared store named here, with an atomic create-if-missing | see D<n>>. Deploy runs <one instance | several instances: file and setting>. In-memory is local development only (`recipe-token-server.md`, "Where the map lives").
- New env vars: `VONAGE_APPLICATION_ID`, `VONAGE_PRIVATE_KEY` (path, or PEM contents in a secret store). Values are never written here. One Vonage Video Application per environment.
- Config files to update: <env template, `.gitignore` (key file), `engines` / `.nvmrc` / Dockerfile Node.js version, CI, deploy config, README setup steps; file paths>
- `twilio` package: <removed | kept for <non-Video use>>

## Open decisions
One entry per `decide` and unmapped hit, plus any other choice the user has to make (for example sessionId storage). For a mapping row, the default is to not port it, unless the row says **Default: port** in `mapping.md` (`dominant-speaker`). Unmapped hits always default to not porting. The plan cannot be approved while an Answer is empty.

### D1: dominant-speaker (src/room.js:120)
Question: Keep the active-speaker highlight?
- A: Port with `recipe-dominant-speaker.md`. Each client computes the active speaker from `audioLevelUpdated` on each subscriber, so participants can briefly disagree.
- B: Don't port. Remove it, leave `MIGRATION-GAP(dominant-speaker)`, and show the local participant on the main stage.

Default: A (port; `mapping.md` marks `dominant-speaker` **Default: port**)
Recommended: A (port), because the main stage follows the speaker today and users will notice it stop
Answer:

Every decision has the Default and Recommended lines, each with the letter and its meaning, even when they name the same option. Do not tag options with "(default)" or "(recommended)" here; the two lines say it. In chat, present the decisions as the table in `SKILL.md` (Approval), where "(recommended)" goes after the option and the reason stays in this file.

## Risks
- <behavior differences, UI changes, browser support, CSP/firewall, credentials>
- <every `high` row from Files to change>
- <a Vonage major version newer than the one in SKILL.md's "Last verified" line, and what the release notes say>

## Verification plan
- Build / test / lint: <commands from the project>
- Join smoke test: <test file to add and the runner that runs it; the component it renders (the one that switches from pre-join to the call screen)>
- Re-scan: no `importing` files left. Hits allowed to remain: <list them in advance, each with its reason>
- Two-browser call: <possible with Vonage credentials | will be reported as unverified>

## Out of scope
- Not migrated: <native apps, server SDKs in other languages, Twilio REST calls left in place, with file:line>
- n/a (false positives): <file:line — why>

## Approval
- To approve: answer every Open decision and reply in chat that you approve this plan. Editing this file does not approve it.
- Approved in chat on: <date, filled in at approval>
- Open decisions answered: <n of n>
- Before Apply changes anything, the agent re-reads this file, checks `Status: APPROVED` and every Answer, and re-runs detect.mjs. If the fingerprint differs from the one above, the plan goes back to DRAFT for a new approval.
```

When the user approves, set `Status: APPROVED`, fill in each Answer with their choice, and fill in the Approval lines. Change nothing else. If they ask for changes, edit the plan, keep `Status: DRAFT`, and ask again.
