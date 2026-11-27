# Known issues — Vonage Video API Web SDK

Issues fixed in public releases of the web client SDK (`@vonage/client-sdk-video`, also loaded from the
CDN as `opentok.js`). OpenTok projects' `@opentok/client` is published with the same version numbers and the
same build, so every row applies to it too. Each row names the symptom and the versions whose public release notes list the fix.
Use it to decide whether the version an app ships is exposed to a problem on its target browsers.

Sources: the [current release notes](https://developer.vonage.com/en/video/client-sdk/javascript/release-notes)
(2.34.3 and later) and the [older release notes](https://tokbox.com/developer/sdks/js/release-notes.html)
(2.33 and earlier, under "Fixed issues"). Last checked against 2.36.0 (November 2026). When re-checking,
update this line and add rows; never remove a row while supported apps may still ship that version.

## Recommended version

- **Use the latest 2.36.x.** It includes every fix below, the built-in publish retry, and the stop-on-
  unrecoverable-error reconnection change.
- **Minimum for production: 2.35.3.** It includes the reconnection loop fix, the Safari 26 subscribe
  timeout fix, and the AMR subscriber state fixes.
- **Locked to 2.34:** at least 2.34.3, which has the reconnection loop fix. It does not have the Safari 26
  and AMR fixes from 2.35.3.
- **Older lines (2.29–2.33):** plan an upgrade before go-live. Their last patch releases fix some issues
  below, but none has the reconnection loop fix.

Before recommending an upgrade, read the release notes between the installed and the target version for
behaviour changes the app depends on.

## Fixed issues by area

A "Fixed in" list with several versions means the fix was released on each of those minor lines. Any
later minor line released after the fix also has it, unless the row says otherwise.

### Publishing

| Symptom | Fixed in | Most exposed |
|---|---|---|
| Publishers sometimes cannot publish because of audio capture issues, especially in Safari on iOS | 2.29.6, 2.30.6, 2.31.2 | iOS Safari, iOS web views |
| In some cases, publishers are unable to publish | 2.30.7, 2.31.2, 2.32.0 | All |
| Switching audio input shortly after joining (for example connecting Bluetooth headphones) could cause complete audio loss for others once the session became routed | 2.34.2 | All, with device switching |
| Publish failures had to be retried by the app; the SDK now retries recoverable publish errors itself (`maxPublishTimeout`, `onRetry`, `fallbackOnPartialPermission`) | 2.36.0 (feature) | All |

### Reconnection and server rotation

| Symptom | Fixed in | Most exposed |
|---|---|---|
| Subscribers could not subscribe after an automatic session migration | 2.31.0 | Apps with session migration on |
| Publishers and subscribers could not publish or subscribe after an automatic session migration | 2.32.0 | Apps with session migration on |
| A mismatch between the client reconnection timeout and the server's grace window prevented reliable reconnects and could produce an incorrect sequence of events | 2.32.1 | All |
| Unnecessary connection resets during network recovery | 2.34.0 | All |
| The reconnection timeout window was reset on every transport reconnection, so a client could get stuck in an infinite reconnection cycle | 2.34.3, 2.35.2 | Unstable networks, mobile |
| When the server rejected a reconnection with an unrecoverable error, the client kept retrying until the timeout | 2.36.0 | All |

### Adaptive media routing (AMR)

| Symptom | Fixed in | Most exposed |
|---|---|---|
| In some cases, subscribers did not receive video when AMR was used | 2.32.0 | 1:1 calls in routed sessions |
| Eligible 1:1 routed sessions went through the Media Router unnecessarily | 2.32.1 | 1:1 calls |
| A subscriber emitted `disconnected` without a later `connected` after the connection recovered | 2.35.3 | 1:1 calls in routed sessions |
| A subscriber missed `connected` after AMR recovered from a peer-to-peer disconnect and moved back to routed | 2.35.3 | 1:1 calls |
| Video stayed disabled after audio fallback and an AMR transition | 2.35.3 | Poor networks |

### Subscribing and playback

| Symptom | Fixed in | Most exposed |
|---|---|---|
| Subscription timeouts on Safari 26 (errors 1501 and 1554) | 2.35.3 | Safari 26 |
| A subscriber failed to start when the browser's autoplay policy blocked playback; it now continues with muted audio | 2.35.2 | Safari, mobile browsers |
| A black flicker shortly after subscribing | 2.29.5, 2.30.1, 2.30.4; 2.35.2 (Safari, 1:1 calls) | Chromium; Safari 1:1 |
| Subscriber video froze in some cases | 2.30.5 | All |
| Single Peer Connection did not work in Chrome 140 or newer, and subscribers sometimes could not subscribe with it | 2.30.7, 2.31.2, 2.32.0 | Apps with Single Peer Connection on |

### Connecting

| Symptom | Fixed in | Most exposed |
|---|---|---|
| Sessions sometimes could not connect because of wrong credentials | 2.29.6, 2.30.6, 2.31.1 | All |
| End-to-end encryption did not work on pages whose CSP omitted `'unsafe-eval'` | 2.30.0 | Apps with E2EE and a strict CSP |
| Applications in an Android Chrome WebView could not run the pre-call test or join | 2.34.2 | Android WebView |

### Statistics and diagnostics

| Symptom | Fixed in | Most exposed |
|---|---|---|
| Reading WebRTC statistics threw a `TypeError` in iOS WKWebView and Capacitor apps, breaking stats and network tests | 2.34.3, 2.35.2 | iOS web views, Capacitor |
| Reading WebRTC statistics failed in some other browsers and web views | 2.36.0 | Web views |
| QoS candidate type fields reported the last ICE candidate instead of the selected one | 2.34.3, 2.35.2 | Anyone diagnosing TURN vs direct |
| Packet loss was calculated incorrectly, and audio fallback did not fire in some cases | 2.34.0 | All |

### Memory

| Symptom | Fixed in | Most exposed |
|---|---|---|
| Memory leak in the signaling WebSocket handling | 2.33.0 | Long sessions |
| Memory leak in long-running sessions with several participants | 2.33.1 | Long sessions |
| Memory leaks when publishers were repeatedly created and destroyed | 2.36.0 | Apps that re-create publishers |

## API availability

| Capability | Since |
|---|---|
| Promise forms of connect, publish and subscribe (`.promise`) | 2.35.1 |
| Session migration (opt-in per client) | 2.30.0; generally available in 2.31.0 |
| Adaptive media routing in routed sessions | 2.24.7 |
| Built-in publish retry | 2.36.0 |

## Companion libraries

| Library | Current | Notes |
|---|---|---|
| Network test: `@vonage/video-client-network-test` (Vonage Video) or `opentok-network-test-js` (OpenTok) | 5.x | Two packages with the same version numbers but different configuration: the Vonage one takes `applicationId`, the OpenTok one `apiKey`. Use the one that matches the project's platform. Both need client SDK 2.35 or later (2.35.1 for promise forms). 3.x (2023–2025) and 4.x are older major versions: upgrade, and re-check the constructor and result fields against the README. The test needs its own routed session and a token with publish rights, not the call's session. `testQuality` is not supported in Firefox. |
| Screen-sharing extension (`registerScreenSharingExtension`) | Not needed | Only very old Chrome and Opera versions needed an extension. Remove it. |
| Server SDK for Node: `@vonage/video` (Vonage Video) or `opentok` (OpenTok) | latest | `@vonage/video` uses an Application ID and private key; `opentok` uses an API key and secret. Check the one the project's platform uses; do not recommend switching as a readiness fix. |

Check current versions with `npm view <package> version` rather than trusting this table.

## Loading from a CDN

`https://video.standard.vonage.com/v2/js/opentok.min.js` serves the latest 2.x. The version can change
without a deploy, so what you tested may not be what users load. To pin, load a versioned file, for example
`https://unpkg.com/@vonage/client-sdk-video@<version>/dist/js/opentok.min.js`, or bundle the npm package.
