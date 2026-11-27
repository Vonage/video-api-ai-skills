---
name: vonage-video-api-diagnostics
description: Diagnose a failing Vonage Video app — publish or subscribe failures (such as exception 1500 "Unable to Publish"), connect errors, black or frozen video, reconnect loops, dropped calls, poor quality — by narrowing the failing stage, checking the SDK version against known issues, collecting identifiers, events and the ICE media path, and running a minimal reproduction. Produces a support bundle Vonage can investigate without the app's source code leaving the customer's machine. Use when something fails in production or testing, when users report call problems, or before opening a Vonage support ticket.
compatibility: Triage applies to every platform. The recorder, minimal repro and media-path tooling are for the web SDK.
metadata:
  author: vonage
  version: "1.0.0"
  product: video
  platforms: web
  docs: https://developer.vonage.com/en/video/overview
---
# Vonage Video — Diagnostics and Support Bundles

> Assumes the `vonage-video-api` base skill. Uses `vonage-video-api-reconnection` for what correct reconnection
> handling looks like, and `vonage-video-api-go-live` for the web SDK known-issues list.

## Why this skill exists

Video failures are hard to diagnose from the outside. The error a user sees ("Unable to Publish") names the
stage that failed, not the cause, and the same symptom can come from an SDK bug, a project setting, a
network, or the app's own code. Support usually needs to see how the app uses the SDK, and teams often
cannot share their code.

This skill works on the customer's machine, where the code already is. It narrows the cause, gathers
evidence, and writes a **support bundle**: identifiers, an event timeline, the media path, and a plain-language
summary of how the app uses the SDK. That gives Vonage what it needs without the source code.

## Rules

- **Diagnose before changing.** Do not edit app code, upgrade packages, or change configuration until the
  user has seen the diagnosis and agreed to a fix. Adding the diagnostics recorder is a change: ask first.
- **Nothing leaves the machine without the user.** Do not upload bundles, logs or dumps, open tickets, or
  contact Vonage. Write the bundle; the user sends it.
- **No secrets, ever.** Never read, print or include tokens, private keys, API secrets or `.env` values.
  Identifiers (Application ID or OpenTok API key, session, connection, stream IDs) are not secret and are
  what support needs.
- **Diagnose the project on its own platform.** An OpenTok project (API key and secret) is diagnosed as it
  is; its API key takes the place of the Application ID below. Moving it to Vonage Video is never a fix for
  a failure. A client and server on different platforms is a cause, though: see `triage-web.md`.
- **Describe code, don't copy it** into the bundle. See `references/support-bundle-template.md`.
- **Evidence over guesses.** Say "likely" until evidence confirms a cause. A hidden project setting is a
  question for Vonage, not a conclusion.

## Files

- `references/triage-web.md`: per-stage decision lists (connect, publish, subscribe, drops, quality, audio)
  with error names, likely causes and checks.
- `references/evidence-web.md`: what to collect, how, and what each piece answers: identifiers, events,
  report IDs, the ICE media path, browser WebRTC tools, network test, Vonage-side data.
- `references/support-bundle-template.md`: the bundle.
- `assets/diagnostics-web.js`: a read-only recorder the app can include. Records SDK events, errors and
  identifiers, summarises the media path from the SDK's RTC statistics (no IP addresses), and returns a
  JSON bundle.
- `assets/minimal-repro.html`: a standalone page that joins with only the SDK and the app's options, to
  separate platform and configuration problems from integration problems. Takes an Application ID or an
  OpenTok API key, with the same client package the app uses.

## Workflow

1. **Frame the problem.** Get, from the user or from logs: the symptom, since when, the rate, which browsers,
   devices, networks and Application IDs, 1:1 or group, and what still works. Ask for identifiers of at
   least one failing call (session ID and a UTC time) and, if the app can produce one, a report ID from the
   SDK's report-issue call. Do not wait for every answer before step 2.
   - **Works in one environment, fails in another?** Ask which Application ID each uses. If they differ,
     say plainly that project settings Vonage applies per Application ID (adaptive media routing, codec
     preference, add-ons) are not all visible to customers, and that the user should ask Vonage support to
     confirm the two match. Use `references/support-request-template.md` from `vonage-video-api-go-live` for the
     request. Do not name a hidden setting as the cause until Vonage confirms it.
