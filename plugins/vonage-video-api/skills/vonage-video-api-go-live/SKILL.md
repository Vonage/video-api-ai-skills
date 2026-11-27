---
name: vonage-video-api-go-live
description: Read-only production readiness audit for a Vonage Video or OpenTok app before go-live or cutover, including right after a migration from Twilio Video or from OpenTok credentials. Checks SDK and companion library versions against known issues, session migration and reconnection handling, configuration parity between staging and production Application IDs, network and token setup, the test matrix, and the rollout plan, then writes a GO / GO WITH RISKS / NO-GO report. Use when the user is about to launch, switch traffic, or asks "are we ready for production?".
compatibility: The bundled scanner needs Node.js 18+ and covers web apps. For other platforms, run the checklist by reading the code.
metadata:
  author: vonage
  version: "0.1.0"
  product: video
  platforms: web
  docs: https://developer.vonage.com/en/video/overview
---
# Vonage Video — Go-Live Readiness

> Assumes the session, publisher and subscriber model from the `vonage-video-api` base skill.

Most failed launches are not one bug. They come from several small gaps that only show up under
production traffic: a production Application ID that behaves differently from the staging one, an SDK
version with a known publish or reconnection issue, a deprecated helper library, reconnection logic
that fights the SDK, and no rollback plan. Each one is cheap to find before launch and expensive after.
This skill finds them.

## Hard rule: audit only

This skill reads. It does not fix.

- Do not edit, create, move or delete files, except the readiness report the user asked for.
- Do not install, upgrade or remove packages. `npm view` and other read-only registry queries are fine.
- Do not run git commands that write.
- Never read, print or copy `.env` files, private keys or tokens. Refer to credentials by variable name.
- Do not contact Vonage or change anything in the Vonage Dashboard. Where a check needs Vonage to
  confirm something, write the request for the user to send (`references/support-request-template.md`).

When the report is done, offer to fix the code findings as a separate step. Fixes follow the other skills:
`vonage-video-api-reconnection` for reconnection logic, `vonage-video-api-enterprise-network` for proxy and TURN.

## Files

- `scripts/audit-web.mjs`: read-only scanner for web apps. Prints JSON: the Video platform the
  credentials are on (Vonage Video, OpenTok, or mixed) with its evidence, SDK and companion package
  versions (declared and locked), CDN script tags, session options, reconnection handlers and timer
  candidates, proxy and TURN settings, network test usage, credential variable names, and files that still
  mix Twilio and Vonage.
- `references/checklist.md`: every check, why it matters, and how to decide pass / risk / fail.
- `references/known-issues-web.md`: web SDK issues fixed in public releases, the recommended minimum
  version, and companion library versions.
- `references/support-request-template.md`: the message the user sends to Vonage support to confirm
  settings they cannot see themselves.
- `references/report-template.md`: the readiness report.

## Workflow

1. **Scope.** Ask, or find in the repo: which app and platforms go live, which environments exist (and the
   names of the variables that hold each environment's Application ID), the expected call shapes (1:1,
   small group, large), and the launch date. Do not block on missing answers: record them as open items.
   Note which Video platform the project is on (scanner `platform`; see the `vonage-video-api` base skill).
   An OpenTok project is audited as it is: its API key takes the place of the Application ID in every
   check, and staying on OpenTok is not a finding.
