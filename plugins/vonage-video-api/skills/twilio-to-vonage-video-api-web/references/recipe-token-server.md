# Recipe: token-server

Mapping IDs: `token`
Depends on: none. Apply this recipe first: `recipe-connect-disconnect.md` joins with the credentials this endpoint returns.
Worked example: [twilio/video-quickstart-js](https://github.com/twilio/video-quickstart-js) at `a6bb119`: `server/index.js`, `package.json`, `.env.template`, `.gitignore`, `README.md`, `.travis.yml`, `appveyor.yml`. Match the app's own code by the IDs in Detection, not by these file names.

This recipe moves the server from Twilio to Vonage: the credentials it holds, the session it creates for each room, the token it signs, and the environment and config that carry them. The client side of the swap (sending the room name, reading the JSON response, joining) is `recipe-connect-disconnect.md`.

## Detection

| ID | Scanner matches | Also find by reading |
|---|---|---|
| `token` | `"twilio"` in `package.json`, `require('twilio')` / `from 'twilio'`, `AccessToken`, `VideoGrant`, `toJwt(`, `.addGrant(`, `token.identity =`, `TWILIO_*` in code, a quoted `'/token` path | `identity` and `ttl` passed in the `AccessToken` options object; `new VideoGrant({ room })`; the route's auth middleware; where the identity comes from (query, body, or the logged-in user). Files the scanner skips: `.env.template` / `.env.example` (hidden), `README` setup steps, CI and deploy config (`.travis.yml`, `appveyor.yml`, `.github/workflows`, `Dockerfile`, `docker-compose.yml`, `app.json`, `render.yaml`, Helm or Kubernetes secrets), `engines` and `.nvmrc`. |

Nearby IDs ported elsewhere: the client's request to the token route and how it reads the response are `recipe-connect-disconnect.md`. Twilio REST calls on the same server (`client.video.v1.rooms.create`, `statusCallback`) are `rest-api`, and recordings, recording rules and compositions are `recording` (`recipe-recording.md`), both `decide` rows; see "Apps that create rooms through the Twilio REST API" below. A `region` option is `connect-region`.

## Before (Twilio)

`server/index.js`. The token is not tied to a room, and the client picks its own identity:

```js
/**
 * Load Twilio configuration from .env config file - the following environment
 * variables should be set:
 * process.env.TWILIO_ACCOUNT_SID
 * process.env.TWILIO_API_KEY
 * process.env.TWILIO_API_SECRET
 */
require('dotenv').load();

const express = require('express');
const http = require('http');
const path = require('path');
const { jwt: { AccessToken } } = require('twilio');

const VideoGrant = AccessToken.VideoGrant;

// Max. period that a Participant is allowed to be in a Room (currently 14400 seconds or 4 hours)
const MAX_ALLOWED_SESSION_DURATION = 14400;

// ...express app and static routes...

app.get('/token', function(request, response) {
  const { identity } = request.query;
  const token = new AccessToken(
    process.env.TWILIO_ACCOUNT_SID,
    process.env.TWILIO_API_KEY,
    process.env.TWILIO_API_SECRET,
    { ttl: MAX_ALLOWED_SESSION_DURATION }
  );
  token.identity = identity;
  const grant = new VideoGrant();
  token.addGrant(grant);
  response.send(token.toJwt());
});
```

`.env.template`:

```
TWILIO_ACCOUNT_SID=ACxxxxxxxxxx
TWILIO_API_KEY=SKxxxxxxxxxx
TWILIO_API_SECRET=xxxxxxxxxx
```

`package.json` (server dependencies only):

```json
"dependencies": {
  "dotenv": "^4.0.0",
  "express": "^4.15.2",
  "twilio": "^3.80.1",
  "twilio-video": "^2.31.0"
}
```

`.gitignore` has `.env` under `# Twilio credentials file`. `.travis.yml` and `appveyor.yml` build on Node 6 and 7. The README's Setup Requirements ask for an Account SID, an API Key SID, and an API Key Secret.

## After (Vonage)

### 1. Credentials

| Twilio | Vonage | Notes |
|---|---|---|
| Account SID (`AC…`) | none | The Application ID identifies the account's Video application. |
| API Key SID (`SK…`) | Application ID (a UUID), `VONAGE_APPLICATION_ID` | Not secret, and the client needs it too: `OT.initSession(applicationId, sessionId)`. The endpoint returns it. |
| API Key Secret | Private key (PEM) from the application, `VONAGE_PRIVATE_KEY` | Secret. Signs tokens and REST calls. Server only. The dashboard offers it for download once; a lost key means generating a new one. |
| One API key per environment, all in one account | One Vonage Video Application per environment | Sessions belong to the application that created them, and a token signed by another application's key cannot join them. Production must use its own application; see the `vonage-video-api-go-live` skill. |

Creating the application and its key is the user's step (the `vonage-video-api-account-setup` skill covers it). The agent needs only the Application ID and the path where the user put the key, never the key contents.

### 2. The server client, with a startup check

```js
/**
 * Load Vonage configuration from .env config file - the following environment
 * variables should be set:
 * process.env.VONAGE_APPLICATION_ID
 * process.env.VONAGE_PRIVATE_KEY (path to the private key file, or its contents)
 */
require('dotenv').load();

const express = require('express');
const fs = require('fs');
const http = require('http');
const path = require('path');
const { Video } = require('@vonage/video');

// Max. period that a token can be used to join, in seconds (4 hours). Vonage allows at most 24 hours.
const MAX_ALLOWED_SESSION_DURATION = 14400;

// Check the configuration at startup, not on the first /token request.
function loadPrivateKey(value) {
  if (!value) {
    throw new Error('VONAGE_PRIVATE_KEY is not set (path to the private key file, or its contents)');
  }
  if (value.includes('-----BEGIN')) {
    // Contents from a secret store. Some hosts store newlines as the two characters "\n".
    return value.replace(/\\n/g, '\n');
  }
  // @vonage/video treats a path that does not exist as key contents, and only fails when it
  // signs the first token. Fail here instead, with a clear message.
  if (!fs.existsSync(value)) {
    throw new Error('VONAGE_PRIVATE_KEY is not a readable file path or a PEM private key');
  }
  return fs.readFileSync(value, 'utf8');
}

if (!process.env.VONAGE_APPLICATION_ID) {
  throw new Error('VONAGE_APPLICATION_ID is not set');
}

const video = new Video({
  applicationId: process.env.VONAGE_APPLICATION_ID,
  privateKey: loadPrivateKey(process.env.VONAGE_PRIVATE_KEY)
});
```

`new Video({ applicationId, privateKey })` accepts a path or the PEM contents for `privateKey`. Twilio's `AccessToken` validates nothing until `toJwt()`, and neither does `@vonage/video`: a mistyped path is used as the key itself, and the first token request fails with `secretOrPrivateKey must be an asymmetric key when using RS256`. The check above turns that into a startup error that names the variable. Apps that already validate config (a schema, `envalid`, a config module) add the two variables there instead.

Use `@vonage/video` directly. `@vonage/server-sdk` wraps it (`vonage.video`) and pulls in every other Vonage API; use it only if the server already depends on it.

### 3. Session creation

Twilio creates a Room the first time someone connects with a new name. Vonage has no lookup by name: the server creates a session and keeps the room name → `sessionId` mapping.

```js
// Twilio creates a Room by name on first connect; Vonage needs a sessionId per room.
// Local development only: in memory. Production uses a shared store (see below).
const sessions = new Map();
if (process.env.NODE_ENV === 'production') {
  console.warn('Room → sessionId map is in memory: rooms split on restart and across instances. Use a shared store.');
}

function sessionIdFor(roomName) {
  if (!sessions.has(roomName)) {
    const sessionId = video.createSession({}).then(session => session.sessionId);
    // Forget only a failed creation, so the next request retries.
    sessionId.catch(() => {
      if (sessions.get(roomName) === sessionId) {
        sessions.delete(roomName);
      }
    });
    sessions.set(roomName, sessionId);
  }
  return sessions.get(roomName);
}
```

Storing the Promise, not the resolved ID, makes two simultaneous first joins share one `createSession()` call.

`createSession()` options, from the Twilio setting they replace:

| Twilio | `createSession()` option | Default |
|---|---|---|
| Room type `group` (the default) or `group-small` | `mediaMode: MediaMode.ROUTED` | Routed |
| Room type `peer-to-peer` / `go` | `mediaMode: MediaMode.RELAYED`. Relayed sessions cannot be archived and suit two participants. | |
| `recordParticipantsOnConnect: true` (REST room create): every room recorded from the start | `archiveMode: ArchiveMode.ALWAYS` (routed sessions only). It records and bills every session, so use it only when the Twilio app did the same. Part of the `recording` decision. | `manual` |
| Recording rules switched on from the app (a Start/Stop Recording control) | Keep `manual` and start and stop archives from the app's own endpoints when the user presses the control (`recipe-recording.md`). | `manual` |
| `region` connect option or a media region | `location: '<IPv4 address>'`, a hint for where the session is hosted. Part of the `connect-region` decision. | Chosen from the first client to connect |

Keep `createSession({})` unless the plan says otherwise. Sessions never expire and cannot be deleted, so a stored `sessionId` stays valid; the plan decides whether a room name keeps its session for good (like the example) or gets a new one per meeting (store it with the meeting record).

#### Where the map lives

The in-memory map is for local development only. It is lost on every restart and deploy, and each server instance has its own: after a restart, or on a second instance, the same room name gets a new `sessionId`, and people "in the same room" are in different sessions and never see each other. Pinning the deploy to one instance does not fix this, because restarts and deploys still split rooms that are in progress.

In production the map goes into a store every server instance shares: the app's database or cache, or one added for this. The "create if missing" step must be atomic there (an insert with a unique constraint on the room name, a transaction, or a cache `SET NX`), otherwise two instances can each create a session for the same room. Keep the stored-Promise trick in front of it so one instance does not call `createSession()` twice.

During Plan, find what the app already has (a database client, an ORM, Redis, Firestore or another store in its dependencies or config) and read its deploy config (`app.yaml`, `Dockerfile`, Kubernetes manifests, `Procfile`, serverless config, PM2 cluster mode) to see whether it runs more than one instance. Fill in the plan's storage decision from that:

- The app has a store: recommend it, and name it.
- It has none: recommend adding one, and name the smallest option for its hosting.
- In-memory is an option only labelled "local development only". If the user picks it, keep the startup warning above, list the store under the report's Remaining work as a production blocker, and say so under Risks.

### 4. Token generation

| Twilio `AccessToken` | `generateClientToken(sessionId, options)` |
|---|---|
| `identity` (required, unique per room) | `data`: up to 1000 characters, visible to every participant as `connection.data`, cannot be changed later. Optional, and not unique: two connections can carry the same data. No personal data beyond what other participants may see. |
| `ttl` in seconds (default 1 h, max 24 h) | `expireTime`: absolute time in epoch seconds (default 24 h from now, max 24 h from now) |
| `new VideoGrant()`: any room | No equivalent: every token is signed for one `sessionId`. |
| `new VideoGrant({ room })`: one room | The same `sessionId` scoping, always on. |
| No roles | `role`: `publisher` (default: publish and subscribe), `subscriber` (subscribe only), `moderator` (also force-disconnect, force-unpublish, force-mute), publisher-only. Give each kind of user the lowest role that works; Twilio apps had no roles, so `publisher` keeps today's behavior. |
| | `initialLayoutClassList`: layout classes for archives and broadcasts. Only with the `recording` or `rest-api` decision. |

The route. The example keeps its trust model (no login, the user types a name and a room), which fits only apps without login:

```js
/**
 * Create (or reuse) the Vonage session for a room name, and generate a client
 * token for it. The identity and room name are query parameters.
 */
app.get('/token', async function(request, response) {
  const { identity, roomName } = request.query;
  if (!identity || !roomName) {
    return response.status(400).json({ error: 'identity and roomName are required' });
  }
  try {
    const sessionId = await sessionIdFor(String(roomName));
    const token = video.generateClientToken(sessionId, {
      role: 'publisher',
      data: String(identity).slice(0, 1000),
      expireTime: Math.floor(Date.now() / 1000) + MAX_ALLOWED_SESSION_DURATION
    });
    response.json({ applicationId: process.env.VONAGE_APPLICATION_ID, sessionId, token, identity });
  } catch (error) {
    console.error('Could not create a session or token:', error.message);
    response.status(500).json({ error: 'Could not create a session or token' });
  }
});
```

An app that authenticates users starts from `assets/token-endpoint.js` instead: the route stays behind the app's auth middleware, the identity comes from the logged-in user, and the app checks the user may join the room before creating a session or token.

The response contract changes from a JWT string to JSON, `{ applicationId, sessionId, token, identity }`, and the request must carry the room name. Keep the route path and method the app already has, so only the client's request and parsing change (`recipe-connect-disconnect.md`). Log the error message, never the token or the key.

### 5. Environment and config

`.env.template` (names and placeholders only; never read or write `.env` itself, tell the user which names to set):

```
VONAGE_APPLICATION_ID=00000000-0000-0000-0000-000000000000
VONAGE_PRIVATE_KEY=./private.key
```

`.gitignore` keeps `.env` and adds the key file, before the user downloads it into the project:

```
# Vonage credentials: .env and the Application's private key
.env
private.key
*.key
```

`package.json`: remove `twilio` when it only issued Video tokens (keep it if the server also sends SMS, uses Verify, or makes Twilio REST calls the plan keeps), add `@vonage/video` at the plan's exact version, and require the Node.js version it needs (`npm view @vonage/video engines`; 22+ for 1.32.1):

```json
"dependencies": {
  "@vonage/video": "1.32.1",
  "dotenv": "^4.0.0",
  "express": "^4.15.2",
  "twilio-video": "^2.31.0"
},
"engines": {
  "node": ">=22"
}
```

`twilio-video` stays until the client is ported (`import` row, Apply step 1).

Everywhere else the server's config lives:

| Where | Change |
|---|---|
| CI (`.travis.yml`, `appveyor.yml`, `.github/workflows/*`) | Node.js version at or above `@vonage/video`'s `engines` (the example builds on 6 and 7, which cannot run it). Secret names: `TWILIO_*` → `VONAGE_*`. |
| `Dockerfile`, `.nvmrc`, `engines`, `volta` | The same Node.js version. Do not `COPY` the key file into the image; mount it or pass it as a secret. |
| Deploy config and secret stores (Heroku, Render, Vercel, Fly, Kubernetes, Helm, Terraform) | Add `VONAGE_APPLICATION_ID` and `VONAGE_PRIVATE_KEY` per environment, each with that environment's application. Where only single-line values are allowed, store the PEM with `\n` escapes (the startup check converts them) or mount it as a file and pass the path. Remove `TWILIO_*` only after cutover, by the user. |
| README setup steps | Replace the Account SID / API Key SID / API Key Secret instructions with: create a Vonage Video Application with Video enabled, download its private key into the project as `private.key` (git-ignored), copy `.env.template` to `.env`, set the Application ID. Branding and docs beyond setup are left for the report, except Twilio branding, which Apply step 11 of `SKILL.md` changes to Vonage. |
| Content Security Policy set by the server | Client-side change, listed in the report's onboarding checklist. |

## Variants

- **Tokens fetched before the room is chosen.** Some apps fetch one Twilio token at login and reuse it for any room. A Vonage token is for one session, so the fetch moves to the join step and sends the room name. If the client needs a login token for other reasons, keep that separate from the Video token.
- **Apps that create rooms through the Twilio REST API.** `client.video.v1.rooms.create({ uniqueName, type, recordParticipantsOnConnect })` is a `rest-api` hit, an Open decision. If the user picks the Vonage option, call `createSession()` with the mapped options at that point, store the `sessionId` with the room record, and let the token route read it instead of calling `sessionIdFor()`. Room completion (`rooms(sid).update({ status: 'completed' })`) has no Vonage equivalent; the closest is force-disconnecting every connection, which is part of the same decision.
- **Long calls and rejoining.** Vonage checks a token only when the client connects. A connected client stays connected after the token expires, but a client that joins again (after `sessionDisconnected`, or a page reload) needs a new token. Fetch a fresh token for every join; never cache one in `localStorage`.
- **Server SDKs in other languages.** Out of scope for this skill (list them in the plan). The mapping in sections 1 to 4 applies to every Vonage Video API Server SDK.

## What behaves differently

- **Two values instead of three, and one is not secret.** Twilio signs with an API key SID and secret under an Account SID. Vonage signs with the application's private key; the Application ID is public and the client needs it.
- **The server creates the room.** Twilio rooms appear on first connect; Vonage needs `createSession()`, a REST call that can fail (bad credentials, network), and the app stores the result. The token route now makes a network call the first time it sees a room.
- **Tokens are per session.** A Twilio token without a `room` works for any room. A Vonage token works only for the `sessionId` it was signed for.
- **Identity is not unique.** Twilio disconnects the earlier participant when a second one connects with the same identity (`53205`). Vonage lets both connect with the same `data`. Apps that relied on the old behavior to drop stale tabs must do it themselves, or accept duplicates.
- **Absolute expiry, checked once.** Twilio `ttl` is a duration; Vonage `expireTime` is a point in time in epoch seconds. Vonage checks it when the client connects, not during the call.
- **Roles exist.** Every Twilio participant could publish. Vonage tokens carry a role; `publisher` keeps the old behavior.
- **Node.js version.** `twilio` runs on old Node.js versions; `@vonage/video` requires the version in its `engines` (22+ for 1.32.1).

## Pitfalls

- **Creating a session per token request.** Each caller gets their own session, and nobody sees anyone else. Reuse the `sessionId` for the room name.
- **In-memory room map in production.** A restart, a deploy, or a second server process creates a new session for a room people are already in, and the room splits in two. Capping the deploy at one instance does not help with restarts. Use a shared store ("Where the map lives") and record the choice under Token server in the plan.
- **Starting billed features in the token route.** Enabling live captions, starting an archive, or starting a broadcast on the first token for a session bills every session for every call, whether anyone uses the feature or not, and a failing call to the Vonage API then delays or breaks every join. Give each feature its own endpoint behind the same auth, call it only when a user turns the feature on, stop it when the last user turns it off, and keep `/token` to creating the session and the token.
- **`expireTime` as a duration.** `expireTime: MAX_ALLOWED_SESSION_DURATION` (no `Date.now()`) is a time in 1970. `@vonage/video` silently replaces an expiry in the past with 15 minutes from now, so the token works in testing and joins fail once a token fetched in advance is 15 minutes old. `check-token.mjs` flags it.
- **Expiry over 24 hours.** `@vonage/video` does not cap `expireTime`, but Vonage allows at most 24 hours. Twilio apps with `ttl: 86400` port to exactly 24 hours, not more.
- **Wrong key path.** It is used as the key contents and fails only on the first token, with an RS256 error. Check it at startup, as above.
- **Escaped newlines.** A PEM pasted into a single-line secret store arrives with literal `\n`, and signing fails with the same RS256 error. Replace them, as above, or mount the key as a file.
- **The private key in the repo or the image.** Add `private.key` and `*.key` to `.gitignore` before the key is downloaded. Twilio apps only ignored `.env`.
- **Keys from another application.** A session created with the staging application cannot be joined with a production token, and vice versa. The client then fails to connect with an authentication error. Every environment uses one Application ID and its own key for both `createSession()` and `generateClientToken()`.
- **Returning the token as text.** The client then has no `applicationId` or `sessionId`, and `session.connect()` fails. Return the JSON contract.
- **`DEBUG=vonage:*`.** The Vonage Server SDK for Node.js logs through the `debug` package, and with this setting `@vonage/jwt` prints the full private key and every bearer token it signs. Never set it where logs are collected or shared; for a one-off local trace, use a narrower namespace such as `DEBUG=vonage:server-client` and still treat the output as secret.
- **Leaking errors.** Do not return `error.message` from `createSession()` to the client, and never log the token, the key, or the full request URL if it carries the token.
- **Old env var names.** Remove `TWILIO_ACCOUNT_SID`, `TWILIO_API_KEY`, `TWILIO_API_SECRET` from code, comments, the env template, CI, and docs. Where the `twilio` package stays for other products, keep only the names those products use.
- **Client-chosen identity.** The example lets the caller pick `identity` and keeps doing so after this port. If the app has no login, list "token endpoint is unauthenticated and the client chooses its identity" under Risks in the plan instead of adding authentication on your own.

## Check it works

1. With `VONAGE_APPLICATION_ID` and `VONAGE_PRIVATE_KEY` set by the user, start the server. It starts without errors. With `VONAGE_PRIVATE_KEY` pointing at a missing file, it stops at startup with a message naming the variable.
2. Run the bundled checker against the running endpoint (`<skill-dir>` is this skill's directory). Pass the query parameters the route needs, and `--header` with a session cookie if the route is behind login:

   ```bash
   node <skill-dir>/scripts/check-token.mjs http://localhost:3000/token identity=alice
   ```

   It checks that the response is `{ applicationId, sessionId, token, identity }`, that the token is a Vonage client token for that application and session with a role and an expiry between 15 minutes and 24 hours away, that the same room name gets the same `sessionId` and a different one gets a different `sessionId`, and that a request without a room name gets a 4xx. It decodes the token locally and never prints it. Room names start with `token-check-`, so they are easy to spot.
3. The final proof is a client connecting with one of these tokens: once `recipe-connect-disconnect.md` is applied, join a room and check `window.room.connection.connectionId` is set. A token that passes step 2 but fails to connect points at the key: it was not generated for this Application ID.
4. Re-run `detect.mjs`. On the server, the only `token` hit left is the `'/token` route, and on the client the request to it. A `"twilio"` hit remains only if the plan keeps the package for other products. Check by reading that `.env.template`, CI, deploy config, and the README name no `TWILIO_*` variable the server no longer uses, because the scanner skips those files.
