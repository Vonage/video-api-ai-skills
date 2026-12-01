# Recipe: connect-disconnect

Mapping IDs: `connect`, `disconnect`, `room-disconnected`, `room-reconnecting`, `room-state`, `room-name`
Depends on: `recipe-token-server.md` (the `/token` endpoint that returns `{ applicationId, sessionId, token, identity }`). Every other client recipe assumes a connected `session`, so apply this one right after it.
Worked example: [twilio/video-quickstart-js](https://github.com/twilio/video-quickstart-js) at `a6bb119`: `quickstart/src/index.js`, `quickstart/src/joinroom.js`, `examples/reconnection/src/helpers.js`. Match the app's own code by the IDs in Detection, not by these file names.

This recipe sends the room name with the token request, reads the JSON credentials, connects and disconnects, and ports the session lifecycle events. Publishing local media is `recipe-publish-unpublish.md`. Rendering remote media is `recipe-subscribe.md`.

## Detection

| ID | Scanner matches | Also find by reading |
|---|---|---|
| `connect` | `connect(token, …)`, `Video.connect(`, `name: roomName` and `.name = roomName` in connect options, `tracks: []` | Where the options object is built when it is not next to the call (often another module, such as a config file or a hook that builds `connectOptions`). Callers that `await` the Room. |
| `room-name` | `room.name`, `room.sid` | The room name the user typed, used as a key, in a URL, or in the UI. |
| `disconnect` | `room.disconnect(` | Leave buttons and `beforeunload` / `pagehide` handlers that call it. |
| `room-disconnected` | `.on('disconnected', …)` / `.once(…)` on anything that is not a participant | The handler body: stopping local tracks, removing participants, resolving or rejecting the call's Promise, error UI. |
| `room-reconnecting` | `.on('reconnecting')` / `.on('reconnected')` on anything that is not a participant | The UI shown while reconnecting. |
| `room-state` | `room.state` | Comparisons with `'connected'`, `'reconnecting'`, `'disconnected'`. |

Nearby IDs ported elsewhere: `token` is `recipe-token-server.md`, the server side and the request contract; this recipe changes the client's request to match (a quoted `'/token` path still matches `token`). `logger` and `is-supported` are `direct`; Twilio error codes in the disconnect handler (`20104`, `53000`, `53204`) are `error-codes` (`recipe-event-handling.md`); the `audio` / `video` connect options are `local-tracks` (`recipe-publish-unpublish.md`).

## Before (Twilio)

Fetching the token and passing the room name, `quickstart/src/index.js`:

```js
const response = await fetch(`/token?identity=${identity}`);
const token = await response.text();
connectOptions.name = roomName;
await joinRoom(token, connectOptions);
```

Connect, leave, and the end of the call, `quickstart/src/joinroom.js`:

```js
async function joinRoom(token, connectOptions) {
  const logger = Logger.getLogger('twilio-video');
  logger.setLevel('debug');

  const room = await connect(token, connectOptions);
  window.room = room;

  participantConnected(room.localParticipant, room);
  room.participants.forEach(participant => {
    participantConnected(participant, room);
  });
  room.on('participantConnected', participant => {
    participantConnected(participant, room);
  });

  $leave.click(function onLeave() {
    $leave.off('click', onLeave);
    $togglePip.off('click', togglePipButtonHandler);
    room.disconnect();
  });

  return new Promise((resolve, reject) => {
    window.onbeforeunload = () => {
      room.disconnect();
    };

    room.once('disconnected', (room, error) => {
      window.onbeforeunload = null;
      localVideoTrack.stop();
      participantDisconnected(room.localParticipant, room);
      room.participants.forEach(participant => {
        participantDisconnected(participant, room);
      });
      $activeVideo.get(0).srcObject = null;
      window.room = null;

      if (error) {
        reject(error);
      } else {
        resolve();
      }
    });
  });
}
```

Reconnection, `examples/reconnection/src/helpers.js`:

```js
function setupReconnectionUpdates(room, updateRoomState) {
  room.on('disconnected', (room, error) => {
    if (error.code === 20104) {
      console.log('Signaling reconnection failed due to expired AccessToken!');
    } else if (error.code === 53000) {
      console.log('Signaling reconnection attempts exhausted!');
    }
    updateRoomState(room.state);
  });

  room.on('reconnected', function() {
    updateRoomState(room.state);
  });

  room.on('reconnecting', function(error) {
    updateRoomState(room.state);
  });
}
```

## After (Vonage)

The server side (credentials, a session per room name, the token, env and config) is `recipe-token-server.md`. Its `/token` route now needs `roomName` and returns JSON.

Fetching the credentials. The room name moves from the connect options to the token request:

```js
const params = new URLSearchParams({ identity, roomName });
const response = await fetch(`/token?${params}`);
if (!response.ok) {
  throw new Error(`Could not get a token (${response.status})`);
}
const credentials = await response.json();
await joinRoom(credentials, connectOptions);
```

Connect, leave, and the end of the call:

```js
const OT = require('@vonage/client-sdk-video');

const DISCONNECT_MESSAGES = {
  forceDisconnected: 'You were removed from the room.',
  mediaIdle: 'You were disconnected because nothing was published or subscribed to for 4 hours.',
  networkDisconnected: 'Your network connection was lost and could not be restored.',
  serverRotation: 'The connection was moved to another server. Please join again.'
};

async function joinRoom({ applicationId, sessionId, token, identity }, connectOptions) {
  OT.setLogLevel(OT.DEBUG);

  // OT.initSession() returns the same Session object for a sessionId every time, also after it
  // disconnected, and the Session keeps every handler added to it. Joining the same room again
  // in this page would add a second set, and every event would be handled twice. So this call's
  // handlers go in one object that is removed when the call ends or fails to start.
  // sessionMigration keeps the call connected through Vonage server rotation (off by default).
  const session = OT.initSession(applicationId, sessionId, { sessionMigration: true });
  const sessionHandlers = {
    // Session handlers for this call: recipe-subscribe.md, recipe-event-handling.md.
    // Added before connect(): the events for participants and streams already in the
    // room fire right after connecting.
  };
  const removeSessionHandlers = () => {
    session.off(sessionHandlers);
    session.off('sessionDisconnected', removeSessionHandlers);
  };
  session.on(sessionHandlers);
  // Every end of the call, including a disconnect before the teardown below is registered
  // (a failed publish in recipe-publish-unpublish.md).
  session.on('sessionDisconnected', removeSessionHandlers);

  try {
    await session.connect.promise(token);
  } catch (error) {
    removeSessionHandlers();
    throw error;
  }
  window.room = session;

  // Publish local media here: recipe-publish-unpublish.md.

  $leave.click(function onLeave() {
    $leave.off('click', onLeave);
    $togglePip.off('click', togglePipButtonHandler);
    session.disconnect();
  });

  return new Promise((resolve, reject) => {
    const onBeforeUnload = () => session.disconnect();
    window.addEventListener('beforeunload', onBeforeUnload);

    session.once('sessionDisconnected', event => {
      window.removeEventListener('beforeunload', onBeforeUnload);

      // The SDK has already destroyed the Publisher (releasing the camera and microphone)
      // and every Subscriber (removing their video elements). Clean up the app's own UI.
      $participants.empty();
      $activeVideo.get(0).srcObject = null;
      window.room = null;

      if (event.reason === 'clientDisconnected') {
        resolve();
      } else {
        reject(new Error(DISCONNECT_MESSAGES[event.reason] || `Disconnected (${event.reason}).`));
      }
    });
  });
}
```

Reconnection. Vonage has no state property, so the app keeps its own:

```js
function setupReconnectionUpdates(session, updateRoomState) {
  session.on('sessionDisconnected', event => {
    if (event.reason === 'networkDisconnected') {
      console.log('Reconnection failed!');
    }
    updateRoomState('disconnected');
  });

  session.on('sessionReconnected', function() {
    updateRoomState('connected');
  });

  session.on('sessionReconnecting', function() {
    updateRoomState('reconnecting');
  });
}
```

Where code reads `room.state` outside these handlers, keep the last value passed to `updateRoomState` in a variable and read that. `room.name` becomes the room name the app already has (here `roomName` from the form; keep it in scope or return it with the credentials). `room.sid` becomes `session.sessionId`.

## What behaves differently

- **The room name goes to the server.** A Vonage token is signed for one `sessionId`, which the server creates per room name (`recipe-token-server.md`). The name moves from the `connect()` options to the token request, and `connect()` takes the `sessionId` from the response instead.
- **Connect does less.** Twilio `connect()` captures the camera and microphone from the `audio` / `video` options and publishes them, so it fails when `getUserMedia` fails. Vonage `session.connect()` only joins the session. Capturing and publishing is a separate step that can fail on its own (`recipe-publish-unpublish.md`).
- **Existing participants arrive as events.** After Twilio `connect()` resolves, `room.participants` already lists everyone. Vonage fires `connectionCreated` and `streamCreated` for each existing connection and stream after connecting, so the handlers must exist before `session.connect()`. `connectionCreated` also fires for your own connection.
- **Disconnect cleans up for you.** On `sessionDisconnected`, the SDK destroys your Publishers, which stops the camera and microphone, and destroys every Subscriber, removing its video element. Twilio leaves local tracks running, which is why Twilio apps stop their local tracks when leaving (`localVideoTrack.stop()` in the example). To keep the Publisher (for example a self-view after leaving), call `event.preventDefault()` in the Publisher's `streamDestroyed` handler. To clean up Subscribers yourself, call `event.preventDefault()` in the `sessionDisconnected` handler.
- **Why the call ended.** Twilio passes a `TwilioError` (`undefined` when the user left). Vonage passes `event.reason`: `clientDisconnected` (this client called `disconnect()`), `forceDisconnected` (a moderator removed it), `networkDisconnected` (reconnection failed), `mediaIdle` (no publishing or subscribing for 4 hours after connecting), `serverRotation` (moved by Vonage server rotation; `OT.initSession(applicationId, sessionId, { sessionMigration: true })` keeps the client connected instead).
- **Reconnection.** Same three states. Twilio `reconnecting` carries an error that tells signaling (`53001`) from media (`53405`) reconnection; Vonage `sessionReconnecting` carries no detail and covers this client's connection only. Publishers and Subscribers reconnect by themselves after `sessionReconnected`. Signals sent while reconnecting are delivered after it, unless sent with `retryAfterReconnect: false`. A remote participant's media interruption is a Subscriber event (`recipe-reconnection.md`).
- **Promises.** `session.connect.promise(token)` resolves when connected and rejects with the connect error, so a Twilio `await connect(...)` stays an `await`. Lifecycle changes (reconnecting, disconnected) stay event listeners.
- **Timing.** `sessionDisconnected` is dispatched asynchronously, after `disconnect()` returns. `session.disconnect()` also returns a Promise that resolves when the event fires.

## Pitfalls

- **Reading the token as text.** The endpoint now returns JSON. `response.text()` passes the whole JSON string to `session.connect()`, which fails with an authentication error.
- **Showing the call screen on `sessionConnected`.** Twilio's `connect()` resolves with a finished Room, so a Twilio app can switch to the call screen and read `room.localParticipant` or `room.name` at once. On Vonage, `sessionConnected` fires before `session.connect` resolves, and publishing comes after that. An app that flips a `connected` flag from `sessionConnected` (often through a store) but sets its room record after `await session.publish(...)` renders the call screen with no record: components that read `room!.localParticipant` throw, and in React without an error boundary the page goes blank on every join. Set the record first and switch screens from it (or from one state that is only set once the record exists). The join smoke test in `SKILL.md` (Report, step 2) catches this.
- **Adding handlers after connect.** Porting the Twilio order (`connect`, then `room.on(...)`) can miss the participants and streams that were already in the room, depending on timing. Register them right after `OT.initSession()`.
- **Joining twice with one Session.** `session.connect()` on a connected or connecting Session only logs a warning. An app that lets the user join again after leaving (the example calls `joinRoom()` again) connects the same Session object again, because `OT.initSession()` returns the existing Session for a `sessionId`: it works once the previous call has disconnected.
- **Handlers piling up across calls.** `OT.initSession()` does not create a new Session for a `sessionId` it has seen: it returns the cached one, with the handlers from earlier calls still attached (`disconnect()` does not remove them). Rejoining the same room in the same page then handles every `streamCreated`, `signal`, and so on twice: two Subscribers per stream, duplicate tiles and messages. Remove the call's handlers when it ends, as above with `sessionHandlers`, including when connecting fails. `once()` handlers that already fired need nothing. Pages that join only once per load are not affected.
- **App state outliving the call.** The same applies to the app's own records keyed by `connectionId` (participant maps, tiles). A participant who stayed in the room keeps their `connectionId` while you leave and rejoin, so a record left from the last call is found again, but its element is gone. Clear these records when the call ends.
- **Treating every disconnect as an error.** `clientDisconnected` is the user leaving. Rejecting on it shows an error after every Leave click.
- **Using Publishers and Subscribers after `sessionDisconnected`.** They are already destroyed. Drop references to them; don't call `destroy()` or `unpublish()` on them again.
- **Debug handles.** `window.room` now holds a Session. Console snippets, tests, or extensions that call `room.participants` or `room.localParticipant` break.

## Check it works

These steps use the buttons and names of the `quickstart` app in Twilio's [video-quickstart-js](https://github.com/twilio/video-quickstart-js). In your app, do the same checks with its own buttons and screens.

1. The token endpoint passes `scripts/check-token.mjs` (`recipe-token-server.md`, Check it works).
2. Open the app and join `demo`. There are no console errors, and `window.room.connection.connectionId` is set.
3. Join `demo` from a second browser or profile. `window.room.sessionId` is the same in both. Once `recipe-publish-unpublish.md` and `recipe-subscribe.md` are applied, each side also sees and hears the other.
4. Click Leave. The room selection modal reappears without an error, `window.room` is `null`, and the camera light turns off.
5. Join again in the same tab, in the same room, while the second browser stays in it. It connects, and the second browser's video appears once (one tile, not two). Leave and rejoin a few more times: still one tile each time.
6. In DevTools, set Network to Offline for a few seconds, then Online. The UI shows reconnecting, then connected. Then stay offline until reconnection fails: the call ends and the modal shows the `networkDisconnected` message.
7. Re-run `detect.mjs`. No `connect`, `disconnect`, `room-disconnected`, `room-reconnecting`, or `room-state` hits remain in the ported files, and the only `token` hits are the `'/token` route on the server and the client's request to it. `session.connect(token, …)` also still matches `connect`. All of these are Vonage code; list them as allowed in the plan's Verification plan.
