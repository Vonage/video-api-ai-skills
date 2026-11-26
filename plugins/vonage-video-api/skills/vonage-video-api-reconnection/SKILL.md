---
name: vonage-video-api-reconnection
description: Covers how a Vonage Video client recovers from network drops, server rotation, session migration and media-path changes, which events mean "wait" and which mean "the call is over", how to read the disconnect reason, and when (if ever) the app should rejoin on its own. Use when writing or reviewing reconnection, resilience or "call keeps dropping" logic, when porting reconnection code from another provider, or when a client gets stuck reconnecting or drops calls after brief network loss.
metadata:
  author: vonage
  version: "0.1.0"
  product: video
  docs: https://developer.vonage.com/en/video/guides/server-rotation
---
# Vonage Video — Reconnection and Resilience

> Assumes the session, publisher and subscriber model and the terminal-vs-transient lifecycle from the
> `vonage-video-api` base skill. This skill goes deeper on what happens between "the network dropped" and
> "the call ended".

## The SDK owns reconnection

When the network drops, the SDK reconnects on its own. It keeps the session, the publisher and every
subscriber, and restores them when the connection comes back. It tries for a bounded window, on the order
of tens of seconds, and then either reports that it reconnected or reports a terminal disconnect.

The app's job during that window is to **show** what is happening, not to **drive** it:

- Show a reconnecting indicator. Keep every tile mounted.
- Do not disconnect, re-initialise the session, unpublish, unsubscribe or resubscribe.
- Do not start your own timer that ends or restarts the call while the SDK is still trying.

The most damaging reconnection bug is an app timer that competes with the SDK. It fires mid-recovery,
tears down a session the SDK was about to restore, starts a new one, and the two fight. A brief network
drop becomes a dropped call, or a loop that never settles. Code ported from another provider often brings
such a timer along, because some platforms expect the app to manage reconnection itself.

