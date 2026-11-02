# Migration skills

Skills that help move an existing application from another provider to Vonage, starting with
Twilio Video. Name them `<provider>-to-vonage-<product>`, e.g. `twilio-to-vonage-video`, with
platform-specific skills as `twilio-to-vonage-video-<platform>`.

Migration skills assume the matching base skill in `skills/sdk/` and cover only what differs:
concept mapping tables, behavioural differences, and the mistakes made when porting.

## Workflow

Every migration skill follows the same phases:

1. **Detect**: find the provider's dependencies, imports, call sites and server-side token code.
2. **Analyze**: classify each hit against the skill's mapping.
3. **Plan**: write a migration plan from the skill's plan template.
4. **Approval**: stop until the user approves the plan. Nothing changes before this.
5. **Apply**: port the code in plan order, one recipe at a time.
6. **Report**: verify, then write a report from the skill's report template.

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

Mapping IDs: <ids from mapping.md this recipe covers>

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
