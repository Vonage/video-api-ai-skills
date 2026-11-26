# Twilio Video and Vonage Video: how the designs differ

Read this during Analyze, before mapping individual calls. The mapping table translates calls; this file
explains where the two SDKs make different assumptions, so the port keeps the app's behaviour instead of
its Twilio-shaped code.

## Port the behaviour, not the lines

A line-by-line port keeps every Twilio assumption: who reconnects, how participants appear, how tracks are
grouped, when media flows. Those assumptions are where ported apps break in production. Teams that do best
first list what the app does (join, show participants, mute, recover from a network drop, leave), then build
each behaviour the Vonage way, using the recipes for the code.

In practice:

- Use the recipes for each feature, but write the result in the app's own structure.
- When a block of Twilio code exists only to work around Twilio behaviour (custom reconnection timers,
  per-track bookkeeping, participant state machines), check whether Vonage needs it at all before porting it.
- Keep the old provider out of the new code path. A file that imports both SDKs makes every failure
  ambiguous: nobody can tell a platform issue from an integration issue.

## Session lifecycle

| | Twilio | Vonage |
|---|---|---|
| Room / session | Created on first connect, by unique name | Created by your server; your app maps room names to session IDs |
| Joining | One `connect()` call joins and publishes | Three steps: initialise the session, connect, then publish |
| Participants already present | A list on the room after connect | Events (`connectionCreated`, `streamCreated`) fired for each one after connect |
| Subscribing | Automatic by default | Always explicit, per stream |
| Media unit | Separate audio and video tracks | One stream per publisher, carrying audio and video |
| End of room | Room can be completed | A session never ends; clients leave or are removed |

## Media routing

| | Twilio | Vonage |
|---|---|---|
| Server-routed | Group room | Routed session (the Media Router) |
| Peer-to-peer | P2P room | Relayed session |
| Automatic switching | No | **Adaptive media routing (AMR)**: in a routed session, a publisher with one subscriber sends media peer-to-peer. A third participant, archiving, broadcast, SIP, captions or Experience Composer move it to the Media Router mid-call |

AMR means a 1:1 call and a group call can take different network paths in the same session. Test both, on
every target browser, with the Application ID that will run production traffic. Projects can differ in
settings that affect media routing, and not all of them are visible in the Dashboard; ask Vonage support to
confirm staging and production match (see `vonage-video-api-go-live`).

## Reconnection ownership

| | Twilio | Vonage |
|---|---|---|
| Who reconnects | The SDK, with room and participant states the app reads | The SDK. The app only reflects state from events |
| Your own drop | Room `reconnecting` / `reconnected` | Session reconnecting / reconnected |
| Someone else's drop | `participantReconnecting` for that participant | Reported per stream by your subscriber; no event about their connection |
| Gave up | Room `disconnected` with an error | Session disconnected with a reason (`networkDisconnected`, `serverRotation`, ...) |
| Server maintenance | Handled by the platform | **Server rotation.** Without session migration enabled on the client, clients are disconnected and must rejoin. Enable session migration |

Twilio apps often add their own reconnect logic: a timer after `reconnecting`, or a rejoin loop on certain
`disconnected` error codes. Do not port it as is. Vonage's SDK reconnects on its own, and an app timer that
disconnects or rejoins while it is still trying turns a short network drop into a dropped call or a loop.
Rebuild it with the `vonage-video-api-reconnection` skill: rejoin only after a terminal disconnect, only for
reasons that call for it, bounded, with a fresh token.

## Diagnostics access

| | Twilio | Vonage (web) |
|---|---|---|
| Pre-call test | `runPreflight()` in the SDK | Separate network test library (`@vonage/video-client-network-test` 5.x) or the hosted pre-call test |
| Statistics | `room.getStats()` | `publisher.getStats()`, `subscriber.getStats()`, and the standard `RTCStatsReport` via `getRtcStatsReport()` |
| Peer connections | Exposed for inspection in some setups | Not exposed. The RTC statistics report gives the ICE path; browser tools (`chrome://webrtc-internals`) show the rest |
| Error identity | Numeric codes | `OT_*` names on errors; numeric codes on `exception` events |

If the Twilio app relied on direct peer-connection access for support tooling, plan its replacement in the
migration plan (Open decisions), using the `vonage-video-api-diagnostics` skill.

## Network and enterprise setups

| | Twilio | Vonage |
|---|---|---|
| Custom TURN / relay only | `iceServers`, `iceTransportPolicy` connect options | `iceConfig` session option (`transportPolicy: 'relay'`; custom servers need the configurable TURN add-on) |
| Proxying signaling | Customer-specific | IP proxy add-on: `OT.setProxyUrl()` before any other SDK call. Media is not proxied |
| Fixed server IPs | Customer-specific | Allowed IP list add-on (`ipWhitelist` session option) |

See `vonage-video-api-enterprise-network` for setup and verification.

## Companion libraries

Do not carry over Twilio helper packages, and check Vonage helper versions:

- Network test: use 5.x of `@vonage/video-client-network-test` (also published as `opentok-network-test-js`).
  Older major versions behave differently and need re-checking.
- Screen-sharing extensions are not needed in current browsers.
- Server SDK: `@vonage/video` with Application ID and private key, not the legacy `opentok` package.

## Running both providers during cutover

If traffic must move gradually, put each provider behind one interface (join, leave, publish, mute,
participant events) in separate modules, and choose the provider per call with a flag. Never let both SDKs
be active in the same call, and never mix them in one file. This skill's Apply removes Twilio entirely; a
dual-provider period is a design decision to record in the plan, with its own steps, before Apply starts.