The exact retry count and window are internal to the SDK and change between versions. Do not hardcode
them or build logic that depends on them. If the product needs a hard limit ("give up after 60 seconds and
show an error"), let the timer only change the UI and offer the user a choice; never let it tear down a
session that has not reported a terminal disconnect.

## Four kinds of interruption

They look alike to a user and are handled differently.

**1. Your own connection drops (session reconnecting).** The whole session is recovering. Every remote
stream can freeze at the same time, because your downlink is gone. Show one call-level indicator. When
the session reports it reconnected, the SDK has restored the publisher and subscribers; do nothing else.
Signals sent to you while you were offline are delivered after reconnection, and signals you sent are
retried by default (see `vonage-video-api-signaling`).

**2. One remote stream is interrupted.** A subscriber reports that its stream stopped arriving, then
either that it resumed or that it is gone. The cause can be the remote participant's network or yours.
Show the indicator on that tile only. While your own session is reconnecting, ignore per-stream
interruptions; they are a symptom of case 1. Remove the tile only when the stream itself is destroyed.

**3. The media path changes (adaptive media routing).** In a routed session, a publisher with a single
subscriber can send media peer-to-peer. When a third participant joins, or archiving, broadcast, SIP,
captions or Experience Composer start, media moves to the Media Router, and back again later. The switch
can briefly interrupt a subscriber (case 2) and replaces the underlying media stream. It is not a
disconnect. Session, connection and stream events keep firing normally. Code that keeps its own reference
to a subscriber's raw media stream must pick up the new one; use the SDK's media-stream-available event
where the platform has one. Monitoring tools may show short disconnection events during these switches
that are not real disconnections.

**4. Server rotation.** Vonage periodically moves sessions to new servers for maintenance and scaling,
possibly daily, with an 8-hour protection window for running sessions.
- **With session migration enabled on the client**, the session moves with the participants still
  connected and no reconnection events. Archives, broadcasts, captions and Experience Composer stop and
  must be restarted by your server, except automatic archives.
- **Without it**, every client gets a terminal disconnect whose reason is server rotation, and the
  session is gone. The app must rejoin, ideally into a new session that your server creates when it
  receives the platform's session notification (sent about an hour before the rotation).

Session migration is **off by default** and is enabled per client, in the options passed when the
session is initialised. Enable it on every client that can support it. It covers media server rotation
only; SIP and TURN server rotation are handled by the platform separately.

## Reading the disconnect reason

A terminal disconnect carries a reason. Decide what to do from it, not from the fact that the call ended.
The names differ slightly by platform; check the SDK reference for the exact values.

| Reason means | What happened | Rejoin automatically? |
|---|---|---|
| The client disconnected | The app called disconnect, or the user left | No |
| Forced disconnect | A moderator or your server removed this client | No. Tell the user they were removed |
| Network disconnected | The SDK could not reconnect within its window | Optional. Offer "Rejoin", or rejoin once with back-off |
| Server rotation | The session was rotated and session migration was off | Yes, at once, with a fresh token, into the session your server names |
| Media idle | Nothing was published or subscribed for hours | No. Rejoin when the user acts |

Rules for any automatic rejoin:

- **Only after the terminal event.** Never during reconnecting.
- **Finish teardown first.** The previous session must be fully released (base skill teardown) before the
  next one is created. Two live sessions for one user publish twice and show the user to themselves.
- **Fetch a new token from your server.** Tokens expire and carry a role. A cached token fails on rejoin,
  often hours into a long call.
- **Bound it.** One or two attempts with increasing delay, then hand the decision to the user. An
  unbounded rejoin loop against a network that is still down drains battery and fills logs.
- **Count rejoins in telemetry.** A rise in rejoins is the earliest signal of a network or platform
  problem.

## Publishing and subscribing during recovery

- A publish that fails because the connection is not ready is not a reason to rebuild the session. Newer
  SDKs retry recoverable publish errors themselves for a bounded time; if yours does, do not add a second
  retry loop on top. If it does not, retry with a bound and back-off, after the session reports connected.
- Never unsubscribe and resubscribe because a stream was interrupted. The SDK is already restoring it;
  resubscribing restarts the media and can leave two tiles for one participant.
- A subscriber that reports it is gone after an interruption is gone. Remove its entry from the keyed
  collection, as the base skill requires.

## Mobile and backgrounding

When a mobile app or browser tab goes to the background, the OS may suspend the camera, the network or
the whole process. Coming back can look like a reconnection, a terminal disconnect, or a stopped
publisher, depending on platform and duration. Handle each with the rules above; do not add a separate
"we came back from background, so restart everything" path. Check the platform SDK's documentation for
what it does on backgrounding.

## SDK version matters

Several reconnection and session migration defects have been fixed in recent SDK releases, including a
case where the reconnection window was reset on every attempt, which kept clients reconnecting forever.
Before debugging reconnection logic, confirm the app ships a current SDK version. For the web SDK, the
`vonage-video-api-go-live` skill lists the fixes and the minimum version; for other platforms, read that SDK's
release notes.

## Testing reconnection

Unit tests cannot cover this. Test on real devices and networks:

1. **Short drop.** Turn the network off for about 10 seconds, then back on. The call recovers with no user
   action; every tile stays; the indicator appears and clears.
2. **Long drop.** Leave it off. The SDK reports a terminal disconnect with the network reason; the app
   tears down cleanly and shows the rejoin choice. No timers keep running.
3. **Remote drop.** Drop another participant's network. Only their tile shows the indicator; your
   call-level indicator stays off.
4. **Media path change.** In a 1:1 call, add a third participant, or start archiving. Video continues
   after a brief interruption at most; no tiles duplicate.
5. **Server rotation.** With session migration on, call the Migrate Session REST API for a test session.
   The call continues. Without session migration, check the app rejoins.
6. **Network switch.** On mobile, move between Wi-Fi and cellular mid-call.

## Mistakes to avoid

- **Running an app timer that disconnects or re-joins while the SDK is reconnecting.** The most common
  and most damaging defect here.
- **Treating reconnecting as the end of the call**, tearing down tiles or subscribers.
- **Resubscribing on a stream interruption** instead of waiting for it to resume or be destroyed.
- **Rejoining on every terminal disconnect**, including when the user left or was removed.
- **Rejoining with a cached token**, or before the old session was released.
- **Unbounded automatic rejoin loops.**
- **Leaving session migration off** and having no handling for the server rotation reason.
- **Showing every remote tile as "reconnecting" during your own reconnection** instead of one call-level
  indicator.
- **Holding on to a subscriber's raw media stream** across a media path change.
- **Depending on the SDK's exact retry count or window.**
- **Debugging reconnection logic on an old SDK version** that has known reconnection defects.

## Related skills

- `vonage-video-api` — terminal vs transient lifecycle and teardown.
- `vonage-video-api-signaling` — message delivery during reconnection.
- `vonage-video-api-quality` — keeping statistics pollers correct across reconnection.
- `vonage-video-api-go-live` — readiness checks, including session migration and SDK version.
- `vonage-video-api-diagnostics` — when a client is stuck reconnecting or calls keep dropping.

## References

- Server rotation and session migration: https://developer.vonage.com/en/video/guides/server-rotation
- Session migration setup: https://developer.vonage.com/en/video/guides/session-migration
- Joining a session (reconnection events): https://developer.vonage.com/en/video/guides/joining-session
- Creating a session, media modes and adaptive media routing: https://developer.vonage.com/en/video/guides/create-session
