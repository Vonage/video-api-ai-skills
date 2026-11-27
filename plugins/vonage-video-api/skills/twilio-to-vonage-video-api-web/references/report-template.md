# Migration report template

Fill this in during the Report phase, after Apply and verification. Every row of the plan's Files to change table and every Open decision appears here with its result.

```markdown
# Twilio Video → Vonage Video migration report

Plan: <path to MIGRATION-PLAN.md>, approved on <date>
Plan check before Apply: <fingerprint matched | only HEAD changed, now <sha> | plan updated and re-approved on <date>>
Installed: <package@exact-version, ...>

## Changes made
| Plan row # | file | ID | Result | Notes |
|---|---|---|---|---|
| 1 | src/joinroom.js | connect | done | |

Result is one of `done`, `done differently` (explain in Notes and under Deviations), or `skipped` (explain why).

## Decisions applied
| Decision | ID | Answer | Where |
|---|---|---|---|
| D1 | dominant-speaker | don't port | `MIGRATION-GAP(dominant-speaker)` in src/room.js |

## Deviations from the plan
- <anything done differently from the approved plan, and why. "None" if nothing.>

## Verification
- Build / test / lint: <command — pass | fail, with the error>
- Re-scan: <remaining hits, each with its reason: MIGRATION-GAP comment, branding, docs, out of scope, or a Vonage call that kept a Twilio-style name>
- Two-browser call: <verified | unverified — reason>

## Left for the user
- <branding, docs, env var renames in deploy config, Twilio decommissioning>

## Vonage onboarding
- [ ] Vonage account (https://developer.vonage.com) and billing/plan confirmed
- [ ] Application with Video capability; private key in a secret manager, never in the repo
- [ ] VONAGE_APPLICATION_ID and VONAGE_PRIVATE_KEY set per environment
- [ ] Session strategy: room name → sessionId store, routed vs relayed, location
- [ ] Token policy: role per user type, TTL (max 24 h), refresh before reconnects, `/token` behind app auth
- [ ] `rest-api` replacements if used: application callbacks for status callbacks, archiving for recordings/compositions
- [ ] CSP and firewall allow the Vonage Video API SDK origin and media/signaling traffic; Twilio origins removed after cutover
- [ ] Remaining `MIGRATION-GAP` items have owners
- [ ] Pre-call network test run from customer networks (`@vonage/video-client-network-test` 5.x)
- [ ] Session migration enabled on every client
- [ ] Test calls run on the production Application ID, not only staging, in 1:1 and 3+ participant calls on every target browser
- [ ] Vonage support confirmed staging and production Application IDs have the same media routing and add-on configuration
- [ ] `vonage-video-api-go-live` audit run, verdict: <GO / GO WITH RISKS / NO-GO>
- [ ] Staged cutover with monitoring and a rollback plan
- [ ] Twilio credentials, API keys, webhooks, and dependencies removed after cutover
```
