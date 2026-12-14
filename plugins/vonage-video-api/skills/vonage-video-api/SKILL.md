---
name: vonage-video-api
description: Covers the Vonage Video conceptual model — sessions, publishers, subscribers, tokens, the terminal-vs-transient connection lifecycle, and teardown — plus telling a Vonage Video project (Application ID) from an OpenTok project (API key) and keeping each on its own credentials, and the failure modes AI tools most often produce. Use when building any real-time video application with Vonage Video or OpenTok on any platform (web, iOS, Android, React).
metadata:
  author: vonage
  version: "1.0.0"
  product: video
  docs: https://developer.vonage.com/en/video/overview
---
# Vonage Video API

## Conceptual Model

Vonage Video is built on three roles:

- A **Session** is the room. It is created server-side and identified by a Session ID.
- A **Publisher** sends one participant's audio and video into the session. Each client
  normally has exactly one.
- A **Subscriber** renders one remote participant's stream. There is one subscriber per
  remote stream.

Every remote participant you can see is a separate subscriber bound to a distinct stream
identifier. Track subscribers as a **collection keyed by stream identifier** — never as a
single value, and never as an unkeyed list. Almost every multi-party defect traces back to
modelling remote participants as one thing rather than a keyed collection.

Sessions are secured server-side. Your server creates the session and issues each client a
**Token** carrying a role and an expiry. A client joins with a **project identifier + Session
ID + Token**. The project identifier depends on the platform the project is on (next section):
an **Application ID** on Vonage Video, an **API key** on OpenTok.

## Which Platform the Project Is On

The same Video API runs on two platforms with different credentials. Sessions, publishers,
subscribers, events and lifecycle are the same on both, and so is everything else in this skill.
Only credentials, server-side code, REST calls, account management and documentation differ.

| | Vonage Video | OpenTok |
|---|---|---|
| Project identifier | Application ID (a UUID) | API key (digits only) |
| Server secret | Private key (a PEM file) | API secret (a string) |
| Account | Vonage Dashboard, one application per environment | OpenTok (TokBox) account portal, one project per environment |

Decide which one the project uses **before writing credential, token, session-creation or REST
code**:

- **Existing project on OpenTok:** stay on OpenTok. Keep its API key and secret, its server SDK
  and its credential names. Do not rename credentials, add a Vonage Video API Server SDK, or swap the API
  key for an Application ID. Moving to Vonage Video is a migration the user asks for, not a side
  effect of another task (`opentok-to-vonage-video-api-web`).
- **Existing project on Vonage Video:** Application ID and private key.
- **New project, or no credentials yet:** Vonage Video. New OpenTok accounts cannot be created.
  If the user says a new project must join their existing OpenTok project, follow that
  (`opentok-credentials`); do not suggest it yourself.
- **Both, or unclear:** ask the user once, then follow the answer. A half-and-half setup (an
  Application ID on the client, tokens from an API key on the server) cannot connect.

Read the evidence, not package names: the credential shape, what the server SDK is constructed
with, the credential variable names, and token-generation code. Neither package name decides on
its own: the client packages are the same build, and the Node.js `opentok` package also runs on
Vonage Video credentials. `references/platforms.md` lists the
signals for every server and client SDK. Client-side tasks (screen sharing, signaling, quality,
reconnection) are written the same way on both platforms, so do not stop to ask about the
platform when the task touches no credentials or server code.

## Prerequisites

Before any client can join a session:

1. A project identifier: a Vonage Video Application with the Video capability enabled (Application
   ID), or an existing OpenTok project (API key). If the user has no account or application
   yet, follow the `vonage-video-api-account-setup` skill. For OpenTok credentials, follow
   `opentok-credentials`.
2. A Session ID, created **server-side**. Clients cannot create sessions.
3. A per-client Token, generated **server-side**, carrying the client's role and expiry.
4. On device clients, camera and microphone permissions must be declared by the application
   and granted by the user **before the first join attempt** — not requested reactively after
   a failure. The declaration mechanism is platform-specific — an `Info.plist` entry, a
   manifest permission plus a runtime request, a browser prompt on a secure origin. Where
   the SDK repository carries an `AGENTS.md` at its root, that is the authority for the
   platform you are on; otherwise consult that SDK's documentation rather than guessing.

## Choosing the UI Framework

