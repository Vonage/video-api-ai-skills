# Support request: configuration parity

Fill this in when checklist item C3 is `confirm`. The user sends it to Vonage support from their own
account; the agent never sends it. Use Application IDs, which are not secret. On an OpenTok project, use the
project API keys instead, which are not secret either. Never include private keys, tokens, or API secrets.

```markdown
Subject: Please confirm Video configuration parity before production launch (<launch date>)

Hello Vonage support,

We are launching <app name> on <launch date>. We tested on one Application ID and will run production
traffic on another. Please confirm whether the following Video settings are the same for both, and tell us
the value for each where they differ.

Tested (staging) Application ID: <id>
Production Application ID: <id>
Account / API key the applications belong to, if different: <account id>

1. Adaptive media routing (AMR): is it applied the same way to routed sessions on both applications?
2. Preferred video codec and any codec restrictions.
3. Add-ons enabled: IP proxy, configurable TURN, allowed IP list, EU proxy, end-to-end encryption, and any
   other add-on that changes how clients connect or route media.
4. Environment: are both applications on the same Vonage Video environment (standard or enterprise)?
5. Any other project-level setting that changes media routing, codec, or client connection behaviour, and
   that differs between the two.

Client SDKs and versions we ship: <for example web @vonage/client-sdk-video 2.36.0, iOS 2.x.y>
Call shapes: <1:1 / small group / large>, <routed or relayed sessions>, <archiving on or off>
Session migration enabled on clients: <yes / no>

Thank you.
```

Record the answer, its date, and who received it in the readiness report under C3. If Vonage reports a
difference, the user decides whether to align the settings or to re-run the test matrix on the production
Application ID. Either way, the test matrix (E) must run on the production Application ID before launch.
