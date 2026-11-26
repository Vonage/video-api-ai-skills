# Verifying the network setup

A proxy or TURN setup that "works" in a normal office often still leaks traffic around the proxy, or breaks
on a restrictive network. Prove each property with a test whose failure you can see. Record the results in
the report: who ran each test, when, where, and the outcome.

Tools: browser developer tools (Network tab), the proxy's access log, `chrome://webrtc-internals`, the
`vonage-video-api-diagnostics` skill's `diagnostics-web.js` (`iceSummary()`) and `minimal-repro.html`, and the
network test library.

## 1. All non-media traffic goes through the proxy

1. Open the app with developer tools, Network tab, "Preserve log" on. Load the page and join a call.
2. Filter by `tokbox`, `opentok` and `vonage`. Every request, including the WebSocket (`WS` filter), must go to
   the proxy host, with the Vonage host in the path. **Any request straight to a Vonage domain is a leak.**
   Note which SDK call made it: usually something ran before `setProxyUrl`.
3. In the proxy access log, find the same requests, including a `101` response for the WebSocket upgrade.
4. Strongest test: on a test machine, block direct access to Vonage domains (firewall rule, or point them at
   `0.0.0.0` in the hosts file), keep the proxy reachable, and join a call. If it connects, signaling is
   fully proxied. Media still needs its own path (step 3 below), so do this with TURN reachable.
5. Repeat on every client type that should use the proxy: web, mobile apps, web views, the pre-call test page.

## 2. The proxy keeps long calls up

1. Join a two-person call through the proxy, with both participants idle (muted, camera off), for longer
   than every idle timeout on the path (proxy, load balancer, firewall). An hour is a good default.
2. The call must show no reconnecting events (`diagnostics-web.js` events, or the app's logs). Reconnects at a
   regular interval point at an idle timeout.
3. Drop the network for 10 seconds mid-call: the call recovers through the proxy.

## 3. Media takes the expected path

1. Join a call and run `iceSummary()` (or open `chrome://webrtc-internals`).
2. Check `local.candidateType`:
   - Direct expected: `host`, `srflx` or `prflx`.
   - TURN expected (relay-only policy, or a restrictive network): `relay`. `relayProtocol` shows how it reaches
     TURN: `udp` (best), `tcp` or `tls` (443 only).
3. With custom TURN only (`includeServers: 'custom'`): in `chrome://webrtc-internals`, the selected local
   candidate's relay address must belong to your TURN server.
4. Test 1:1 and three-participant calls. Under adaptive media routing, 1:1 media can be peer-to-peer and group
   media goes to the Media Router; both paths must work on the target networks.

## 4. Restrictive networks work

Simulate what customers run, with a firewall on a test machine or network:

| Profile | Rules | Expected |
|---|---|---|
| TCP 443 only | Allow outbound TCP 443 only | Connects; media relayed over TCP or TLS; lower quality is normal |
| No UDP | Block outbound UDP | Same as above |
| Proxy only | Allow only the proxy and your TURN servers | Connects; signaling through the proxy; media through your TURN |
| TLS inspection | Route through an inspecting proxy without exemptions | Shows what customers see if they don't exempt Vonage; document it |

Run the network test (`@vonage/video-client-network-test` 5.x) under each profile too, and keep the results:
they are the evidence customers' IT teams ask for.

## 5. Configuration is enabled where it runs

For each Application ID (staging and production), confirm with Vonage that the add-ons in use (IP proxy,
configurable TURN, allowed IP list) are enabled. A setting enabled on staging only passes every test above
on staging and fails in production.
