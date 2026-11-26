# Migration report template

Fill this in during the Report phase, after Apply and verification. Every row of the plan's Files to change table
and every Open decision appears here with its result.

```markdown
# OpenTok → Vonage Video migration report

Plan: <path to MIGRATION-PLAN.md>, approved on <date>
Plan check before Apply: <fingerprint matched | plan updated and re-approved on <date>>
Installed: <package@exact-version, ...>

## Changes made
| Plan row # | file | ID | Result | Notes |
|---|---|---|---|---|

Result is one of `done`, `done differently` (explain under Deviations), or `skipped` (explain why).

## Decisions applied
| Decision | ID | Answer | Where |
|---|---|---|---|

## Deviations from the plan
- <or "None">

## Verification
- Build / test / lint: <command — pass | fail, with the error>
- Re-scan: <remaining hits, each with its reason>
- Two-browser call on the new application: <verified | unverified — reason>
- REST features exercised: <list, or unverified>

## Before production
- [ ] Each environment has its own Vonage Video Application, and its Application ID and private key are in the secret store
- [ ] Callback URLs are configured on each application, with signatures verified if turned on
- [ ] Cutover switch tested both ways (to Vonage Video and back to OpenTok)
- [ ] `vonage-video-api-go-live` audit run against the production application
- [ ] OpenTok credentials kept until rollback is no longer needed and stored archives are copied
```
