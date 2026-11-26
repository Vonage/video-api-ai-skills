# Readiness report template

Fill in every section. Every check in `checklist.md` appears in the Checks table with a result, even when
the result is `n/a`.

```markdown
# Vonage Video go-live readiness

App: <name / path>          Platforms: <web, iOS, ...>          Launch: <date or "not set">
Video platform: <Vonage Video (Application ID) | OpenTok (API key) | mixed: see A6>
Audited: <date>             Git HEAD: <sha or "not a git repo">   Scanner: <audit-web.mjs version or "manual">

## Verdict: <GO | GO WITH RISKS | NO-GO>

<two or three sentences: the reason for the verdict, and what has to change to move it up>

## Must fix before launch
| # | Check | Finding | Fix | Owner |
|---|---|---|---|---|
| 1 | A1 | Ships 2.33.1; iOS Safari is a target and 2.33.1 predates the reconnection loop fix | Upgrade to 2.36.x and re-run E | <name> |

## Risks accepted for launch
| # | Check | Risk | Trigger to watch | Owner |
|---|---|---|---|---|

## Needs confirmation
| # | Check | Question | Who confirms | How |
|---|---|---|---|---|
| 1 | C3 | Do staging and production Application IDs apply AMR the same way? | Vonage support | Support request (below) |

## Checks
| ID | Result | Evidence |
|---|---|---|
| A1 | pass / risk / fail / confirm / n/a | <file:line, version, test run, or answer> |
| ... | | |

## Versions
| Package or file | Declared | Locked / loaded | Recommended |
|---|---|---|---|
| @vonage/client-sdk-video | ^2.35.0 | 2.35.1 | 2.36.x (minimum 2.35.3) |

## Environments
| Environment | Application ID (or OpenTok API key) variable | Tested on it? | Parity confirmed? |
|---|---|---|---|
| staging | VONAGE_APPLICATION_ID (staging config) | yes | — |
| production | VONAGE_APPLICATION_ID (prod config) | no | pending support request |

## Test matrix
| Browser / device | 1:1 | 3+ | Network drop 10 s | Network loss | Rotation | Long call | Run by / date |
|---|---|---|---|---|---|---|---|

## Rollout and rollback
- Steps: <1% → 10% → 50% → 100%, with hold times>
- Rollback switch: <flag / config>, tested on <date>
- Stop criteria: <thresholds, per browser>

## Support request
<the filled-in support-request-template.md message, if C3 is confirm>
```
