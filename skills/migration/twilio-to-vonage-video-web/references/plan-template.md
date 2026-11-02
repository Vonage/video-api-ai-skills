# Migration plan template

Fill this in during the Plan phase. Every Twilio hit from the scan appears in exactly one of Changes, Open decisions, Not ported, Out of scope, or n/a. Use the IDs and statuses from `mapping.md`. Leave a section in with `None` rather than deleting it.

```markdown
# Twilio Video → Vonage Video migration plan

Status: DRAFT
Repo: <path, apps in scope>
Scanned at: <git HEAD sha, or "not a git repo" plus the scan date>

## Summary
- Files importing Twilio: <n>  |  Hits: <n> (direct <n>, recipe <n>, decide <n>, none <n>, unmapped <n>, out of scope <n>, n/a <n>)
- Effort estimate: <S/M/L> — <one-line reason>
- Recommendation: <port now | port after decisions | do not port yet>

## Dependencies
| Action | Package | Version |
|---|---|---|
| remove | twilio-video | <in use> |
| add | @vonage/client-sdk-video | <exact version from npm view> |

## Changes
In the order they will be applied.

| # | file:line | Twilio usage | ID | Status | Recipe | Change | Risk |
|---|---|---|---|---|---|---|---|

## Open decisions
One row per `decide` and unmapped hit. The default is always "don't port". The plan cannot be approved while an answer is empty.

| # | ID | file:line | Question | Option A: port to | Option B (default) | Answer |
|---|---|---|---|---|---|---|
| D1 | dominant-speaker | src/room.js:<line> | Keep the active-speaker highlight? | App-computed speaker from `audioLevelUpdated` | Don't port; show the local participant on the main stage | |

## Token server
- Current: <file:line, env vars by name, auth in place?>
- Replacement: Vonage token endpoint behind the app's auth
- Room name → sessionId storage: <in-memory for dev | DB/cache for prod>

## Not ported
| ID | file:line | Feature | Behavior after the port |
|---|---|---|---|

## Out of scope
- <native apps, server SDKs in other languages>

## n/a
- <file:line — false positive, why>

## Risks
- <behavior differences, UI changes, browser support, CSP/firewall, credentials>

## Verification
- Build / test / lint commands: <from the project>
- Re-scan expectation: no Twilio imports left; remaining hits listed in advance
- Two-browser call: <possible with Vonage credentials | will be reported as unverified>

## Approval
Approved by the user in chat on: <date>
```

When the user approves, set `Status: APPROVED`, fill in the Answer column with their choices, and fill in the Approval line. Change nothing else.
