# Go-live checklist

Each check has an ID. The report refers to checks by ID, so never rename or reuse one. For each check:
what to look at, and how to decide. Results are `pass`, `risk`, `fail` or `confirm` (see `SKILL.md`).

**Platform.** Every check applies to Vonage Video and OpenTok projects alike (scanner `platform`). Where a
check says **Application ID**, read it as the project's identifier on its platform: the Application ID on
Vonage Video, the project API key on OpenTok. Where it says **Vonage Dashboard**, read the OpenTok account
portal for an OpenTok project. Being on OpenTok is not itself a finding.

## A. SDK and companion libraries

**A1 — Client SDK version.** Find the version that actually ships: the lockfile entry (scanner
`packages[].locked`), or the version in a CDN URL. Compare it with `known-issues-web.md`.
- fail: the version is below an entry whose symptom matches the app's targets (for example, iOS Safari is a
  target and the version predates the iOS publish fix).
- risk: below the recommended minimum, but no listed issue matches the targets.
- risk: CDN URL with no version (it serves the latest 2.x and changes without a deploy), or no lockfile.
- pass: at or above the recommended minimum, pinned.

**A2 — One SDK, one version.** More than one copy of the client SDK in the bundle (two package names,
or a package plus a CDN tag) means two `OT` globals and unpredictable behaviour.
- fail: two copies. pass: one.

**A3 — Network test library.** If the app runs a pre-call test, check the package and major version in
`known-issues-web.md`.
- fail: the package does not match the platform (`opentok-network-test-js` takes an API key,
  `@vonage/video-client-network-test` an Application ID).
- risk: an older major version, or a version that needs a newer client SDK than the app ships.
- risk: the test reuses the call's session ID. The test needs its own routed session.
- pass: current major, own session. Not used: write `n/a`, and add a recommendation if the app serves
  users on corporate networks.

**A4 — Obsolete code.** Screen-sharing extension registration, or other deprecated calls the scanner lists.
API-key credentials on an OpenTok project are not obsolete code (see A6).
- risk if present. These rarely break on their own but mark code nobody has reviewed recently.

**A5 — Leftover provider code.** Files that still use Twilio and Vonage together (scanner `mixedFiles`).
- risk: both SDKs in the same file make it impossible to tell a platform issue from an integration issue.
  Recommend one adapter boundary behind a feature flag, so each call uses exactly one provider.
- fail: both SDKs can be active in the same call.

**A6 — One platform per call path.** The scanner's `platform`: `detected` comes from `evidence` (what the
server SDK is constructed with, `OPENTOK_`/`TOKBOX_` variables, Vonage token generation); `hints` (package and
generic variable names) only decide it when there is no evidence, and `basis` says so. Read the code they point
at before writing a result: the `opentok` Node.js package also runs on Vonage credentials, and names like
`API_KEY` belong to other services too.
- pass: every piece is on one platform (`vonage` or `opentok`).
- fail: one call path mixes them, for example tokens from an OpenTok server SDK and an Application ID on the
  client. The client cannot connect.
- risk: both platforms are present behind a deliberate switch (a migration in progress). Check that each
  session is created, tokened and joined on one platform, and that the platform is stored with the session.

## B. Session behaviour

**B1 — Session migration.** Look for the session migration option in session initialisation.
- pass: enabled on every client that joins sessions.
- risk: not enabled. Server rotation will then disconnect clients, and the app must detect it and rejoin.
  Recommend enabling it (SDK 2.30.0+, generally available from 2.31.0).

**B2 — Reconnection handling.** Read the handlers for reconnecting, reconnected and disconnected. Check
them against `vonage-video-api-reconnection`.
- fail: the call is torn down, or subscribers removed, on reconnecting.
- fail: the app runs its own timer that disconnects or re-joins while the SDK is still reconnecting
  (scanner `reconnectTimerCandidates`; read each one).
- risk: no reconnecting indicator, or no handling of the disconnect reason.
- pass: reconnecting is transient in the UI; only the disconnected event ends the call; rejoin, if any,
  happens after that event.

**B3 — Publish failure handling.** Read the publish error path.
- fail: a failed publish leaves the UI claiming to publish, or retries in a tight loop.
- risk: the app retries on its own while running SDK 2.36.0+, which retries recoverable publish errors
  itself. Two retry loops stack.
- pass: one retry policy, bounded, with the error code logged.

**B4 — Error codes are logged.** Errors from connect, publish and subscribe, and the session `exception`
event, are logged with their numeric code and the session and connection IDs.
- risk if codes are swallowed or replaced by a generic message. Diagnosis then starts from nothing.

## C. Environment parity