Default to the platform's **current-generation declarative UI framework** — SwiftUI on Apple
platforms, Jetpack Compose on Android, function components on the web. Use the older
imperative framework (UIKit, Android Views) only when the project is **already entirely built
on it**; matching an existing codebase outweighs the default.

"Entirely" is the test, and you must check it rather than assume. A project with any
declarative surface is a mixed project, and new work goes in the declarative framework. Video
tiles are the common exception either way: the SDK hands you a native view object, so a
declarative app wraps that view in the platform's interop container rather than abandoning the
declarative layer. Wrapping one view is not a reason to build the whole screen in the older
framework.

## Finding Documentation

When you need to look something up, prefer **developer.vonage.com** — it is the current,
authoritative source for client SDK behaviour on both platforms, and is written around the
Application ID model.

`tokbox.com` hosts the older OpenTok documentation. For client SDK behaviour, consult it only
when developer.vonage.com does not cover the question, and treat what you find as dated: it
describes older initialisation forms and method variants that current SDKs mark deprecated.
Where the two disagree on client behaviour, developer.vonage.com wins.

Credentials and server-side code follow the project's platform. On a **Vonage Video**
project, never copy API-key credentials or OpenTok server SDK calls from `tokbox.com`. On an
**OpenTok** project, the OpenTok server SDK's own reference and README are the source for
session creation, tokens and REST calls; do not translate them into Application ID code.

## Core Workflow

1. The server returns the project identifier (Application ID or API key), Session ID and
   Token to the client.
2. The client connects to the session. **Connection is asynchronous** — the session is not
   usable until the connect callback fires. Do not publish, subscribe, or tear down before it.
3. On successful connection, the client publishes its own stream.
4. For each remote stream that appears, create a subscriber and render its tile.
5. When a remote stream disappears, remove **only** that subscriber and its tile.
6. On leave, tear down in order: stop publishing → stop every subscriber → disconnect the
   session → stop all timers → clear every rendered tile → reset all publish state.

   **Disconnection is asynchronous, exactly like connection.** The call returns
   immediately; the session is not finished until the terminal callback arrives. So the
   steps after "disconnect the session" belong **inside that callback**, not on the lines
   following the call.

   Never block, sleep, poll, or use a semaphore to hold execution until the callback
   arrives. There is nothing to block on, and delegate callbacks are delivered on the
   main queue by default — blocking there deadlocks the very thread that would deliver
   the callback. Call disconnect, return, and let the callback resume the work.

   Keep the object that owns the delegate alive until the callback has run. Releasing it
   at the point of calling disconnect means the callback never lands and the UI is
   stranded showing a live call. On iOS this bites hardest because the session holds its
   delegate **unretained** (`assign`, not `weak`), so nothing keeps it alive for you and
   nothing nils it out afterwards.

   Where the SDK recommends stopping publishers before disconnecting, treat their
   stream-destroyed message as the trigger to continue — again a callback, not a wait.

## Prefer Awaitable Code

Where the SDK offers promises (the web SDK does from 2.35.1), prefer them over callbacks for
one-off operations such as connecting, publishing and subscribing. Check the SDK reference for
how each operation is awaited — awaiting a call that does not return a promise resumes
immediately, before the operation has finished.

Lifecycle changes — streams appearing or ending, reconnecting, disconnecting — stay as event
listeners.

Where the SDK has no promises or awaitable code, wrap its callbacks in the platform's
async/await and resolve each wait exactly once (see Connection Lifecycle below). If there is no
async/await, use the callback rules above.

## Connection Lifecycle — Terminal vs Transient

This is the single most important distinction in the API, and the most common source of
defects in generated code.

**Transient** — the session is temporarily reconnecting after a network interruption. The
session is expected to recover on its own. You must:

- keep every view mounted and every subscriber alive
- show a non-blocking indicator that reconnection is in progress
- **not** tear anything down, and **not** end the call

**Terminal** — the session has fully disconnected and will not recover. This is the **only**
condition that ends a call. On it you must:

- release the session
- stop and discard every subscriber
- stop every timer, poller, or periodic task started during the session
- reset publish state (mute and camera flags) to their defaults
- clear all rendered tiles

A terminal event can arrive **while the connect call is still in flight**. Connection is
asynchronous, so whatever the caller is waiting on is still outstanding when it lands.
Resolving that wait is part of handling the terminal event, not just teardown. Code that tears
down and forgets the pending wait leaves the caller hanging forever on a call that has already
ended — and on iOS an unresolved continuation traps when it is released.

