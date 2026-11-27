# Network requirements for <Product> video calls

<!--
  Template from the vonage-video-api-enterprise-network skill. Fill it in for your product and give it to your
  customers' IT and security teams. Keep the link to Vonage's connectivity article: its domain and port
  list is the source of truth and can change. Delete the sections that do not apply to your setup.
-->

<Product> video calls run on the Vonage Video API. This page lists what your network must allow so that
calls connect and have good audio and video quality.

## Quick check

Before changing anything, run the pre-call test from an affected computer: <link to your pre-call test page,
or https://tools.vonage.com/video/precall/>. If it passes, the network is ready.

## Required

1. **HTTPS and secure WebSockets (TCP 443)** to the Vonage domains listed in
   [Vonage Video network connectivity requirements](https://api.support.vonage.com/hc/en-us/articles/11117874324508):
   `*.tokbox.com`, `*.opentok.com`, `*.vonage.com`.
2. **No TLS inspection** of traffic to those domains. Inspection breaks or delays the real-time connection.
3. **Web proxies** (if used) must allow `CONNECT` to those domains on port 443, and must not close idle
   connections during a call (calls can last <longest call length>).

## Strongly recommended

4. **Outbound UDP** to the media ports in the Vonage article. Without UDP, calls still work over TCP 443, but
   take longer to connect and have lower audio and video quality.
5. **Idle timeouts** on firewalls and NAT longer than <longest call length> for TCP connections to the
   domains above.

<!-- Include if you use the IP proxy add-on -->
## Proxy
Signaling traffic from <Product> goes through <proxy host> on TCP 443. Allow that host instead of the Vonage
domains in step 1. Media still needs step 4, or the TURN servers below.

<!-- Include if you use configurable TURN -->
## Media relay (TURN)
Media that cannot flow directly is relayed through <TURN hosts> on <UDP 3478 / TCP 443 TLS>. Allow outbound
traffic to these hosts and ports.

<!-- Include if you use the allowed IP list add-on -->
## IP addresses
If your firewall needs IP addresses instead of domains, contact <your support contact> for the current Vonage
address list for your account. Do not hard-code lists copied from elsewhere: they change.

## If calls still fail

Send <your support contact> the time of the failed call (with time zone), the pre-call test result, and, if
possible, a "Report a problem" ID from the call screen.