2. **Scan.** For web apps run the scanner (`<skill-dir>` is this skill's directory):

   ```bash
   node <skill-dir>/scripts/audit-web.mjs <target-repo>
   ```

   For iOS, Android, React Native or Windows apps, there is no scanner: read the session setup,
   reconnection handling and dependency files yourself, and compare SDK versions with that platform's
   public release notes.
3. **Check.** Work through every section of `references/checklist.md`. Read the files the scanner points
   at; its output is a list of places to look, not a verdict. Give each check one result:
   - **pass**: you saw evidence in the code or config.
   - **risk**: it works but is likely to cause trouble under production traffic; name the trigger.
   - **fail**: it will break, or a known issue in the installed version matches the app's targets.
   - **confirm**: it cannot be checked from the repo. Say who confirms it and how (the user, the
     Dashboard, Vonage support).
4. **Verdict.**
   - **NO-GO** if any check fails.
   - **GO WITH RISKS** if nothing fails but risks or `confirm` items remain. List each with an owner.
   - **GO** only if every check passes, including the parity and test-matrix checks.
5. **Report.** Fill in `references/report-template.md`. Ask where to save it (default
   `GO-LIVE-READINESS.md` at the repo root), or present it inline. If any parity check is `confirm`, fill
   in `references/support-request-template.md` for the user to send.

## The checks that catch the most

Read the checklist for all of them. These are the ones teams skip and regret.

- **The production Application ID is not the one you tested.** Projects can differ in settings that
  change media behaviour, such as how adaptive media routing (AMR) is applied, codec preference, and
  add-ons like IP proxy or configurable TURN. Some of these are not visible in the Dashboard. A staging
  test that passes on one Application ID proves little about another. Close it two ways: ask Vonage
  support to confirm the two Application IDs match, and run the test matrix against the production
  Application ID before switching traffic.
- **1:1 and group calls take different media paths.** With AMR, a routed session whose publisher has one
  subscriber sends media peer-to-peer; three participants, archiving, broadcast, SIP, captions or
  Experience Composer move it to the Media Router. Test both shapes, on every target browser.
- **The SDK version has a known issue on a target browser.** Compare the locked version, not the declared
  range, with `references/known-issues-web.md`. A CDN URL without a version silently changes under you.
- **Session migration is off.** It is off by default. Without it, server rotation disconnects every
  client, and the app must rejoin on its own.
- **The app runs its own reconnection timer.** A timer that tears down and reconnects while the SDK is
  still reconnecting turns a short network drop into a dropped call, or into a reconnect loop.
- **Deprecated helper libraries.** An old major version of the network test, or screen-sharing extension
  code for browsers that no longer need it.
- **No rollback.** If the old provider or the previous release cannot take traffic back within minutes,
  the launch has no safety net.

## Mistakes to avoid

- Calling a check `pass` because the code looks reasonable. A pass needs evidence: a version, a setting,
  a test result.
- Reading the declared version range (`^2.30.0`) instead of the locked version.
- Treating "no errors in staging" as proof. Ask which Application ID, browsers, call shapes and network
  conditions staging covered.
- Recommending an SDK upgrade without checking the release notes between the two versions for changed
  behaviour.
- Naming a hidden project setting as the cause without confirmation. Write it as a `confirm` item.
- Fixing things during the audit. Report first; fix after the user agrees.

## Related skills

- `vonage-video-api-reconnection`: what correct reconnection handling looks like.
- `vonage-video-api-diagnostics`: triage and support bundles when something fails after launch.
- `vonage-video-api-enterprise-network`: IP proxy, TURN and firewall setup.
- `twilio-to-vonage-video-api-web`: the migration that usually comes before this audit.
- `opentok-to-vonage-video-api-web`: moving an OpenTok project to Vonage Video credentials; audit before each cutover step.
- `opentok-credentials`: checking an OpenTok project's API key, secret, sessions and tokens.

## References

- Video JS SDK release notes: https://developer.vonage.com/en/video/client-sdk/javascript/release-notes
- Older JS SDK release notes: https://tokbox.com/developer/sdks/js/release-notes.html
- Server rotation and session migration: https://developer.vonage.com/en/video/guides/server-rotation
- Creating a session, media modes and AMR: https://developer.vonage.com/en/video/guides/create-session
- Best practices: https://developer.vonage.com/en/video/video-best-practices
- Network test library: https://github.com/Vonage/vonage-video-api-network-test
- Network connectivity requirements: https://api.support.vonage.com/hc/en-us/articles/11117874324508