2. **Check the version.** Find the SDK version that actually ran. For web, compare it with
   `known-issues-web.md` in the `vonage-video-api-go-live` skill (install with
   `npx skills add Vonage/video-api-ai-skills --skill vonage-video-api-go-live` if missing). If a fixed issue
   matches the symptom and browser, say so first: upgrading is the cheapest fix to try.
3. **Find the failing stage** and work through it in `references/triage-web.md`.
4. **Read the integration.** Read the app's session setup, publish and subscribe paths, reconnection
   handling and teardown. Compare them with the `vonage-video-api` and `vonage-video-api-reconnection` skills. Note
   anything that matches the symptom (an app reconnect timer and calls dropping during reconnection; a tile
   removed on a transient event and frozen video). For web apps, the `vonage-video-api-go-live` scanner
   (`scripts/audit-web.mjs`) lists the relevant lines quickly.
5. **Collect evidence** (`references/evidence-web.md`). If the app does not record identifiers and events,
   offer to add `assets/diagnostics-web.js` behind a flag, and a "Report a problem" action that calls its
   `reportIssue()`.
6. **Separate platform from integration.** Run `assets/minimal-repro.html` with the same SDK version,
   Application ID, options and browser, on the failing network if possible.
   - Fails there too: platform, configuration or network. Go to step 7 with the repro result.
   - Works there: integration. Show the user the difference between what the app does and the repro, and
     propose the fix.
7. **Write the bundle** from `references/support-bundle-template.md`: the failing calls' session IDs, UTC
   times and report IDs, the event timeline, the media path, and a plain-language integration summary. Save
   it where the user says (default `VONAGE-SUPPORT-BUNDLE.md`) and present it. Remind the user to review it
   before sending.
8. **Propose fixes**, ranked by evidence: version upgrade, configuration, network, then code. Apply only the
   ones the user approves.

## What the web SDK gives you (and doesn't)

The web SDK manages its WebRTC peer connections itself and does not hand the app the `RTCPeerConnection`
objects. It does expose each publisher's and subscriber's standard RTC statistics report, which contains the
selected ICE candidate pair, candidate types (direct or relay), transport protocol (UDP, TCP, TLS), and ICE
and DTLS states. That answers most "why can't this network connect?" questions. For deeper inspection,
browser tools (`chrome://webrtc-internals`, `about:webrtc`) see every peer connection in the tab without
changing the app. Do not wrap or replace the browser's `RTCPeerConnection` to get at the SDK's connections.

## Mistakes to avoid

- **Debugging app code before checking the SDK version** against known issues.
- **Stopping at the error title.** "Unable to Publish" covers permissions, devices, ICE failures and timeouts.
  Read the error `name`, the events before it, and the media path.
- **Treating "works in staging" as proof the code is fine** when production uses another Application ID.
  Compare configuration first.
- **Collecting tokens or HAR files with credentials**, or putting source code in the bundle.
- **Blaming the network without a media-path check**, or blaming the platform without a minimal repro.
- **Leaving DEBUG logging on in production** after a test run.
- **Changing several things at once** while diagnosing, so nobody knows which one fixed it.

## Related skills

- `vonage-video-api-go-live` — the known-issues list and the readiness checks that prevent most of these failures.
- `vonage-video-api-reconnection` — correct reconnection, server rotation and session migration handling.
- `vonage-video-api-enterprise-network` — proxies, TURN and firewalls on customer networks.
- `vonage-video-api-quality` — computing quality metrics from statistics correctly.
- `opentok-credentials` — checking an OpenTok project's API key, secret, session and token together.

## References

- Web SDK reference: https://vonage.github.io/video-docs/video-js-reference/latest/
- Web SDK errors: https://vonage.github.io/video-docs/video-js-reference/latest/Error.html
- Release notes: https://developer.vonage.com/en/video/client-sdk/javascript/release-notes
- Network test library: https://github.com/Vonage/vonage-video-api-network-test
- Pre-call test: https://tools.vonage.com/video/precall/
- Adaptive media routing and media modes: https://developer.vonage.com/en/video/guides/create-session
