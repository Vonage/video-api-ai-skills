---
name: vonage-video-api-enterprise-network
description: Set up and verify Vonage Video for restrictive and enterprise networks — firewall allow lists, the IP proxy add-on (including an nginx reverse proxy), configurable TURN and relay-only media, the allowed IP list, and the network requirements document customers' IT teams need. Includes tests that prove all signaling goes through the proxy, media takes the expected path, and long calls survive proxy timeouts. Use when users are behind corporate firewalls, proxies or VPNs, when calls fail or keep reconnecting only on some customers' networks, or when a security team requires all traffic to go through approved egress.
compatibility: Concepts apply to every platform. Code examples, the sample proxy and the verification steps target web clients; mobile clients use the same add-ons with platform-specific settings.
metadata:
  author: vonage
  version: "0.1.0"
  product: video
  platforms: web
  docs: https://developer.vonage.com/en/video/guides/ip-proxy
---
# Vonage Video — Enterprise and Restrictive Networks

> Assumes the `vonage-video-api` base skill. Works with `vonage-video-api-diagnostics` (media path and evidence) and
> `vonage-video-api-reconnection` (what a dropped signaling connection looks like).
>
> Works the same for Vonage Video and OpenTok projects. Wherever this skill or its references say
> **Application ID**, an OpenTok project uses its API key; the allowed domains already cover both.

## The model

A Vonage Video client sends two kinds of traffic, and they leave the network differently:

- **Signaling and API traffic**: HTTPS and one long-lived secure WebSocket on TCP 443, to Vonage domains.
  The **IP proxy** add-on can route all of it through a proxy you run.
- **Media**: WebRTC, UDP preferred, to Vonage media servers, TURN servers, or directly to the other
  participant in 1:1 calls under adaptive media routing. It never goes through the IP proxy. **TURN** relays
  it when direct paths are blocked: Vonage's TURN servers by default, or yours with the **configurable TURN**
  add-on.

Most enterprise failures come from treating these as one thing: a proxy that carries signaling while
media has no path out, a firewall that allows 443 to the API but closes the WebSocket after a minute, or a
proxy set up for some SDK calls but not the ones that run first.

## Rules

- **Do not change network infrastructure.** Write configuration and documents; the user's network team
  applies them.
- **Add-ons are per project.** IP proxy, configurable TURN and the allowed IP list only work when Vonage has
  enabled them for the Application ID in use. Code that sets the option is not proof. Ask the user to confirm
  with Vonage for every environment.
- **Never put TURN credentials or proxy secrets in client code that ships to the public** unless they are
  short-lived and issued per user by your server.
- **Prove, don't assume.** Each property in `references/verify.md` has a test. Report results, not intentions.

## Files

- `references/turn-and-firewall.md`: what must be allowed out, TURN options, the allowed IP list, and a table
  for choosing a setup.
- `references/ip-proxy.md`: how the IP proxy works, client settings per platform, proxy requirements, and
  common mistakes.
- `references/verify.md`: tests for proxy coverage, long-call stability, media path, restrictive networks,
  and per-environment configuration.
- `assets/nginx-ip-proxy.conf`: an nginx starting point for the IP proxy (Vonage domains only, WebSocket
  upgrade, long timeouts, TLS verification). Validate with `nginx -t` and the tests before use.
- `assets/network-requirements-template.md`: the page to give customers' IT teams.

## Workflow

1. **Understand the constraint.** Who is restricted: your own users' devices on networks you control, or
   your customers' end users on networks you don't? What is required: allow lists only, all traffic through
   approved egress, media kept on your network, IP-based rules? What fails today, and where? If the trigger
   is a failure, start with `vonage-video-api-diagnostics` to get the media path and events first.
2. **Choose the setup** with the table in `references/turn-and-firewall.md`. Name the add-ons it needs.
3. **Read the client code.** Find where the SDK loads and the first SDK call, session options (ICE config,
   allowed IP list), proxy URL, and any pre-call test. For web apps, the `vonage-video-api-go-live` scanner lists
   `proxy-url`, `ice-config` and `ip-allowlist` lines. Check:
   - The proxy URL is set before any other SDK call, on every client type and page (including the pre-call
     test).
   - ICE options match the chosen setup, and custom TURN credentials come from the server.
4. **Write the configuration.** Proxy config from `assets/nginx-ip-proxy.conf` and `references/ip-proxy.md`;
   TURN and session options from `references/turn-and-firewall.md`. Change application code only with the
   user's approval.
5. **Verify** with every applicable section of `references/verify.md`.
6. **Document** for customers with `assets/network-requirements-template.md`.
7. **Report**: the setup, what was changed, each verify test with its result, and open items (add-on
   confirmations, network changes the user's team must make).

## Mistakes to avoid

- **Setting the proxy URL after another SDK call**, so the first requests go direct and fail on locked-down
  networks.
- **Expecting the IP proxy to carry media.** Calls connect and then have no audio or video.
- **Default idle timeouts** on the proxy, load balancer or firewall, which close the signaling WebSocket on
  quiet calls and cause regular reconnects.
- **An open proxy** that forwards to any host in the path.
- **Self-signed certificates** on the proxy.
- **Forcing relay everywhere** to fix one customer's network, which lowers quality for everyone. Scope it, or
  let ICE choose.
- **Several TURN servers of the same type for load balancing**; the client can switch between them mid-call.
- **Testing only on the office network** instead of under the restrictive profiles customers run.
- **Assuming an add-on is enabled in production** because it works in staging.
- **Copying IP address lists** from third-party pages instead of using the allowed IP list add-on.

## Related skills

- `vonage-video-api-diagnostics` — the media path summary, minimal repro, and support bundle.
- `vonage-video-api-go-live` — readiness checks, including network items and Application ID parity.
- `vonage-video-api-reconnection` — why an idle-timeout drop shows up as reconnecting.

## References

- IP proxy: https://developer.vonage.com/en/video/guides/ip-proxy
- Configurable TURN servers: https://developer.vonage.com/en/video/guides/configurable-turn-servers
- Allowed IP list: https://developer.vonage.com/en/video/guides/ip-addresses
- Network connectivity requirements: https://api.support.vonage.com/hc/en-us/articles/11117874324508
- Network test library: https://github.com/Vonage/vonage-video-api-network-test
- Pre-call test: https://tools.vonage.com/video/precall/
