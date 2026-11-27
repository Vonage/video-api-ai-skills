# Support bundle template

The bundle lets Vonage support investigate without seeing the application's source code. The agent writes it
from the code on the user's machine; the user reviews it and decides what to send.

Rules for filling it in:

- **Describe, don't paste.** Write what the code does ("disconnects and re-joins 5 s after reconnecting
  starts"), not the code. Short snippets that only call the Vonage Video API SDK are fine if the user agrees; never
  paste business logic.
- **No secrets.** No tokens, private keys, API secrets, `.env` values, internal hostnames, or end-user
  personal data. Application IDs, session IDs, connection IDs and stream IDs are fine.
- **Facts with sources.** Every version and setting says where it came from (lockfile, file:line, test run).
- **Mark unknowns.** Write "unknown" rather than guessing.

```markdown
# Vonage Video support bundle

Prepared: <date>          By: <name / team>          Ticket: <number, if open>

## Problem
- Symptom: <what users see, in one sentence>
- Since: <date, or after which deploy / SDK upgrade>
- Rate: <for example 30% of publish attempts on iOS Safari 18; 0% on desktop Chrome>
- Scope: <browsers / OS / devices; networks or customers; 1:1 or group; which Application IDs>
- Not affected: <what works, which is just as useful>

## Failing calls
| UTC time | Application ID or OpenTok API key | Session ID | Connection ID | Stream ID | Browser / OS | Error name / exception code | Report ID |
|---|---|---|---|---|---|---|---|

## Environment
- Client SDK: <package@version, from lockfile or CDN URL>
- Other Vonage libraries: <network test version, server SDK version>
- Runtime: <browser, web view (WKWebView / Capacitor / Android WebView), Electron>
- Session options: <session migration on/off, ICE config (relay only?), IP proxy on/off, allowed IP list,
  end-to-end encryption, single peer connection>
- Session creation: <routed / relayed, archive mode, location hint>
- Network: <proxy, VPN, corporate firewall, TLS inspection; network test result if run>

## Integration summary
- Join: <how the session is created and joined, in order: token fetch → init → connect → publish>
- Subscribe: <when and how streams are subscribed; how tiles are tracked>
- Reconnection: <what happens on reconnecting, reconnected, disconnected; any timers or automatic rejoin>
- Errors: <how publish / subscribe / connect failures are handled; retries and their limits>
- Teardown: <what happens on leave>
- Anything unusual: <second provider in the same code path, custom media tracks, filters, screen share>

## Evidence
- Media path (`iceSummary()`): <direct / relay; udp / tcp / tls; ICE and DTLS states>
- Event timeline: <attached diagnostics JSON, or key events with times>
- Minimal repro: <reproduces / does not reproduce, with the same SDK version, options, browser and Application ID>
- Attachments: <diagnostics JSON, console log with DEBUG level, webrtc-internals dump (user approved), network test result>

## What we already tried
- <upgrade, option changes, network changes, and the result of each>

## Questions for Vonage
- <for example: Do Application IDs X and Y have the same media routing configuration?>
```
