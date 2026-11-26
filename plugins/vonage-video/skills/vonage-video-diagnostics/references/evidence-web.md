# Evidence — web

What to collect, how, and what it answers. Collect the cheapest first. None of it needs the app's source code
to leave the customer's machine.

## Identifiers (always)

Vonage can look up a call only by its identifiers. For each failing call record:

| Item | Where it comes from | Secret? |
|---|---|---|
| Application ID (Vonage Video) or API key (OpenTok) | Server config | No |
| Session ID | `session.sessionId` | No |
| Own connection ID | `session.connection.connectionId` after connect | No |
| Stream IDs | `publisher.stream.streamId`, `subscriber.stream.streamId` | No |
| Time window, with time zone | Client clock, in UTC | No |
| SDK version, browser, OS, device | Lockfile or CDN URL; `navigator.userAgent` | No |
| Token | Server | **Yes. Never collect or send it** |
| Private key | Server | **Yes. Never collect or send it** |

`assets/diagnostics-web.js` records these automatically (`bundle().ids`): the project identifier goes in
`applicationId` when it is a UUID and in `apiKey` otherwise (OpenTok).

## SDK events and errors

The order of events is the story of the call: connected → streams → reconnecting → reconnected or
disconnected with a reason. `diagnostics-web.js` keeps the last 500 events with timestamps, including every
`exception` event with its numeric code and title.

For more detail, raise the SDK log level for one test run (`OT.setLogLevel(OT.DEBUG)`, or the recorder's
`logLevel` option) and save the browser console. Leave it off in production: DEBUG is verbose.

## Client report ID

`OT.reportIssue()` files a client-side issue report with Vonage and returns a report ID that Vonage
support and Inspector can look up. Ask the user to press a "Report a problem" button right after a failure,
and put the ID in the support ticket. It does not include application code. `diagnostics-web.js` exposes it as `reportIssue()`.

## Media path (ICE)

The web SDK does not hand the app its `RTCPeerConnection` objects. It does expose each connection's
standard `RTCStatsReport`:

- `publisher.getRtcStatsReport()` resolves to an array of `{ rtcStatsReport, subscriberId?, connectionId? }`
  (one entry in routed sessions; one per subscriber in relayed sessions).
- `subscriber.getRtcStatsReport()` resolves to one `RTCStatsReport`.

From these, `diagnostics-web.js` `iceSummary()` reports, per publisher and subscriber, without IP addresses:

| Field | What it tells you |
|---|---|
| `iceState`, `dtlsState`, `pairState` | Did ICE and DTLS complete? No selected pair means media never connected |
| `local.candidateType` | `host` / `srflx` / `prflx`: direct. `relay`: through TURN |
| `local.relayProtocol` | `udp`: healthy relay. `tcp` / `tls`: UDP blocked, relay over 443; expect lower quality |
| `selectedPairChanges` | Many changes: the network path is unstable (Wi-Fi/cellular switching, NAT rebinding) |
| `currentRoundTripTime` | Latency of the path in seconds |

Read the full report yourself when you need more (codecs, per-track counters): it is the same standard
object browsers expose elsewhere.

### Browser tools

These see every peer connection in the tab, the SDK's included, without changing the app:

- **Chrome / Edge:** open `chrome://webrtc-internals` (or `edge://webrtc-internals`) in another tab
  **before** joining, reproduce, then use "Create a WebRTC-internals dump" to save it. Shows ICE candidate
  gathering, state transitions and SDP.
- **Firefox:** `about:webrtc`, then "Save page".
- **Safari:** Develop → enable WebRTC logging; read the Web Inspector console.

The dump can contain IP addresses. Let the user decide whether to share it.

### Do not wrap RTCPeerConnection

Replacing the browser's `RTCPeerConnection` constructor to observe the SDK's connections is not supported.
It can break with any SDK or browser update, and it runs inside every call in production. Use the statistics
reports and browser tools above. If a product needs deeper WebRTC access than these give, raise it with Vonage
as a feature request, describing the diagnosis it would enable.

## Network test

`@vonage/video-client-network-test` (5.x) checks, from the user's network, whether the client can connect
and what audio and video quality to expect. Run it from the failing network with its own routed test session
and a publisher token, not the call's session. A failed connectivity test points at the network; a passed
test with a failing call points at the app or configuration. The hosted
[pre-call test](https://tools.vonage.com/video/precall/) does the same without code.

## Vonage-side data

- **Inspector** (Vonage's session lookup tool; see the Vonage Video docs for where to open it for your
  account): per-stream quality and events for past sessions, by session ID. Note that adaptive media routing transitions can show short disconnection events there that are
  not real disconnections.
- **Session monitoring callbacks** (if configured): server-side connection and stream events, and the session
  notification sent before server rotation.
- **Support ticket**: send identifiers, time window and the report ID. Support can see platform logs you
  cannot.

## Network capture (last resort)

A HAR file (browser dev tools → Network → export) shows signaling requests and whether they went through a
proxy. It can contain tokens in request bodies and headers: redact or do not share it. Ask before collecting.