Resolve it **exactly once**. Both a success and a failure callback can arrive for the same
attempt, so clear the stored handle at the moment you resolve it and ignore any later event
that finds it already cleared. Resuming the same continuation twice crashes at runtime.

**Neither terminal nor transient:** a single remote stream ending, or one remote connection
dropping. Another participant leaving is a routine event — remove that one participant and
continue. It must never end the call for everyone else.

The two classic defects follow directly from confusing these: ending a call on a transient or
per-participant event, and leaving timers running or tiles frozen after a terminal one.

## Publish State

Mute and camera-off are independent properties of the active publisher, toggled while
publishing. Model them as explicit state and observe three rules:

- **Reset them at call end.** A new call must start from a known default state, never inherit
  the previous session's flags.
- **Gate the controls.** Keep toggle controls disabled until publishing is actually active;
  toggling before a publisher exists is a no-op that desynchronises the UI from reality.
- **Keep UI state and publisher state in sync.** The displayed state must reflect the
  publisher, not an independent variable that can drift.

## Error Recovery

Publishing and subscribing can fail independently of the session, and a failure must not leave
partial state behind:

- If subscribing to a stream fails, remove that stream's entry from the collection. A dead
  entry left in place produces a permanently frozen tile.
- If publishing fails, roll back to the previous known-good state rather than leaving the UI
  claiming to publish.
- If a teardown step itself reports an error, continue the remaining teardown steps and still
  reset state. A failed disconnect must not strand the application in a half-connected state.

## Scoping the Implementation

The model above is the complete lifecycle. A given task rarely needs all of it built.

Implement what the task asks for. Where the rest of the lifecycle will later attach, say so in
a one-line comment rather than building it speculatively. A request to wire up connection
needs the connection lifecycle complete — both failure channels, transient vs terminal,
teardown of what exists — not a publisher, a subscriber collection, or a tile registry that
nothing yet creates.

Two things are never scope creep, and must not be trimmed to look smaller:

- **Required protocol members.** A conforming type declares all of them or does not compile;
  on iOS, `OTSessionDelegate` obliges five.
- **Error handling the task explicitly asked for.**

**Keep the commentary short.** Comment what the code cannot show — which callback is the
terminal one, why a wait is resolved where it is — in a line or two, and leave the rest
uncommented. Do not restate this skill as a file header or as a block above every delegate
method, and do not document lifecycle the task did not build. Heavy prose around a small
sample makes it harder to read, and it was not what was asked for.

**State the scope line; do not ask about it.** Close by naming in one or two sentences what
you built and what you deliberately left out — "connection and its failure paths are wired;
publisher and subscriber teardown attach at `teardown()`". That lets the reader widen the
scope in their next message if you drew the line in the wrong place.

Do not stop and ask whether more error handling is wanted before finishing. Error handling
around the paths you did build is part of the work, not an upsell, and a question there
returns nothing runnable. Ask only when the answer would change what you build rather than
how much of it — an unstated deployment target, or a screen-share capture route that must be
chosen before any code makes sense. When you do ask, finish everything that does not depend
on the answer first.

## Mistakes to Avoid

- **Switching the project's platform as a side effect.** Renaming an OpenTok project's
  credentials, adding a Vonage Video API Server SDK to it, or replacing its API key with an Application
  ID while doing an unrelated task. Equally, starting a **new** project on API-key credentials.
- **Mixing the two credential models** — an Application ID on the client with tokens signed by
  an OpenTok API secret, or the reverse. The token and the project identifier must come from
  the same project.
- **Incomplete teardown.** Statistics or quality timers left polling after disconnect;
  subscriber tiles left rendered after the session ends; a failed subscriber's dead entry left
  in the collection. This is the most frequent defect by a wide margin.
- **Ending the call on a non-terminal event** — treating reconnection-in-progress, a single
  remote stream ending, or one connection dropping as though the call is over.
- **Not resetting publish state** (mute, camera-off) when a call ends, so the next call
  inherits stale flags.
- **No rollback after a failed subscribe or publish**, leaving inconsistent state and orphaned
  UI.
- **Treating connection as synchronous** — publishing, subscribing, or ending the call before
  the connect callback has fired, which produces a race between connecting and leaving.
- **Showing the call screen before the call exists** — switching to the in-call UI on the
  connected event while the object that screen reads (session wrapper, local participant,
  publisher) is only set later, after publishing. The screen renders with nothing behind it and
  crashes. Switch screens from one state that is set only once that object exists.
