# TURN, firewalls and allow lists

## What has to get out of the network

| Traffic | Goes to | Transport | Can be proxied? |
|---|---|---|---|
| SDK load (if from CDN), API calls, logging | Vonage domains | HTTPS, TCP 443 | Yes, IP proxy add-on |
| Signaling | Vonage domains | Secure WebSocket, TCP 443 | Yes, IP proxy add-on |
| Media | Vonage media servers, TURN servers, or the other peer (adaptive media routing makes 1:1 calls peer-to-peer) | UDP preferred; TCP or TLS on 443 through TURN as fallback | No. Use TURN |

Vonage's [network connectivity requirements](https://api.support.vonage.com/hc/en-us/articles/11117874324508)
list the domains to allow (`*.tokbox.com`, `*.opentok.com`, and on the unified environment `*.vonage.com`)
and the ports. Use that article as the source of truth and link to it from anything you give customers.

Key points for network teams:

- **Allow UDP outbound.** Media works over TCP 443, but with longer connection times and lower quality. The
  client always tries UDP first, so expect to see UDP attempts even where it is blocked.
- **Exempt Vonage domains from TLS inspection.** Inspection of the signaling WebSocket and TURN-over-TLS
  traffic breaks or slows connections.
- **Explicit web proxies** must allow `CONNECT` to Vonage domains on 443 for WebSockets.
- **Idle timeouts** on firewalls and NAT for long-lived TCP connections must exceed the longest call.
- **Fixed IP addresses.** If a firewall only accepts IP rules, the **allowed IP list** add-on (part of the
  enterprise environment) gives a list of Vonage server addresses. Clients must enable it in the session
  options (`ipWhitelist: true` on the web).

## TURN

TURN relays media when a direct path is blocked. Vonage runs TURN servers and the SDK uses them
automatically. The **configurable TURN** add-on lets you add your own TURN servers, or use only yours.

Web session options (`iceConfig` in `OT.initSession` options):

| Option | Values | Use |
|---|---|---|
| `transportPolicy` | `'all'` (default), `'relay'` | `'relay'` forces all media through TURN. Use it to test a restrictive network, or when policy forbids direct media |
| `includeServers` | `'all'` (default), `'custom'` | `'custom'` uses only your TURN servers (needs the add-on) |
| `customServers` | `[{ urls, username, credential }]` | Your TURN servers (needs the add-on). Update credentials with `session.setIceConfig()` |

To keep media inside your own network, use `includeServers: 'custom'`, `transportPolicy: 'relay'`, and your
servers in `customServers`. Other platforms have the same three settings under different names; see the
configurable TURN guide.

Things that surprise teams:

- **ICE chooses the path, not the list order.** UDP relay candidates are preferred over TCP; a direct UDP path
  to the media server beats TURN unless `transportPolicy` is `'relay'`.
- **Offer `turns:` on 443** in `customServers` for networks that only allow TCP 443 with TLS.
- **Don't list several TURN servers of the same type for load balancing.** The client may switch between
  them mid-call. Ask Vonage about load balancing.
- **A TURN server crash** disconnects the media; the client tries an ICE restart.
- **Relay-only in relayed sessions:** a client that always uses TURN cannot subscribe to its own stream.
- **TURN cannot decrypt media.**
- Test a TURN server on its own first: the Trickle ICE test page in a browser, or `turnutils_uclient` from
  coturn.

## Choosing a setup

| Situation | Setup |
|---|---|
| Users on ordinary networks | Nothing special. Publish the network requirements for users who ask |
| End users on corporate networks you don't control (ISV, telehealth, B2B) | Give their IT the requirements (`assets/network-requirements-template.md`); add a pre-call test; collect the media path in diagnostics |
| Firewall allows only TCP 443 to approved hosts | Allow list for Vonage domains, TURN over TLS on 443; expect lower quality |
| All web traffic must go through your own egress | IP proxy add-on for signaling, plus configurable TURN for media |
| Media must stay on your network | Configurable TURN with `includeServers: 'custom'` and `transportPolicy: 'relay'` |
| Firewall needs IP addresses, not domains | Allowed IP list add-on |

Every add-on must be enabled for each Application ID that uses it. Confirm with Vonage before relying on it
in production.
