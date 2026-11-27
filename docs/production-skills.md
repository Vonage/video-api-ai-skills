# Production skills

Skills that help a team run Vonage Video in production: checking readiness before go-live,
handling reconnection, diagnosing failures, and deploying behind enterprise networks. They apply
to every Vonage Video app, whether it was built new or migrated from another provider.

| Skill | Type | What it does |
|---|---|---|
| `vonage-video-api-go-live` | workflow | Read-only readiness audit before cutover, with a GO / NO-GO report |
| `vonage-video-api-reconnection` | task (SDK) | How reconnection, server rotation and session migration behave, and how an app should react |
| `vonage-video-api-diagnostics` | workflow | Triage a failure, collect evidence, and build a support bundle without sharing source code |
| `vonage-video-api-enterprise-network` | workflow | IP proxy, TURN, firewall allow lists, and how to prove traffic goes where it should |

`vonage-video-api-reconnection` is an SDK skill and follows `vonage-video-api-sdk-skills.md`: no code, package names or
method signatures. The workflow skills may name SDK calls, packages and versions, but keep them out of
`SKILL.md` where they can: put platform specifics in `references/<topic>-<platform>.md` (web first),
and scripts in `scripts/`. Scripts are read-only, need only Node.js 18+, and print JSON.

## Public content rules

This repository is public and installed by customers with `npx skills add` and the Claude Code plugin.
Everything in a skill is published to them.

- **No customer names**, not even as examples or success stories. Describe the situation instead
  ("a staging and a production application with different media routing").
- **No internal tools, hostnames, dashboards or team names.** Describe what the customer can do:
  check it in the Vonage Dashboard, or ask Vonage support to confirm it.
- **No internal ticket IDs** (Jira keys or similar). A known issue is identified by its symptom and
  the SDK version whose public release notes list the fix.
- **Cite public sources only**: developer.vonage.com, the SDK API reference, the public release notes,
  and public support articles. If a fact is only in an internal source, leave it out until it is public.
- **Use public names for features**: adaptive media routing (AMR), session migration, server rotation,
  IP proxy, configurable TURN, allowed IP list.

Before opening a PR, search the plugin for customer names, internal tool names, and ticket-ID patterns
(for example `grep -rnE '[A-Z]{2,}-[0-9]{3,}' plugins/`).
