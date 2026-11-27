# Vonage Video API SDK skills

General Vonage Video API SDK usage: the conceptual model, lifecycle, and the failure modes AI tools
most often produce. `vonage-video-api` is the base skill; every other `vonage-video-api-*` skill assumes it.

Rule for this group: **no code, package names or method signatures.** If a sentence would change
depending on the SDK language, it does not belong in a skill here — point the agent at the SDK
documentation instead.

Exception: account and setup tooling that is the same for every SDK language, such as Vonage
Dashboard steps, Vonage CLI commands, REST hosts and auth headers, and bundled checking scripts, may
appear in setup skills like `vonage-video-api-account-setup` and `opentok-credentials`.

Exception: telling the two platforms apart. The same Video API runs on Vonage Video (Application
ID + private key) and on OpenTok (API key + API secret). An agent can only tell which one a project
uses from its packages, so `vonage-video-api/references/platforms.md` may list the package names of
every server and client SDK, for every language, side by side. It lists names only: no code and no
method signatures.

## Both platforms

Every SDK skill must work in a project on either platform. The client SDK behaves the same on both,
so most skills need nothing extra. A skill that touches credentials, tokens, session creation, REST
calls or the account must follow the base skill's "Which Platform the Project Is On" rule: keep an
existing project on its platform, and use Vonage Video for new projects.