**C1 — Which Application ID was tested.** Find the variable names that hold each environment's
Application ID (scanner `credentialVars`). Ask which one each test run used.
- fail: production traffic will run on an Application ID that has never carried a test call.
- pass: the test matrix (E) ran on the production Application ID.

**C2 — Settings you can compare yourself.** In the Vonage Dashboard, compare what it shows for each
Application ID: Video capability enabled, callback URLs (session monitoring, archives), and any video
settings shown for the application or account, such as codec preference.
- risk if they differ and nobody decided that on purpose. pass if they match or differ by design.

**C3 — Settings only Vonage can confirm.** Some project settings that change media behaviour are not
shown to customers, for example how adaptive media routing is applied, and which add-ons (IP proxy,
configurable TURN, allowed IP list, EU proxy) are enabled.
- confirm: fill in `support-request-template.md` and ask the user to send it. Do not guess the answer.
- pass only after Vonage confirms the two Application IDs match, or the user has the answer in writing.

**C4 — Media mode and session creation.** Read the server code that creates sessions: routed or relayed,
location hint, archive mode, encryption. Compare staging and production config.
- risk if production creates sessions differently from staging.

## D. Network

**D1 — Firewall and CSP.** If the app sets a Content Security Policy, it must allow the SDK origin and
Vonage signaling and media (see `vonage-video-api-enterprise-network`). Corporate users need the allowed
domains and ports open.
- fail: the CSP blocks the SDK origin or `wss:` to Vonage. risk: no list of requirements given to
  customers who run restricted networks.

**D2 — Proxy and TURN.** If the scanner finds an IP proxy URL or custom ICE configuration, check them with
`vonage-video-api-enterprise-network`.
- fail: the proxy URL is set after other SDK calls, or is plain `http:`.
- confirm: the add-on is enabled for the production Application ID (C3).

**D3 — Pre-call test in the product.** For users on unknown networks, a pre-call connectivity and quality
test catches blocked networks before the call.
- risk if users join from corporate or healthcare networks and there is no pre-call test.

## E. Test matrix

Run on the **production Application ID**, with the SDK version that will ship.

**E1 — Browsers and devices.** Every target browser and OS version, including mobile Safari and in-app web
views (WKWebView, Capacitor, Android WebView) if the app runs in them.

**E2 — Call shapes.** 1:1 (media can go peer-to-peer under AMR) and 3+ participants (routed). If the app
records, test with archiving on: it moves a 1:1 call to the Media Router mid-call.

**E3 — Network conditions.** Turn the network off for 10 seconds and back on: the call must recover with
no user action. Leave it off: the app must end the call cleanly. Test on a restricted network that only
allows TCP 443 if users are on corporate networks.

**E4 — Server rotation.** With session migration on, trigger a migration of a test session with the
Migrate Session REST API and check the call continues. Without it, check the app rejoins.

**E5 — Duration and load.** At least one call longer than the longest expected real call, and a run at
expected peak concurrency.

For each, record the result as pass / fail with the date and who ran it. Any untested row is `confirm`.

## F. Tokens and server

**F1 — Tokens are server-side only.** No private key, secret or token generation in client code.
- fail if present.

**F2 — Token expiry and role.** Expiry covers the longest call plus reconnection, and the role matches the
user type. Tokens are re-issued for each join, not cached across calls.
- risk: expiry shorter than the longest call; a rejoin after server rotation or a network drop then fails.

**F3 — Secret storage.** The private key (Vonage Video) or API secret (OpenTok) comes from a secret manager
or environment variable, per environment, and is not in the repo.

## G. Observability

**G1 — IDs are logged.** For each call: Application ID or API key (not secret), session ID, own connection ID,
stream IDs, SDK version, browser and OS. Without them, Vonage cannot look up the call.

**G2 — Reconnection and quality events are logged**: reconnecting, reconnected, disconnected with reason,
publisher and subscriber network condition changes.

**G3 — Users can report an issue.** A way to capture a client-side report ID (for example the SDK's
report-issue call) attached to a support ticket.

**G4 — Someone watches launch.** Dashboards or alerts on publish failure rate, join failure rate and
reconnect rate, split by browser.

## H. Rollout

**H1 — Staged rollout.** Traffic moves in steps (for example 1%, 10%, 50%, 100%), not all at once.

**H2 — Rollback.** A flag or config switch moves traffic back to the previous path without a deploy, and
someone has tested it.

**H3 — Stop criteria.** Written thresholds that trigger rollback, split by browser (for example publish
failures above 2% on any browser for 15 minutes).

**H4 — Support contacts.** The team knows how to open a Vonage support ticket and what to attach (G1).
