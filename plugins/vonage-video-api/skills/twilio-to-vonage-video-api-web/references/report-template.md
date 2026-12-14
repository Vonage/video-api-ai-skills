# Migration report template

Fill this in at the end of every full run, after Apply and verification, even if verification failed.

The report describes the diff, not the agent's memory of the run. A reviewer checks it by running the commands on the `Diff checked with` line, so it must pass these checks before it is presented:

- Every file the diff touches appears under Converted or Other changes in the diff. No row names a file, or a change, the diff does not contain.
- Every row of the plan's Files to change table appears once: under Converted (`done`, `done differently`) or under Remaining work (`skipped`).
- Every Open decision appears under Decisions applied.
- Unsupported features matches the `MIGRATION-GAP(` search one to one: same IDs, same files and lines.

Keep every section, and write `None` in a section that has nothing in it.

```markdown
# Twilio Video → Vonage Video migration report

Written: <date>
Plan: <path to MIGRATION-PLAN.md>, approved on <date>
Plan check before Apply: <fingerprint matched | only HEAD changed, now <sha> | plan updated and re-approved on <date>>
Diff base: <`git rev-parse HEAD` noted before Apply's first change> (<working tree clean | already had uncommitted changes in: <files>, so the diff includes them> | not a git repo, so this report cannot be checked against a diff)
Diff checked with: `git diff --numstat <base>`, `git ls-files --others --exclude-standard`, `git grep -n --untracked "MIGRATION-GAP(" -- . ':!<plan file>' ':!<report file>'`
Diff totals: <n> files changed (<n> new), +<n> / -<n> lines, of which lockfiles +<n> / -<n>
Installed: <package@exact-version, ...>

## Converted
What this run changed, by plan row. One row per plan row (or per file, when a plan row spans files).

| Plan row # | file | ID | Result | What changed in the diff | Notes |
|---|---|---|---|---|---|
| 1 | src/joinroom.js | connect | done | `Video.connect(token, …)` → `OT.initSession` + `session.connect`, wrapped in a Promise | |

Result is `done` or `done differently` (explain in Notes and under Deviations). Skipped rows go under Remaining work.

### Decisions applied
| Decision | ID | Answer | Where |
|---|---|---|---|
| D1 | dominant-speaker | don't port | `MIGRATION-GAP(dominant-speaker)` in src/room.js |

### Other changes in the diff
Files the diff touches that are not a plan row: lockfiles, env templates, `.gitignore`, CI and deploy config, README setup steps, the plan and this report.

| file | Why |
|---|---|
| package-lock.json | dependency changes from the plan's Dependencies table |

### Deviations from the plan
- <anything done differently from the approved plan, and why; any recipe that did not exist yet, so the port followed `mapping.md` and the Vonage reference>

### Verification
- Build / test / lint: <command — pass | fail, with the error | not run — reason>
- Join smoke test: <test file — pass | fail, with the error | not possible — reason, two-browser call listed as a blocker>
- Re-scan: <remaining hits, each with its reason: docs, license or copyright notice, out of scope, n/a, or a Vonage call that kept a Twilio-style name. Twilio branding is not allowed to remain>
- Token endpoint (`check-token.mjs`): <pass | fail — check | unverified — reason>
- Two-browser call: <verified | unverified — reason>

## Remaining work
Everything the migration still needs, whoever does it. Sources: skipped plan rows, failed or unverified checks, re-scan hits that are not allowed to remain, Out of scope items from the plan, and the user's own steps (branding, docs, env var renames in deploy config, Twilio decommissioning).

| # | Item | Where | Why it remains | Owner | Size |
|---|---|---|---|---|---|
| R1 | Port the iOS app | ios/ | Out of scope in the plan | user | L |

Owner is `agent` (the agent can do it once the user unblocks it) or `user`. Size uses the scale under Effort estimate.

### Before production
- [ ] Vonage account (https://developer.vonage.com) and billing/plan confirmed
- [ ] Application with Video capability; private key in a secret manager, never in the repo
- [ ] VONAGE_APPLICATION_ID and VONAGE_PRIVATE_KEY set per environment
- [ ] Session strategy: room name → sessionId store, routed vs relayed, location
- [ ] Token policy: role per user type, TTL (max 24 h), refresh before reconnects, `/token` behind app auth
- [ ] `rest-api` replacements if used: application callbacks for status callbacks
- [ ] `recording` if ported: archive status callback URL set on each environment's Vonage application; archive storage target configured (without one, files are kept for 72 hours); a real archive seen reaching `available` or `uploaded`; participants told they are recorded
- [ ] `post-call-transcription` if ported: available in the project's region; language set; a real transcript received and matched to the right speakers
- [ ] CSP and firewall allow the Vonage Video API SDK origin and media/signaling traffic; Twilio origins removed after cutover
- [ ] Remaining `MIGRATION-GAP` items have owners
- [ ] Pre-call network test run from customer networks (`@vonage/video-client-network-test` 5.x)
- [ ] Session migration enabled on every client
- [ ] Test calls run on the production Application ID, not only staging, in 1:1 and 3+ participant calls on every target browser
- [ ] Vonage support confirmed staging and production Application IDs have the same media routing and add-on configuration
- [ ] `vonage-video-api-go-live` audit run, verdict: <GO / GO WITH RISKS / NO-GO>
- [ ] Staged cutover with monitoring and a rollback plan
- [ ] Twilio credentials, API keys, webhooks, and dependencies removed after cutover

## Architectural differences
Where the ported app now behaves differently because the platforms are designed differently (`references/architecture.md`). One row per topic. Write `does not apply` in Where when nothing in the app touches the topic, so a reviewer can tell it was checked.

| Topic | Before (Twilio) | Now (Vonage) | Where in the app | What to test |
|---|---|---|---|---|
| Session lifecycle | <for example: room created on first connect by name; one `connect()` joined and published; tracks subscribed automatically> | <server creates the session and maps the room name to it; init, connect, publish; explicit subscribe per stream> | <file:line> | |
| Media routing | | <routed session; AMR moves a 1:1 call to the Media Router when a third participant joins> | | 1:1 and 3+ participant calls |
| Reconnection ownership | <app timers or rejoin loops, if any> | <SDK reconnects; app reflects state from events> | | Drop and restore the network mid-call |
| Diagnostics access | | | | |
| Network and enterprise setups | | | | |
| Companion libraries | | | | |
| Running both providers | | <not used, or the design from the plan> | | |

## Unsupported features
Twilio features the app used that it does not have on Vonage after this run: every `none` row, and every `decide` or unmapped row answered "don't port". Each one has a `MIGRATION-GAP(<id>)` comment in the code.

| ID | Feature | `MIGRATION-GAP` at | What users lose | Nearest Vonage option, if the user wants it later |
|---|---|---|---|---|
| dominant-speaker | Dominant Speaker | src/room.js:120 | The main stage no longer follows the speaker | `recipe-dominant-speaker.md` (`audioLevelUpdated` per subscriber) |

### Ported with different semantics
`decide` rows answered with the Vonage option: the feature exists, but works differently.

| ID | Feature | Where | Difference users or support will notice |
|---|---|---|---|
| network-quality | Network Quality API | src/quality.js | Scores come from publisher and subscriber events, not one per participant |

## Effort estimate
Sizes are for one developer who knows the app. S: under a day, a config change or one call site, no open question. M: one to three days, a feature reworked or a server change with its own testing. L: more than three days, or blocked on someone outside the team (Vonage support, the account owner, another team's app).

- Planned: <S/M/L from the plan> — <its reason>
- This run: <n of n> plan rows done, <diff totals>. <Why it differs from the plan, or "as planned">
- Remaining: <count by size, for example 2 S, 1 M, 1 L>, owner `agent`: <sizes>, owner `user`: <sizes>
- Biggest unknowns: <what could change the estimate, for example an unverified two-browser call or REST features not yet exercised>

A finished port is not a production-ready app: run the `vonage-video-api-go-live` audit before production traffic moves.
```
