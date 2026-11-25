# IP proxy

The IP proxy add-on routes the SDK's **non-media** traffic through a proxy you run: Video API calls, the
signaling WebSocket, and SDK logging. Media does not use it; see `turn-and-firewall.md`. The add-on must be
enabled for the Vonage project before the SDK option has any effect; ask Vonage to confirm it for every
Application ID that uses the proxy.

## How requests reach the proxy

The SDK prepends your proxy URL to each destination and keeps the destination host as the first path
segment. With the proxy at `https://vonage-proxy.example.com`, a logging request to
`https://hlg.tokbox.com/prod/logging/ClientEvent` becomes:

```
https://vonage-proxy.example.com/hlg.tokbox.com/prod/logging/ClientEvent
```

The proxy must take the host from the path, forward the rest of the path and the query string to that host
over TLS, and upgrade WebSocket requests. `assets/nginx-ip-proxy.conf` does this for nginx. Vonage also
links a minimal Node.js sample from the IP proxy guide.

## Setting it in the client

| Platform | Where |
|---|---|
| Web | `OT.setProxyUrl('https://vonage-proxy.example.com')` **before any other SDK call** |
| Android | `setProxyUrl(...)` on the `Session.Builder`, before `build()` |
| iOS | `proxyURL` on `OTSessionSettings`, passed when creating the session |
| React Native | `proxyUrl` in the `OTSession` `options` prop |
| Windows, macOS, Linux | The session builder or session settings; see the IP proxy guide |

On the web, "before any other SDK call" is literal. If the app calls `OT.initPublisher`, `OT.getDevices`,
`OT.checkSystemRequirements`, or starts the network test before `setProxyUrl`, the requests those calls make
go direct, and on a network that only allows the proxy, they fail. Call it once, at SDK load, before
anything else. Use `https:` URLs.

## Proxy requirements

- **Valid TLS certificate** trusted by the browsers and devices that connect. Self-signed certificates fail.
- **WebSocket upgrade** (`Upgrade` and `Connection` headers forwarded, HTTP/1.1 upstream).
- **Long idle timeouts.** The signaling WebSocket stays open for the whole call and can be quiet for a
  while. Proxy and load-balancer idle timeouts (nginx defaults to 60 s; many cloud load balancers to 60 s
  too) close it, the SDK sees a network drop and reconnects, and users see repeated "reconnecting". Set
  timeouts longer than the longest call, on **every** hop: proxy, load balancer, firewall.
- **No buffering** of streamed responses.
- **SNI and certificate verification** towards Vonage hosts.
- **Allow only Vonage domains** (`*.opentok.com`, `*.tokbox.com`, `*.vonage.com`). A proxy that forwards to
  any host in the path is an open proxy.
- **Restrict who can use it.** Vonage recommends that only your clients can reach the proxy, for example by
  network ACLs or by placing it behind your firewall.
- **Capacity.** Every client holds a WebSocket for the length of its call. Size connection limits for peak
  concurrent participants, not requests per second.

## Location

The proxy's location affects which Vonage data centre the session lands in. If clients connect from a
region other than the proxy's and you do not use configurable TURN, set the location hint when your server
creates sessions.

## Common mistakes

- `setProxyUrl` called after another SDK call, so part of the traffic goes direct.
- WebSocket upgrade not configured: connect fails, or falls back and is slow.
- Idle timeout left at the default: calls "reconnect" every minute or so on quiet sessions.
- Only some environments use the proxy (for example production web, but not the mobile apps, or not the
  network test page).
- Expecting the proxy to carry media. It does not: without configurable TURN or an open path for media, the
  call connects and then has no audio or video.
- Assuming the add-on is enabled because the code sets the URL. Confirm it per Application ID.
