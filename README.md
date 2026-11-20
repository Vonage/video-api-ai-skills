# video-api-ai-skills

Skills that improve the interaction with Vonage SDK.

Ships as a **Claude Code plugin** (`vonage-video`) and as plain [Agent Skills](https://agentskills.io),
so it also works with Codex, Cursor, GitHub Copilot, Windsurf, Kiro, and any other tool that reads
them.

## Install

Two ways, pick one:

- **Claude Code plugin** (recommended for Claude Code): updates, one-command team setup.
- **`npx skills`** (any agent, including Claude Code): copies skills into your project.

### Claude Code plugin

```
/plugin marketplace add Vonage/video-api-ai-skills
/plugin install vonage-video@vonage
```

Skills are namespaced, e.g. `/vonage-video:vonage-video-screenshare`, and Claude also uses them
on its own when a task matches. To update, run `/plugin marketplace update vonage`.

To turn the plugin on for a whole project team, commit this to the project's `.claude/settings.json`
(if it doesn't load, run `claude plugin install vonage-video@vonage --scope project` once):

```json
{
  "extraKnownMarketplaces": {
    "vonage": {
      "source": { "source": "github", "repo": "Vonage/video-api-ai-skills" }
    }
  },
  "enabledPlugins": {
    "vonage-video@vonage": true
  }
}
```

### Any agent (`npx skills`)

| Scope | Command |
|---|---|
| All skills | `npx skills add Vonage/video-api-ai-skills` |
| One skill | `npx skills add Vonage/video-api-ai-skills --skill vonage-video` |
| Globally | `npx skills add Vonage/video-api-ai-skills -g` |
| Claude Code only | `npx skills add Vonage/video-api-ai-skills -a claude-code` |

For Kiro, use `-a kiro-cli`. To update, run `npx skills update`.

## Available skills

| Skill | Area | Type | Covers |
|---|---|---|---|
| [`vonage-video`](plugins/vonage-video/skills/vonage-video/SKILL.md) | sdk | base | Session/publisher/subscriber model, tokens, terminal-vs-transient lifecycle, teardown, publish state |
| [`vonage-video-account-setup`](plugins/vonage-video/skills/vonage-video-account-setup/SKILL.md) | sdk | task | Sign-up, trial limits, Video application and credentials, Vonage CLI, callbacks, checking the setup |
| [`vonage-video-screenshare`](plugins/vonage-video/skills/vonage-video-screenshare/SKILL.md) | sdk | task | Screen publisher swap, capture configuration, restoring the camera |
| [`vonage-video-signaling`](plugins/vonage-video/skills/vonage-video-signaling/SKILL.md) | sdk | task | In-session messaging, the echo rule, delivery during reconnection |
| [`vonage-video-quality`](plugins/vonage-video/skills/vonage-video-quality/SKILL.md) | sdk | task | Media statistics, cumulative-counter deltas, stopping pollers on disconnect |
| [`vonage-video-active-speaker`](plugins/vonage-video/skills/vonage-video-active-speaker/SKILL.md) | sdk | task | Active speaker from audio levels, smoothing and hold times, clearing speaker state |
| [`vonage-video-reconnection`](plugins/vonage-video/skills/vonage-video-reconnection/SKILL.md) | sdk | task | SDK-owned reconnection, server rotation and session migration, media path changes, disconnect reasons, safe rejoin |
| [`vonage-video-go-live`](plugins/vonage-video/skills/vonage-video-go-live/SKILL.md) | production | workflow | Read-only readiness audit: SDK known issues, Application ID parity, test matrix, rollout; GO / NO-GO report |
| [`vonage-video-diagnostics`](plugins/vonage-video/skills/vonage-video-diagnostics/SKILL.md) | production | workflow | Triage by failing stage, media path (ICE) evidence, minimal repro, support bundle without sharing source code |
| [`vonage-video-enterprise-network`](plugins/vonage-video/skills/vonage-video-enterprise-network/SKILL.md) | production | workflow | Firewall allow lists, IP proxy (nginx sample), configurable TURN, allowed IP list, verification, customer IT doc |
| [`twilio-to-vonage-video-web`](plugins/vonage-video/skills/twilio-to-vonage-video-web/SKILL.md) | migration | workflow | Twilio Video web app → Vonage: detect, analyze, plan, approval, apply, report |

## Layout

```
.claude-plugin/
  marketplace.json          # makes this repo a Claude Code plugin marketplace ("vonage")
skills.sh.json              # tells `npx skills` where the skills live
plugins/
  vonage-video/             # the plugin
    .claude-plugin/
      plugin.json           # plugin manifest (name, version, metadata)
    skills/
      <skill-name>/
        SKILL.md
        references/ scripts/ assets/   # optional, per skill
    scripts/
      opentok-credentials-validator.sh # checks an OpenTok API key/secret, session ID and token
docs/
  sdk-skills.md             # rules for SDK skills (vonage-video-*)
  migration-skills.md       # rules for migration skills (<provider>-to-vonage-*)
  production-skills.md      # rules for production skills, and what public skills must never contain
evals/
  scripts/                  # node --test evals/scripts/*.test.mjs: scanners, recorder, content rules
  claude/                   # cases.json + build.mjs: generates the claude plugin eval suite in plugins/vonage-video/evals/
  fixtures/                 # small fake projects the evals run against
  migration-skills.md       # rules and workflow for migration skills
```

Skills are the single source of truth: every agent reads the same `skills/<name>/SKILL.md`, and
only the manifests are tool-specific. A plugin can only load files inside its own folder, so
skills live in the plugin rather than being referenced from elsewhere. Skill names must be
unique, because installed skills share one namespace.

## Developing

Add a skill as `plugins/vonage-video/skills/<skill-name>/SKILL.md`, follow the rules for its area
in `docs/`, and add it to the table above. Nothing needs registering: the plugin and `npx skills`
both discover every folder under `skills/`.

Try the plugin from a clone without installing it:

```bash
claude --plugin-dir ./plugins/vonage-video
```

Or add the clone as a marketplace (`/plugin marketplace add ./`), which loads the plugin in place
so edits apply on `/reload-plugins`.

Check the manifests before opening a PR. CI runs the same checks, plus a skill-folder check and the script evals, in
[`.github/workflows/validate-plugin.yml`](.github/workflows/validate-plugin.yml):

```bash
claude plugin validate .
claude plugin validate ./plugins/vonage-video
```

Then run the script and content evals (free, no API calls). See [`evals/README.md`](evals/README.md) for those
and for the agent evals:

```bash
node --test evals/scripts/*.test.mjs
```

Users only receive a new plugin release when `version` in
`plugins/vonage-video/.claude-plugin/plugin.json` changes, so bump it when releasing skill changes.
