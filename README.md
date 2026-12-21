# Vonage Video API AI skills

Skills that improve the interaction with the Vonage Video API SDKs.

Ships as a **Claude Code plugin** and a **Codex plugin** (both `vonage-video-api`), and as plain
[Agent Skills](https://agentskills.io), so it also works with Cursor, GitHub Copilot, Windsurf, Kiro,
and any other tool that reads them.

## Install

Pick one:

<img src="docs/images/claude.svg" width="20" height="20" alt=""> **[Claude Code plugin](#claude-code-plugin)** (recommended for Claude Code and the Claude desktop app): updates, one-command team setup.<br>
<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/openai-dark.svg"><img src="docs/images/openai.svg" width="20" height="20" alt=""></picture> **[Codex plugin](#codex-plugin)** (recommended for Codex CLI and Codex in the ChatGPT desktop app).<br>
<img src="docs/images/terminal.svg" width="20" height="20" alt=""> **[`npx skills`](#any-agent-npx-skills)** (any agent, including Claude Code): copies skills into your project.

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

#### Claude desktop app

The Vonage plugin shows up in the plugin directory only after you add its marketplace:

1. Open **Plugins** and choose **Add marketplace**.
2. Select **Add from a repository** and paste the repository URL:
   `https://github.com/Vonage/video-api-ai-skills`.
3. Open the **Vonage** marketplace and install **Vonage Video API**.

### Codex plugin

```bash
codex plugin marketplace add Vonage/video-api-ai-skills
```

Then open the Plugins Directory (`/plugins` in Codex CLI), choose the **Vonage** marketplace and
install **Vonage Video API**. To update, run `codex plugin marketplace upgrade vonage`.

To turn the plugin on for a whole project team, commit this to the project's `.codex/config.toml`
(Codex loads it only for trusted projects):

```toml
[plugins."vonage-video-api@vonage"]
enabled = true
```

#### Codex in the ChatGPT desktop app

The Vonage plugin shows up in the plugin directory only after you add its marketplace:

1. In Codex, open **Plugins** from the sidebar and select **Add**.
2. Choose the option to add a marketplace, then enter `Vonage/video-api-ai-skills` as its GitHub repository.
3. Open the **Vonage** marketplace, select **Vonage Video API**, and install it.
4. Start a new Codex chat to use the plugin's skills.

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
| [`vonage-video-api-account-setup`](plugins/vonage-video-api/skills/vonage-video-api-account-setup/SKILL.md) | sdk | task | Sign-up, trial limits, Video application and credentials, Vonage CLI, callbacks, checking Application ID, private key and token together |
| [`opentok-credentials`](plugins/vonage-video-api/skills/opentok-credentials/SKILL.md) | sdk | task | Existing OpenTok projects: API key and secret, server-side use, checking key, secret, session and token together |
| [`vonage-video-api-screenshare`](plugins/vonage-video-api/skills/vonage-video-api-screenshare/SKILL.md) | sdk | task | Screen publisher swap, capture configuration, restoring the camera |
| [`vonage-video-api-signaling`](plugins/vonage-video-api/skills/vonage-video-api-signaling/SKILL.md) | sdk | task | In-session messaging, the echo rule, delivery during reconnection |
| [`vonage-video-api-quality`](plugins/vonage-video-api/skills/vonage-video-api-quality/SKILL.md) | sdk | task | Media statistics, cumulative-counter deltas, stopping pollers on disconnect |
| [`vonage-video-api-active-speaker`](plugins/vonage-video-api/skills/vonage-video-api-active-speaker/SKILL.md) | sdk | task | Active speaker from audio levels, smoothing and hold times, clearing speaker state |
| [`vonage-video-api-reconnection`](plugins/vonage-video-api/skills/vonage-video-api-reconnection/SKILL.md) | sdk | task | SDK-owned reconnection, server rotation and session migration, media path changes, disconnect reasons, safe rejoin |
| [`vonage-video-api-media-processors`](plugins/vonage-video-api/skills/vonage-video-api-media-processors/SKILL.md) | sdk | task | Advanced noise suppression, background blur and replacement: where each runs, separate audio and video support checks, applying at creation or live, honest control state, self-view and mirroring, choice kept across mute, camera off, device switch and new publishers |
| [`vonage-video-api-archiving`](plugins/vonage-video-api/skills/vonage-video-api-archiving/SKILL.md) | sdk | task | Recording: routed-media prerequisite, composed vs individual-stream output, layout selection, archive lifecycle states, completion by webhook |
| [`vonage-video-api-post-call-transcription`](plugins/vonage-video-api/skills/vonage-video-api-post-call-transcription/SKILL.md) | sdk | task | Transcript and AI summary from an individual-stream archive, transcription status, result format, matching channels to participants |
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
.agents/plugins/
  marketplace.json          # makes this repo a Codex plugin marketplace ("vonage")
skills.sh.json              # tells `npx skills` where the skills live
plugins/
  vonage-video-api/         # the plugin
    .claude-plugin/
      plugin.json           # Claude Code plugin manifest (name, version, metadata)
    .codex-plugin/
      plugin.json           # Codex plugin manifest (same name and version, plus Codex UI metadata)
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

For Codex, add the clone as a local marketplace (`codex plugin marketplace add ./`) and install the
plugin from `/plugins`.

Or add the clone as a marketplace (`/plugin marketplace add ./`), which loads the plugin in place
so edits apply on `/reload-plugins`.

Check the manifests before opening a PR. CI runs the same checks, plus a skill-folder check, in
[`.github/workflows/validate-plugin.yml`](.github/workflows/validate-plugin.yml):

```bash
claude plugin validate .
claude plugin validate ./plugins/vonage-video-api
```

## Versioning

The repo has one version, following [Semantic Versioning](https://semver.org). It lives in
`plugins/vonage-video-api/.claude-plugin/plugin.json` and `plugins/vonage-video-api/.codex-plugin/plugin.json`,
and they always match. Skills carry no version of their own. Changes are recorded in [`CHANGELOG.md`](CHANGELOG.md).

| Bump | When |
|---|---|
| Major (`2.0.0`) | A skill is removed or renamed, or a skill's behavior changes in a way users must adapt to (different workflow steps, outputs or required inputs) |
| Minor (`1.1.0`) | A new skill, or new capability in an existing skill (a new recipe, platform or check) |
| Patch (`1.0.1`) | Fixes and corrections: wrong API names, broken scripts, clearer wording |

Users only receive a new plugin release when the version in `plugin.json` changes, so every release
needs a bump. To release:

1. Move the `Unreleased` entries in `CHANGELOG.md` under a new `## [x.y.z]` heading
   and update the links at the bottom.
2. Set the version in both manifests:

   ```bash
   scripts/set-version.sh x.y.z
   ```

3. Merge to `main`, then tag the merge commit `vx.y.z` and publish a GitHub release from the
   changelog section.

CI fails if the Codex manifest version differs from `plugin.json`, or if `CHANGELOG.md` has no section for
that version.
