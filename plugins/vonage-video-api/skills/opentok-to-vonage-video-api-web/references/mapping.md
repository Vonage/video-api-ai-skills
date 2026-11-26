# OpenTok → Vonage Video mapping

Every row has an ID and a status. `scripts/detect.mjs` tags each hit with the IDs below; plans, reports and
code comments refer to rows by ID, so never rename or reuse one.

Statuses: `direct` (swap as described), `decide` (the user chooses in the plan's Open decisions), `none` (no
code equivalent: remove the call and leave `// MIGRATION-GAP(<id>)`).

Node.js columns verified against `opentok@2.24.2` and `@vonage/video@1.32.1`. Other server languages have the
same concepts under their own names: look each call up in that language's Vonage Video API SDK reference. Never invent a
method.

## What changes and what does not

The client SDK is the same on both platforms: sessions, publishers, subscribers, events, signals and
reconnection do not change. A migration changes:

1. the server SDK and its credentials (API key + API secret → Application ID + private key);
2. the project identifier the server hands the client (API key → Application ID);
3. direct REST calls, callback configuration, and the network test package;
4. which sessions, archives and callbacks exist: they belong to the project that created them.

## Server: package and credentials

| ID | OpenTok | Vonage Video | Status | Notes |
|---|---|---|---|---|
| `server-package` | `opentok` package | `@vonage/video` (or `@vonage/server-sdk`, which includes it) | direct | Pin the exact version from the plan. Check `npm view @vonage/video engines` against the server's Node.js version. |
| `server-init` | `new OpenTok(apiKey, apiSecret)` | `new Video({ applicationId, privateKey })` | direct | `privateKey` is the key file path or its contents, from a secret store in production. `opentok` 2.21.0+ constructed with an Application ID and a private key is already on Vonage Video: only `server-package` applies. |
| `credentials` | `OPENTOK_API_KEY`, `OPENTOK_API_SECRET`, `TOKBOX_*`, other API key/secret variables | `VONAGE_APPLICATION_ID`, `VONAGE_PRIVATE_KEY` | direct | Rename in code, config templates, deployment manifests and docs. Never read or print the values. One application per environment. |
| `other-sdk` | An OpenTok server SDK in another language, or an OpenTok mobile client package | That language's Vonage Video API SDK | decide | Out of the scanner's porting scope. Options: port by hand with the same rows, or migrate later. The client identifier still changes on every client. |

## Server: sessions and tokens

| ID | OpenTok (`opentok`) | Vonage Video (`@vonage/video`) | Status | Notes |
|---|---|---|---|---|
| `create-session` | `createSession(options, callback)`; `mediaMode: 'routed'` or `'relayed'`, `archiveMode: 'always'` or `'manual'`, `location` | `await createSession(options)` resolves to `{ sessionId }`; `mediaMode: MediaMode.ROUTED` or `MediaMode.RELAYED`, `archiveMode: ArchiveMode.ALWAYS` or `ArchiveMode.MANUAL`, `location` | direct | **Use the enums.** `MediaMode.ROUTED` is the string `"disabled"`, so copying `'routed'` or `'relayed'` across creates the wrong media mode without an error. (`ArchiveMode` values happen to match the OpenTok strings; use the enum anyway.) Callback becomes a promise. |
| `token` | `generateToken(sessionId, { role, expireTime, data, initialLayoutClassList })` | `generateClientToken(sessionId, { role, expireTime, data, initialLayoutClassList })` | direct | Synchronous on both. Keep a per-join token; check the expiry against the Vonage maximum. |

## Server: REST features

