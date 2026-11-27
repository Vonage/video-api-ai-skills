# Triage — web

Find the stage that failed, then work down its list in order. The first items are the cheapest to check and
the most common. Stop when one explains every report; if none does, go to the minimal repro.

Errors from the web SDK have a string `name` (`OT_*`) and a `message`; compare `name`, not the deprecated
numeric `code`. The same failure is also dispatched as an `exception` event on `OT` with a numeric `code`
and `title` (for example 1500, "Unable to Publish"), which is what most logs show. Record both. Error names
per call are in the [Web SDK error reference](https://vonage.github.io/video-docs/video-js-reference/latest/Error.html).

Every Application ID below means the project's identifier on its platform: the Application ID on Vonage
Video, the project API key on OpenTok (see the `vonage-video-api` base skill). Triage is the same on both.

## 0. Before any stage

1. **SDK version.** Find the version that actually ran (lockfile, CDN URL, or the bundle). Check
   `vonage-video-api-go-live` → `references/known-issues-web.md` for a fixed issue that matches the symptom and
   browser. If one matches, upgrading is the first fix to try.
2. **Which Application ID.** Does the failure happen on one Application ID and not another? Then compare
   their configuration before reading code (go-live checklist C2–C3).
3. **Pattern.** Which browsers, OS versions, networks, call shapes (1:1 or group), and times? A failure on
   one browser points at the SDK or browser; on one customer network, at the network; on one Application
   ID, at configuration; everywhere since a deploy, at the app.

## 1. Cannot connect

Symptom: connect fails, or never completes.

| Error name | Likely cause | Check |
|---|---|---|
| `OT_AUTHENTICATION_ERROR` | Token expired, or made for another Application ID or session, or for the other platform (an OpenTok token with an Application ID, or a Vonage token with an API key) | Token generated per join, expiry, Application ID used on the server equals the one used on the client. On OpenTok projects, run `opentok-credentials`' checking script |
| `OT_INVALID_SESSION_ID` | Session ID from another Application ID, environment or platform, or truncated | Session created by the same Application ID; no whitespace |
| `OT_INVALID_HTTP_STATUS` | Malformed token (401) or other server rejection | Token copied whole; no extra encoding |
| `OT_CONNECT_FAILED` | Network blocks Vonage signaling (`wss` on 443), proxy misconfigured, or CSP blocks it | Browser console for CSP errors; network test connectivity; proxy logs (`vonage-video-api-enterprise-network`) |
| `OT_CONNECTION_LIMIT_EXCEEDED` | Session is full | Session size limits for the use case |
| `OT_UNSUPPORTED_BROWSER` | Browser or web view not supported | Supported browsers list; in-app web view version |

Also: connect is called before the previous session finished disconnecting; or `setProxyUrl` is called after
another SDK call, so part of the traffic skips the proxy.

## 2. Cannot publish

Symptom: publish fails (`exception` 1500 "Unable to Publish" is common), or the local preview works but no
one sees it.

1. **Device and permission.** An `accessDenied` event, or an error named `OT_USER_MEDIA_ACCESS_DENIED`,
   `OT_NO_DEVICES_FOUND`, `OT_HARDWARE_UNAVAILABLE` (camera in use by another app),
   `OT_CONSTRAINTS_NOT_SATISFIED`. Not a network problem.
2. **Not connected yet.** `OT_NOT_CONNECTED`: publish ran before connect completed, or during a rejoin.
3. **Media did not start flowing.** The error name is about ICE or the peer connection
   (`OT_ICE_WORKFLOW_FAILED`, `OT_CREATE_PEER_CONNECTION_FAILED`, `OT_SET_REMOTE_DESCRIPTION_FAILED`), or a
   publish timeout. Signaling works but media cannot get through:
   - Check the media path (`diagnostics-web.js` `iceSummary()`): no selected pair means ICE never connected.
   - Test relay-only in the minimal repro. If relay-only works and default fails, UDP is blocked in a way that
     breaks direct paths; if relay-only also fails, TURN on 443 is blocked too.
   - Run the network test from the same network.
4. **Known browser issues.** iOS Safari and iOS web views had publish failures fixed in specific releases
   (known issues → Publishing).
5. **App-side.** The app destroys or re-creates the publisher while publishing, publishes twice, or retries in
   a loop on top of the SDK's own retry (2.36.0+).

A failure that is 0% on one Application ID and high on another, same browsers, is configuration, not code:
compare the two Application IDs first.

## 3. Cannot subscribe, or remote video is black or frozen

1. **Timeouts on one browser.** Safari 26 subscription timeouts (errors 1501, 1554) were fixed in 2.35.3.
2. **Media path.** Same as publish step 3, from the subscriber's side.
3. **Autoplay.** `audioBlocked`, or the subscriber never starts on Safari or mobile: autoplay policy. Use the
   SDK's unblock-audio call from a user gesture. 2.35.2 fixed a case where blocked autoplay failed the subscribe.
4. **1:1 only.** If it fails in 1:1 calls and works with three people, suspect the peer-to-peer path that
   adaptive media routing uses for 1:1: firewall rules for peer-to-peer media, or AMR fixes in 2.32.x–2.35.3.
5. **App-side.** The tile was removed on a transient `disconnected`; two subscribers for one stream; the app
   kept a reference to a media stream that was replaced during a media path change.
6. **Codec.** `videoDisabled` with reason `codecNotSupported`: the subscriber cannot decode the publisher's
   codec. Check the project's codec preference.

## 4. Drops, reconnect loops, calls ending

1. **Read the disconnect reason** on `sessionDisconnected` and `connectionDestroyed`: `clientDisconnected`,
   `forceDisconnected`, `networkDisconnected`, `serverRotation`, `mediaIdle`.
2. **`serverRotation`.** Session migration is off. Enable it (`vonage-video-api-reconnection`).
3. **Never-ending reconnecting.** Known issue fixed in 2.34.3 / 2.35.2. Upgrade first.
4. **Drops a few seconds into reconnecting.** An app timer ends the call while the SDK is still reconnecting.
   Read every timer near the reconnecting handler.
5. **Drops for one customer only.** Their network: proxy, TLS inspection, idle timeouts on long-lived
   WebSockets. See `vonage-video-api-enterprise-network`.
6. **Drops at the same time for everyone in many sessions.** Platform-side or server rotation: check the
   Vonage status page and the session monitoring callbacks, then open a ticket with session IDs.

## 5. Poor quality

1. Network condition and video quality events, and the `qualityLimitationReason` in publisher statistics
   (`bandwidth`, `cpu`, `other`): is it the network or the device?
2. `cpuPerformanceChanged` on the session: device overloaded. Lower resolution, frame rate, or filters.
3. Relay over TCP or TLS (`iceSummary()` shows `relayProtocol: 'tcp'` or `'tls'`): works, but with more
   latency and less bandwidth. Opening UDP on the customer's network is the fix.
4. See `vonage-video-api-quality` for computing loss and bitrate correctly.

## 6. No audio, echo, or wrong device

1. `audioBlocked` (autoplay), muted publisher, or `subscribeToAudio(false)` left on from a previous call.
2. Audio input changed shortly after joining (fixed in 2.34.2).
3. Echo: two tabs of the same user in one session, or the user's speakers are picked up; check echo
   cancellation options were not disabled.

## When nothing above explains it

Run the minimal repro with the same SDK version, Application ID, options and browser.

- **Fails in the repro too:** platform, configuration or network. Open a support ticket with the bundle.
- **Works in the repro, fails in the app:** integration. Diff what the app does against the repro: options,
  order of calls, event handlers, teardown, timers. Read the app against the `vonage-video-api` and
  `vonage-video-api-reconnection` skills.