- **Treating disconnection as synchronous** — finishing teardown, or releasing the object
  that owns the delegate, on the line after the disconnect call rather than in the terminal
  callback. The callback then never runs and the UI is left showing a call that has ended.
- **Leaving the caller's wait unresolved on a terminal event** — tearing down on a disconnect
  or failure that arrives mid-connect without resuming the continuation, promise, or completion
  handler the caller is still holding, so the join never returns.
- **Blocking to await a callback** — a semaphore, sleep, or polling loop used to hold
  execution until an SDK callback arrives. Callbacks are delivered on the main queue by
  default, so this deadlocks rather than waits.
- **Modelling remote participants as a single value** rather than a collection keyed by stream
  identifier.
- **Reaching for the older imperative UI framework by default** — building a screen in UIKit or
  Android Views when the project is not entirely built on them, usually because the SDK returns
  a native view object. Wrap that one view instead.
- **Answering client SDK questions from `tokbox.com`** when developer.vonage.com covers them,
  which reintroduces deprecated initialisation forms.

## Gotchas

- Clients cannot mint their own credentials. Session creation and token generation are always
  server-side operations.
- Tokens expire and carry a role. When a join fails, check token expiry and role before
  investigating anything else, then that the token was made by the same project the client
  names.
- Screen sharing is a distinct publisher configuration, not a property toggled on the camera
  publisher. See the screenshare task skill.
- A participant's own stream is echoed back by the session in some flows; when identity
  matters, compare against your own connection rather than assuming inbound means remote.

## Related Skills

- `vonage-video-api-account-setup` — creating the Vonage account, the Video application, and its
  credentials before any code is written.
  `npx skills add Vonage/video-api-ai-skills --skill vonage-video-api-account-setup`
- `opentok-credentials` — the credentials of an existing OpenTok project, and checking that
  its API key, session ID and token belong together.
  `npx skills add Vonage/video-api-ai-skills --skill opentok-credentials`
- `opentok-to-vonage-video-api-web` — moving an OpenTok project to Vonage Video credentials, when the
  user asks for it.
  `npx skills add Vonage/video-api-ai-skills --skill opentok-to-vonage-video-api-web`
- `vonage-video-api-screenshare` — replacing the camera publisher with a screen source and
  restoring it afterwards.
  `npx skills add Vonage/video-api-ai-skills --skill vonage-video-api-screenshare`
- `vonage-video-api-signaling` — in-session text and data messages between participants.
  `npx skills add Vonage/video-api-ai-skills --skill vonage-video-api-signaling`
- `vonage-video-api-quality` — media statistics, network quality monitoring, and reacting to
  degraded connections.
  `npx skills add Vonage/video-api-ai-skills --skill vonage-video-api-quality`
- `vonage-video-api-active-speaker` — detecting the current speaker from audio levels for speaker
  layouts and highlights.
  `npx skills add Vonage/video-api-ai-skills --skill vonage-video-api-active-speaker`
- `vonage-video-api-reconnection` — how the SDK recovers from network drops and server rotation, and
  when the app may rejoin.
  `npx skills add Vonage/video-api-ai-skills --skill vonage-video-api-reconnection`
- `vonage-video-api-media-processors` — advanced noise suppression, background blur and background
  replacement on the publisher: where each runs, the support checks, and keeping the controls and
  the user's choice right.
  `npx skills add Vonage/video-api-ai-skills --skill vonage-video-api-media-processors`
- `vonage-video-api-archiving` — recording a session: routed media, composed or individual-stream
  output, layouts, and the status webhook that reports when the file is ready.
  `npx skills add Vonage/video-api-ai-skills --skill vonage-video-api-archiving`
- `vonage-video-api-post-call-transcription` — a transcript and optional summary produced from an
  archive after the call.
  `npx skills add Vonage/video-api-ai-skills --skill vonage-video-api-post-call-transcription`
- `vonage-video-api-go-live` — production readiness audit before launch or cutover.
  `npx skills add Vonage/video-api-ai-skills --skill vonage-video-api-go-live`
- `vonage-video-api-diagnostics` — triaging failures and building a support bundle.
  `npx skills add Vonage/video-api-ai-skills --skill vonage-video-api-diagnostics`
- `vonage-video-api-enterprise-network` — proxies, TURN and firewalls on restrictive networks.
  `npx skills add Vonage/video-api-ai-skills --skill vonage-video-api-enterprise-network`