| ID | OpenTok (`opentok`) | Vonage Video (`@vonage/video`) | Status | Notes |
|---|---|---|---|---|
| `archive` | `startArchive`, `stopArchive`, `getArchive`, `deleteArchive`, `listArchives`, `addArchiveStream`, `removeArchiveStream`, `setArchiveLayout` | `startArchive`, `stopArchive`, `getArchive`, `deleteArchive`, `searchArchives`, `addArchiveStream`, `removeArchiveStream`, `updateArchiveLayout` | direct | Callbacks become promises. Archives made by the OpenTok project stay there: see the `history` decision. |
| `broadcast` | `startBroadcast`, `stopBroadcast`, `getBroadcast`, `listBroadcasts`, `setBroadcastLayout`, `addBroadcastStream`, `removeBroadcastStream` | `startBroadcast`, `stopBroadcast`, `getBroadcast`, `searchBroadcasts`, `updateBroadcast`, `addStreamToBroadcast`, `removeStreamFromBroadcast` | direct | Check option names per call in the SDK reference. |
| `moderation` | `forceDisconnect`, `forceMuteStream`, `forceMuteAll`, `disableForceMute` | `disconnectClient`, `muteStream`, `forceMuteAll`, `disableForceMute` | direct | |
| `server-signal` | `signal(sessionId, connectionId, payload, callback)` | `sendSignal(payload, sessionId, connectionId)` | direct | Argument order differs: check the SDK reference. Client-side `session.signal({...})` is not this row (n/a). |
| `streams` | `getStream`, `listStreams`, `setStreamClassLists` | `getStreamInfo`, `setStreamClassLists` | direct | |
| `sip` | `dial`, `playDTMF` | `initiateSIPCall`, `playDTMF` | direct | |
| `audio-connector` | `websocketConnect` | `connectToWebsocket` | direct | |
| `captions` | `startCaptions`, `stopCaptions` | `enableCaptions`, `disableCaptions` | direct | |
| `render` | `startRender`, `stopRender`, `getRender`, `listRenders` | `startExperienceComposerRender`, `stopExperienceComposerRender`, `getExperienceComposerRender`, `listExperienceComposerRenders` | direct | |
| `callbacks-api` | `registerCallback`, `unregisterCallback`, `listCallbacks` | Callback URLs on the Vonage Video Application (Dashboard, or the Vonage CLI) | none | Remove the calls; list each URL under Vonage settings in the plan for the user to configure. |
| `rest-direct` | HTTP calls to `api.opentok.com` with `X-OPENTOK-AUTH` (a JWT signed with the API secret), `generateJwt` | `video.api.vonage.com` with `Authorization: Bearer` (a JWT signed with the private key), or the `@vonage/video` method for the same call | direct | Prefer the SDK method. Paths keyed by API key are keyed by Application ID. |
| `callback-handler` | Handlers reading OpenTok callback payloads (`partnerId`, session monitoring, archive status) | The same events from the Vonage Video Application | direct | Compare every field the handler reads with the Vonage callback reference before changing it. Verify signatures if the user turns on signed callbacks. |

## Client

| ID | OpenTok | Vonage Video | Status | Notes |
|---|---|---|---|---|
| `client-identifier` | The server returns `apiKey`; the client passes it to `OT.initSession` | The server returns `applicationId`; the client passes it in the same place | direct | The only required client change. Rename the field at both ends so nobody mixes the two. |
| `client-package` | `@opentok/client` | `@vonage/client-sdk-video`, same exact version | direct | Same build (identical at 2.36.0); the rename keeps docs and support lookups simple. |
| `client-cdn` | `static.opentok.com/v2/js/opentok.js` or `.min.js` | A pinned `https://unpkg.com/@vonage/client-sdk-video@<version>/dist/js/opentok.min.js`, or the npm package | direct | An unversioned URL changes without a deploy: pin it. |
| `network-test` | `opentok-network-test-js`, configured with `apiKey` | `@vonage/video-client-network-test`, configured with `applicationId` | direct | Same major version (5.x). The test needs its own routed session and a publisher token from the new application. |

## Standing decisions

These have no code to detect. Every plan answers them.

| ID | Question | Options | Default |
|---|---|---|---|
| `history` | Session IDs, archives and callback history created by the OpenTok project | Start fresh on the new application; ask Vonage support what an account move carries over | Start fresh. Never reuse an OpenTok session ID with a Vonage token. Keep the OpenTok project until stored archives are no longer needed. |
| `cutover` | How traffic moves | All at once per environment; a server-side switch per session (the client already uses whatever identifier the server returns) | Server-side switch per session, defaulting to OpenTok, with staged rollout |
