# Platform migration skills

Skills that help move an existing application from another provider to Vonage, starting with
Twilio Video, or from OpenTok credentials to Vonage Video credentials (`opentok-to-vonage-video-api-web`). Name them `<provider>-to-vonage-<product>`, e.g. `twilio-to-vonage-video-api`, with
platform-specific skills as `twilio-to-vonage-video-api-<platform>`.

Platform migration skills assume the matching base skill (e.g. `vonage-video-api`) and cover only what differs:
concept mapping tables, behavioural differences, and the mistakes made when porting.

## Workflow

Every platform migration skill follows the same phases:

1. **Detect**: find the provider's dependencies, imports, call sites and server-side token code.
2. **Analyze**: classify each hit against the skill's mapping.
3. **Plan**: write a migration plan from the skill's plan template.
4. **Approval**: stop until the user approves the plan. Nothing changes before this.
5. **Apply**: check the plan is still approved and current, then port the code in plan order, one recipe at a time.
6. **Report**: verify, then write a report from the skill's report template.

### Approval gate

The gate lives in the skill's instructions and the plan file, not in any client feature, so it works with
every agent:

- `SKILL.md` opens with a hard rule: phases 1–4 are read-only. No file edits except the plan file, no
  package installs (they change the lockfile), no git writes.
- The agent stops after presenting the plan. Only the user's message in chat approves it.
- The plan carries `Status: DRAFT | APPROVED`, an answer for every open decision, and the scanner's HEAD
  and file fingerprint. Before Apply, the agent re-reads the plan and checks all three. If the
  fingerprint changed, it re-analyzes and asks for approval again.
- Claude Code users can run phases 1–4 in plan mode as an extra guard. Skills must not depend on it.

### Plan template sections

Summary and scope, Dependencies (removals and exact versions to add), Vonage settings (session migration, SDK minimum, Application ID per environment, companion libraries), Files to change (file:line, change,
mapping ID, recipe, risk), Order of changes, Token server, Open decisions (options and a default for
each), Risks, Verification plan, Out of scope, Approval.

### Twilio report template sections

The `twilio-to-vonage-video-api-web` report is written at the end of every full run, even if
verification fails. Apply notes the diff base before its first change. The report has a header with that
base and the commands that reproduce the diff, then:

- **Converted**: each plan row the diff completes, decisions applied, other files in the diff, deviations,
  verification results.
- **Remaining work**: everything still to do (skipped rows, failed or unverified checks, out-of-scope
  items, the user's own steps), each with an owner and a size, plus the before-production checklist.
- **Architectural differences**: one row per design difference between the platforms, with where it shows
  in the app or `does not apply`.
- **Unsupported features**: one row per `MIGRATION-GAP(<id>)` comment, plus features ported with different
  semantics.
- **Effort estimate**: the plan's estimate against this run's diff, and the remaining work by size.

The report describes the diff, not the agent's memory of the run, so a reviewer can check it by hand: every
file in the diff is listed, every plan row is either converted or remaining, and the unsupported features
match the `MIGRATION-GAP` comments one to one.

## Layout

```
<skill-name>/
  SKILL.md                     # phases, approval gate, rules
  references/
    mapping.md                 # provider → Vonage table; every row has an ID and a status
    plan-template.md
    report-template.md
    recipe-<name>.md           # one per recipe named in mapping.md
  scripts/                     # read-only detection
  assets/                      # starter code the agent adapts into the app
```

Mapping statuses: `direct` (straight swap), `recipe` (follow `recipe-<name>.md`), `decide` (the user
chooses in the plan), `none` (no Vonage equivalent; removed with a `MIGRATION-GAP(<id>)` comment).

Row IDs are short names like `connect` or `dominant-speaker`. Plans, reports, recipes, code
comments and `evals/` all refer to rows by ID, so never rename or reuse one.

## Recipe format

Each `recipe-<name>.md` uses these sections:

```markdown
# Recipe: <name>

Mapping IDs: <ids from mapping.md whose Recipe column names this recipe>
Depends on: <recipes that must be applied first, or "none">
Source: <the sample app files the Before code comes from, with the pinned commit>

## Detection
| ID | Scanner matches | Also find by reading |
|---|---|---|
<one row per mapping ID: what detect.mjs flags, and the related code it cannot see>

## Before (Twilio)
<minimal real-world code, as found in sample apps>

## After (Vonage)
<the same feature ported, in the same style>

## What behaves differently
<lifecycle, event order, defaults, limits>

## Pitfalls
<mistakes made when porting this>

## Check it works
<what to do in the app to confirm it>
```

Keep Before and After close to the source app, trimmed to the lines the recipe changes. Every Vonage
call in After must exist in the SDK version named in the skill's "Last verified" line.
