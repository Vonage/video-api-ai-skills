# Migration plan template

Fill this in during the Plan phase. Keep every section, and write `None` in a section that has nothing in it.
Every hit from the scan appears in exactly one place: Files to change, Out of scope, or n/a.

```markdown
# OpenTok → Vonage Video migration plan

Status: DRAFT
Written: <date>
Repo: <path>
Scanned at: <`head` from detect.mjs, or "not a git repo">
Fingerprint: <`fingerprint` from detect.mjs>

## Summary and scope
- In scope: <server(s) and client(s) being moved>
- Hits: <n> (direct <n>, decide <n>, none <n>, n/a <n>)
- Effort estimate: <S/M/L> — <one-line reason>

## Dependencies
| Action | Package | Version | Where |
|---|---|---|---|
| add | @vonage/video | <exact version> | <server package.json> |
| keep until cutover ends | opentok | <version in use> | <server package.json> |
| replace | @opentok/client → @vonage/client-sdk-video | <exact version> | <client package.json> |
| replace | opentok-network-test-js → @vonage/video-client-network-test | <exact 5.x version> | <client package.json, if used> |

## Credentials
| Environment | Old variables (names only) | New variables (names only) | Application created? |
|---|---|---|---|
| development | OPENTOK_API_KEY, OPENTOK_API_SECRET | VONAGE_APPLICATION_ID, VONAGE_PRIVATE_KEY | <yes / user to create> |

## Token server
- Current: <file:line of the OpenTok server construction, session creation and token generation; env vars by name; auth in front of it or not>
- Replacement: `@vonage/video` with `applicationId` and `privateKey`, behind the same auth, per the `server-init`, `create-session` and `token` rows
- Cutover: <how each session records which platform created it, per the `cutover` decision>
- New env vars: `VONAGE_APPLICATION_ID`, `VONAGE_PRIVATE_KEY` (path). Values are never written here.

## Files to change
| # | file:line | OpenTok usage | ID | Status | Change | Risk |
|---|---|---|---|---|---|---|
| 1 | server/index.js:3 | `new OpenTok(apiKey, apiSecret)` | server-init | direct | `new Video({ applicationId, privateKey })` behind the cutover switch | low |

## Order of changes
Steps follow Apply in `SKILL.md`. Leave out steps with no rows.

## Vonage settings
| Setting | Value | Why |
|---|---|---|
| Callback URLs per application | <session monitoring, archive status, …> | Replaces `callbacks-api` and the OpenTok project's callbacks |
| Session migration | <on / off> | Default on |
| Client SDK version | <exact> | Against the go-live known issues minimum |

## Open decisions
Standing decisions first, then one per `decide` hit.

| # | ID | Question | Options | Default | Recommended | Answer |
|---|---|---|---|---|---|---|
| D1 | history | Stored session IDs, archives, callback history | Start fresh; ask Vonage support what an account move carries over | Start fresh; keep the OpenTok project until archives are no longer needed | <option, with a reason of a few words> | |
| D2 | cutover | How traffic moves | All at once per environment; server-side switch per session | Per-session switch, default OpenTok, staged rollout | <option, with a reason of a few words> | |

Fill in Default and Recommended for every row, even when they are the same option. Do not tag options with "(default)" or "(recommended)" here. In chat, the table drops the ID, Recommended and Answer columns and writes "(recommended)" after the advised option instead (`SKILL.md`, Approval).

## Risks
- <each `high` row, and anything the Rules flag: changed argument orders, enum values, callback payload fields>

## Verification plan
- Build, tests, lint.
- Re-scan: only the cutover switch's OpenTok branch, n/a and deferred `other-sdk` items remain.
- Two-browser call on a session created by the new application.
- Each ported REST feature exercised once on the new application.

## Out of scope
- <other-sdk items left for later, the account move, archive copying>

## Approval
Answers and approval date are written here when the user approves in chat.
```
