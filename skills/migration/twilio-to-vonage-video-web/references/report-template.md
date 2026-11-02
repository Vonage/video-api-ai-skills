# Migration report template

Fill this in during the Report phase, after Apply and verification. Every row of the plan's Changes and Open decisions tables appears here with its result.

```markdown
# Twilio Video → Vonage Video migration report

Plan: <path to MIGRATION-PLAN.md>, approved on <date>
Installed: <package@exact-version, ...>

## Changes made
| Plan # | file | ID | Result | Notes |
|---|---|---|---|---|
| 1 | src/joinroom.js | connect | done | |

Result is one of `done`, `done differently` (explain in Notes and under Deviations), or `skipped` (explain why).

## Decisions applied
| Plan # | ID | Answer | Where |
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
- [ ] CSP and firewall allow the Vonage SDK origin and media/signaling traffic; Twilio origins removed after cutover
- [ ] Remaining `MIGRATION-GAP` items have owners
- [ ] Pre-call network test run from customer networks
- [ ] Staged cutover with monitoring and a rollback plan
- [ ] Twilio credentials, API keys, webhooks, and dependencies removed after cutover
```
