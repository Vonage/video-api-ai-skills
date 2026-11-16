# video-api-ai-skills

Skills that improve the interaction with Vonage SDK.

Works with Claude Code, Codex, Cursor, GitHub Copilot, Windsurf, Kiro, and any other tool that
reads [Agent Skills](https://agentskills.io).

## Layout

```
skills/
  sdk/        # general Vonage Video SDK usage
  migration/  # moving from other providers (e.g. Twilio) to Vonage
  credentials/ # API credentials related (e.g. validating API key/secret)
```

Each skill is a folder with a `SKILL.md`. Skill names must be unique across all groups, because
installed skills share one namespace.

## Install

| Scope | Command |
|---|---|
| One skill | `npx skills add Vonage/video-api-ai-skills --skill vonage-video` |
| All skills | `npx skills add Vonage/video-api-ai-skills` |
| Globally | `npx skills add Vonage/video-api-ai-skills -g` |

For Kiro, pass `-a kiro-cli` to install into `.kiro/skills/`.

## Available skills

| Skill | Group | Type | Covers |
|---|---|---|---|
| [`vonage-video`](skills/sdk/vonage-video/SKILL.md) | sdk | base | Session/publisher/subscriber model, tokens, terminal-vs-transient lifecycle, teardown, publish state |
| [`vonage-video-account-setup`](skills/sdk/vonage-video-account-setup/SKILL.md) | sdk | task | Sign-up, trial limits, Video application and credentials, Vonage CLI, callbacks, checking the setup |
| [`vonage-video-screenshare`](skills/sdk/vonage-video-screenshare/SKILL.md) | sdk | task | Screen publisher swap, capture configuration, restoring the camera |
| [`vonage-video-signaling`](skills/sdk/vonage-video-signaling/SKILL.md) | sdk | task | In-session messaging, the echo rule, delivery during reconnection |
| [`vonage-video-quality`](skills/sdk/vonage-video-quality/SKILL.md) | sdk | task | Media statistics, cumulative-counter deltas, stopping pollers on disconnect |
| [`twilio-to-vonage-video-web`](skills/migration/twilio-to-vonage-video-web/SKILL.md) | migration | workflow | Twilio Video web app → Vonage: detect, analyze, plan, approval, apply, report |
| [`credentials-validator`](skills/credentials/credentials-validator/SKILL.md) | credentials | task | Validate legacy OpenTok and current Vonage Video credentials without exposing secrets |

**Planned:** Twilio → Vonage migration skills (`skills/migration/`).

