# video-api-ai-skills

Skills that improve the interaction with the Vonage Video API SDKs.

Ships as a **Claude Code plugin** (`vonage-video-api`) and as plain [Agent Skills](https://agentskills.io),
so it also works with Codex, Cursor, GitHub Copilot, Windsurf, Kiro, and any other tool that reads
them.

## Install

Two ways, pick one:

- **Claude Code plugin** (recommended for Claude Code): updates, one-command team setup.
- **`npx skills`** (any agent, including Claude Code): copies skills into your project.

### Claude Code plugin

```
/plugin marketplace add Vonage/video-api-ai-skills
/plugin install vonage-video-api@vonage
```

Skills are namespaced, e.g. `/vonage-video-api:vonage-video-api-screenshare`, and Claude also uses them
on its own when a task matches. To update, run `/plugin marketplace update vonage`.

To turn the plugin on for a whole project team, commit this to the project's `.claude/settings.json`
(if it doesn't load, run `claude plugin install vonage-video-api@vonage --scope project` once):

```json
{
  "extraKnownMarketplaces": {
    "vonage": {
      "source": { "source": "github", "repo": "Vonage/video-api-ai-skills" }
    }
  },
  "enabledPlugins": {
    "vonage-video-api@vonage": true
  }
}
```

### Any agent (`npx skills`)

| Scope | Command |
|---|---|
| All skills | `npx skills add Vonage/video-api-ai-skills` |
| One skill | `npx skills add Vonage/video-api-ai-skills --skill vonage-video-api` |
| Globally | `npx skills add Vonage/video-api-ai-skills -g` |
| Claude Code only | `npx skills add Vonage/video-api-ai-skills -a claude-code` |

For Kiro, use `-a kiro-cli`. To update, run `npx skills update`.

## Available skills

| Skill | Area | Type | Covers |
|---|---|---|---|
| [`vonage-video-api`](plugins/vonage-video-api/skills/vonage-video-api/SKILL.md) | sdk | base | Session/publisher/subscriber model, tokens, terminal-vs-transient lifecycle, teardown, publish state |
| [`vonage-video-api-account-setup`](plugins/vonage-video-api/skills/vonage-video-api-account-setup/SKILL.md) | sdk | task | Sign-up, trial limits, Video application and credentials, Vonage CLI, callbacks, checking the setup |
| [`opentok-credentials`](plugins/vonage-video-api/skills/opentok-credentials/SKILL.md) | sdk | task | Existing OpenTok projects: API key and secret, server-side use, checking key, secret, session and token together |
| [`vonage-video-api-screenshare`](plugins/vonage-video-api/skills/vonage-video-api-screenshare/SKILL.md) | sdk | task | Screen publisher swap, capture configuration, restoring the camera |
| [`vonage-video-api-signaling`](plugins/vonage-video-api/skills/vonage-video-api-signaling/SKILL.md) | sdk | task | In-session messaging, the echo rule, delivery during reconnection |
| [`vonage-video-api-quality`](plugins/vonage-video-api/skills/vonage-video-api-quality/SKILL.md) | sdk | task | Media statistics, cumulative-counter deltas, stopping pollers on disconnect |
| [`vonage-video-api-active-speaker`](plugins/vonage-video-api/skills/vonage-video-api-active-speaker/SKILL.md) | sdk | task | Active speaker from audio levels, smoothing and hold times, clearing speaker state |
| [`vonage-video-api-reconnection`](plugins/vonage-video-api/skills/vonage-video-api-reconnection/SKILL.md) | sdk | task | SDK-owned reconnection, server rotation and session migration, media path changes, disconnect reasons, safe rejoin |
| [`vonage-video-api-go-live`](plugins/vonage-video-api/skills/vonage-video-api-go-live/SKILL.md) | production | workflow | Read-only readiness audit: SDK known issues, Application ID parity, test matrix, rollout; GO / NO-GO report |
| [`vonage-video-api-diagnostics`](plugins/vonage-video-api/skills/vonage-video-api-diagnostics/SKILL.md) | production | workflow | Triage by failing stage, media path (ICE) evidence, minimal repro, support bundle without sharing source code |
| [`vonage-video-api-enterprise-network`](plugins/vonage-video-api/skills/vonage-video-api-enterprise-network/SKILL.md) | production | workflow | Firewall allow lists, IP proxy (nginx sample), configurable TURN, allowed IP list, verification, customer IT doc |
| [`twilio-to-vonage-video-api-web`](plugins/vonage-video-api/skills/twilio-to-vonage-video-api-web/SKILL.md) | platform migration | workflow | Twilio Video web app → Vonage: detect, analyze, plan, approval, apply, report |
| [`opentok-to-vonage-video-api-web`](plugins/vonage-video-api/skills/opentok-to-vonage-video-api-web/SKILL.md) | platform migration | workflow | OpenTok project → Vonage Video credentials (Node.js server, web client): detect, analyze, plan, approval, apply, report |

Every skill works in projects on either Video platform: Vonage Video (Application ID + private key) or
OpenTok (API key + API secret). The `vonage-video-api` base skill tells them apart and keeps an existing project
on its own platform; new projects use Vonage Video.

## Layout

```
.claude-plugin/
  marketplace.json          # makes this repo a Claude Code plugin marketplace ("vonage")
skills.sh.json              # tells `npx skills` where the skills live
plugins/
  vonage-video-api/         # the plugin
    .claude-plugin/
      plugin.json           # plugin manifest (name, version, metadata)
    skills/
      <skill-name>/
        SKILL.md
        references/ scripts/ assets/   # optional, per skill
docs/
  vonage-video-api-sdk-skills.md  # rules for SDK skills (vonage-video-api-*)
  platform-migration-skills.md    # rules and workflow for platform migration skills
  production-skills.md            # rules for production skills, and what public skills must never contain
```

Skills are the single source of truth: every agent reads the same `skills/<name>/SKILL.md`, and
only the manifests are tool-specific. A plugin can only load files inside its own folder, so
skills live in the plugin rather than being referenced from elsewhere. Skill names must be
unique, because installed skills share one namespace.

## Developing

Add a skill as `plugins/vonage-video-api/skills/<skill-name>/SKILL.md`, follow the rules for its area
in `docs/`, and add it to the table above. Nothing needs registering: the plugin and `npx skills`
both discover every folder under `skills/`.

Try the plugin from a clone without installing it:

```bash
claude --plugin-dir ./plugins/vonage-video-api
```

Or add the clone as a marketplace (`/plugin marketplace add ./`), which loads the plugin in place
so edits apply on `/reload-plugins`.

Check the manifests before opening a PR. CI runs the same checks, plus a skill-folder check, in
[`.github/workflows/validate-plugin.yml`](.github/workflows/validate-plugin.yml):

```bash
claude plugin validate .
claude plugin validate ./plugins/vonage-video-api
```

Users only receive a new plugin release when `version` in
`plugins/vonage-video-api/.claude-plugin/plugin.json` changes, so bump it when releasing skill changes.
