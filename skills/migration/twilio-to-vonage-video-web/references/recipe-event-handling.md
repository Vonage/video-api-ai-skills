# Recipe: event-handling

Mapping IDs: `participants`, `participant-connected`, `participant-disconnected`, `error-codes`
Depends on: `recipe-connect-disconnect.md` (handlers registered before `session.connect()`, the `sessionDisconnected` handler), `recipe-subscribe.md` (the `participants` map, `participantFor`, `setActiveParticipant`), `recipe-publish-unpublish.md` (the local participant record)
Worked example: [twilio/video-quickstart-js](https://github.com/twilio/video-quickstart-js) at `a6bb119`: `quickstart/src/joinroom.js`, `quickstart/src/userfriendlyerror.js`, `examples/reconnection/src/helpers.js`. Match the app's own code by the IDs in Detection, not by these file names.

This recipe ports participants joining and leaving, the list of participants in the room, and error handling that keys on Twilio error codes or browser error names. The local client's own reconnection is `recipe-connect-disconnect.md`; a remote participant's reconnection is `recipe-reconnection.md`.

## Detection

| ID | Scanner matches | Also find by reading |
|---|---|---|
| `participant-connected` | `.on('participantConnected')` | The loop over `room.participants` right after connect that handles participants already in the room (reported as `participants`). Listeners registered on the participant inside the handler (`participant.on('trackSubscribed')`, …) belong to the recipe of their own ID. |
| `participant-disconnected` | `.on('participantDisconnected')`, `.on('disconnected')` on a name containing `participant` | The cleanup the handler calls: removing the participant's container, unpinning it, clearing the main stage. |
| `participants` | `.participants` | Counts (`room.participants.size`), lookups (`room.participants.get(sid)`), and the loop over them in the room's `disconnected` handler. |
| `error-codes` | `TwilioError`, `.code === 2xxxx` / `5xxxx` | `switch (error.code)` with `case 53105:` (the scanner only matches `===`). Lookups keyed on browser `getUserMedia` error names (`NotAllowedError`, `NotFoundError`, `NotReadableError`, `OverconstrainedError`), which Twilio passes through unchanged, have no scanner hit (the example's `userfriendlyerror.js` is one). |

Nearby IDs ported elsewhere: `room-disconnected` and `room-reconnecting` are `recipe-connect-disconnect.md`, which also ports the reconnection example's error codes (the table below says where each one goes); `participant-reconnecting` and `participant-state` are `recipe-reconnection.md`; `identity` and `participant-sid` are `direct`; `track-subscribed` is `recipe-subscribe.md`; `dominant-speaker` (an active-speaker main stage, `setCurrentActiveParticipant` in the example) is a `decide` row.

## Before (Twilio)

Participants joining and leaving, `quickstart/src/joinroom.js` (JSDoc removed). `participantConnected` also handles tracks, which `recipe-subscribe.md` ports:

```js
function setCurrentActiveParticipant(room) {
  const { dominantSpeaker, localParticipant } = room;
  setActiveParticipant(dominantSpeaker || localParticipant);
}

function participantConnected(participant, room) {
  // Set up the Participant's media container.
  setupParticipantContainer(participant, room);
  // ...track handling: recipe-subscribe.md
}

function participantDisconnected(participant, room) {
  // If the disconnected Participant was pinned as the active Participant, then
  // unpin it so that the active Participant can be updated.
  if (activeParticipant === participant && isActiveParticipantPinned) {
    isActiveParticipantPinned = false;
    setCurrentActiveParticipant(room);
  }

  // Remove the Participant's media container.
  $(`div#${participant.sid}`, $participants).remove();
}

async function joinRoom(token, connectOptions) {
  const room = await connect(token, connectOptions);
  // ...

  // Handle the LocalParticipant's media.
  participantConnected(room.localParticipant, room);

  // Subscribe to the media published by RemoteParticipants already in the Room.
  room.participants.forEach(participant => {
    participantConnected(participant, room);
  });

  // Subscribe to the media published by RemoteParticipants joining the Room later.
  room.on('participantConnected', participant => {
    participantConnected(participant, room);
  });

  // Handle a disconnected RemoteParticipant.
  room.on('participantDisconnected', participant => {
    participantDisconnected(participant, room);
  });

  // Set the current active Participant.
  setCurrentActiveParticipant(room);
  // ...

  return new Promise((resolve, reject) => {
    // ...
    room.once('disconnected', (room, error) => {
      // ...
      // Handle the disconnected LocalParticipant.
      participantDisconnected(room.localParticipant, room);

      // Handle the disconnected RemoteParticipants.
      room.participants.forEach(participant => {
        participantDisconnected(participant, room);
      });
      // ...
    });
  });
}
```

Friendly error messages, `quickstart/src/userfriendlyerror.js` (message text shortened). The keys are browser `getUserMedia` error names, which Twilio rejects with unchanged:

```js
const USER_FRIENDLY_ERRORS = {
  NotAllowedError: () => {
    return '<b>Causes: </b><br>1. The user has denied permission ...';
  },
  NotFoundError: () => {
    return '<b>Cause: </b><br>1. The user has disabled the input device ...';
  },
  NotReadableError: () => {
    return '<b>Cause: </b><br>The browser could not start media capture ...';
  },
  OverconstrainedError: error => {
    return error.constraint === 'deviceId'
      ? '<b>Cause: </b><br>Your saved microphone or camera is no longer available. ...'
      : '<b>Cause: </b><br>Could not satisfy the requested media constraints. ...';
  },
  TypeError: () => {
    return '<b>Cause: </b><br><code>navigator.mediaDevices</code> does not exist. ...';
  }
};

function getUserFriendlyError(error) {
  const errorName = [error.name, error.constructor.name].find(errorName => {
    return errorName in USER_FRIENDLY_ERRORS;
  });
  return errorName ? USER_FRIENDLY_ERRORS[errorName](error) : error.message;
}
```

The reconnection example's codes (`20104`, `53000`, `53204` on `disconnected`; `53001`, `53405` on `reconnecting`) are shown and ported in `recipe-connect-disconnect.md`.

## After (Vonage)

Participants joining and leaving, `joinroom.js`. Register these with the other session handlers, right after `OT.initSession()` and before `session.connect()`. `participantFor` (from `recipe-subscribe.md`) creates the participant's record and container, so a participant appears as soon as they connect, before they publish:

```js
// Replaces both the room.participants loop and the participantConnected listener. It fires
// right after connecting for every connection already in the session, then for each one that
// joins later. Your own connection is one of them.
session.on('connectionCreated', ({ connection }) => {
  if (connection.connectionId === session.connection.connectionId) {
    return; // The local participant is set up in joinRoom: recipe-publish-unpublish.md.
  }
  participantFor(connection);
});

// reason: 'clientDisconnected', 'networkDisconnected', 'forceDisconnected', 'mediaIdle'
// or 'serverRotation'. Never fires for your own connection.
session.on('connectionDestroyed', ({ connection }) => {
  const participant = participants.get(connection.connectionId);
  if (participant) {
    participants.delete(connection.connectionId);
    participantDisconnected(participant);
  }
});
```

The functions they call. `setCurrentActiveParticipant` needs the local participant, so the record `joinRoom` creates (`recipe-publish-unpublish.md`) moves to module scope: assign it with `localParticipant = { ... }` instead of declaring a `const` there.

```js
// The local participant's record, assigned in joinRoom.
let localParticipant = null;

function setCurrentActiveParticipant() {
  // Twilio: room.dominantSpeaker || room.localParticipant. Dominant speaker is the
  // `dominant-speaker` decision; unless it is ported, the main stage shows the local participant.
  setActiveParticipant(localParticipant);
}

function participantDisconnected(participant) {
  // Twilio's dominant speaker also moved the main stage off a participant who left.
  // Without it, replace whoever is shown there, pinned or not.
  if (activeParticipant === participant) {
    isActiveParticipantPinned = false;
    setCurrentActiveParticipant();
  }

  // Remove the Participant's media container.
  $(`div#${participant.sid}`, $participants).remove();
}
```

In `joinRoom`, drop `participantConnected(room.localParticipant, room)` (the local participant is set up after publishing) and the `room.participants` loop, and call `setCurrentActiveParticipant()` once `localParticipant` is assigned.

When this client leaves, the SDK fires no `connectionDestroyed` for the others. Replace the loops in the `sessionDisconnected` handler from `recipe-connect-disconnect.md` by clearing the list, and do the same where `joinRoom` empties `$participants` after a failed publish:

```js
session.once('sessionDisconnected', event => {
  window.onbeforeunload = null;

  // Replaces participantDisconnected for the local and every remote participant.
  // The SDK has already destroyed the Publisher and every Subscriber.
  participants.clear();
  localParticipant = null;
  $participants.empty();
  $activeVideo.get(0).srcObject = null;
  window.room = null;
  // ...resolve or reject: recipe-connect-disconnect.md
});
```

Friendly error messages, `userfriendlyerror.js`. Vonage reports camera and microphone failures with its own `OT_*` names, so the keys change; the messages stay:

```js
const USER_FRIENDLY_ERRORS = {
  OT_USER_MEDIA_ACCESS_DENIED: () => {
    return '<b>Causes: </b><br>1. The user has denied permission ...';
  },
  OT_NO_DEVICES_FOUND: () => {
    return '<b>Cause: </b><br>1. The user has disabled the input device ...';
  },
  OT_HARDWARE_UNAVAILABLE: () => {
    return '<b>Cause: </b><br>The browser could not start media capture ...';
  },
  // Vonage asks for the device ID as an exact constraint and for resolution and frame rate
  // as ideal ones, so this means the saved device is gone.
  OT_CONSTRAINTS_NOT_SATISFIED: () => {
    return '<b>Cause: </b><br>Your saved microphone or camera is no longer available. ...';
  },
  insecureContext: () => {
    return '<b>Cause: </b><br><code>navigator.mediaDevices</code> does not exist. ...';
  }
};

function getUserFriendlyError(error) {
  let errorName = error.name;
  // Outside a secure context (https or localhost) there is no navigator.mediaDevices.
  // Vonage reports that as OT_USER_MEDIA_ACCESS_DENIED in Chrome and OT_NOT_SUPPORTED
  // elsewhere, not as a TypeError.
  if (!window.isSecureContext
    && (errorName === 'OT_USER_MEDIA_ACCESS_DENIED' || errorName === 'OT_NOT_SUPPORTED')) {
    errorName = 'insecureContext';
  }
  return errorName in USER_FRIENDLY_ERRORS ? USER_FRIENDLY_ERRORS[errorName](error) : error.message;
}
```

In the example, the same lookup serves every caller: the device preview (`OT.getUserMedia`), joining (`session.connect`, `session.publish`), and the `sessionDisconnected` errors from `recipe-connect-disconnect.md`, which fall through to `error.message`.

General mapping for other apps:

| Twilio | Vonage |
|---|---|
| `room.on('participantConnected', participant => …)` | `session.on('connectionCreated', ({ connection }) => …)`, skipping `session.connection.connectionId` |
| `room.participants.forEach(…)` right after `connect()` | Nothing: `connectionCreated` fires for each connection already in the session |
| `room.on('participantDisconnected')`, `participant.on('disconnected')` | `session.on('connectionDestroyed', ({ connection, reason }) => …)` |
| `room.participants` (a `Map` keyed by SID) | The app's map keyed by `connection.connectionId`, filled from `connectionCreated` / `connectionDestroyed` |
| `room.participants.size` | `participants.size` (remote participants only, as in Twilio) |
| `room.participants.get(sid)` | `participants.get(connectionId)` |
| Looping `room.participants` in the room's `disconnected` handler | `participants.clear()` in `sessionDisconnected` |
| `participant.identity` / `participant.sid` | `connection.data` / `connection.connectionId` (`direct`) |

Errors:

| Twilio | Vonage |
|---|---|
| `error instanceof TwilioError`, `switch (error.code)` | `switch (error.name)` on the `OT_*` names listed for the call that failed in the [Web SDK error reference](https://vonage.github.io/video-docs/video-js-reference/latest/Error.html) |
| `20101`–`20107` (Access Token invalid, expired, not yet valid, bad signature or grants) from `connect()` | A `session.connect` error. The SDK names it from the server's HTTP status: `OT_AUTHENTICATION_ERROR` (403), `OT_INVALID_SESSION_ID` (400, 404), `OT_INVALID_HTTP_STATUS` (others; a malformed token gets a 401). Fetch a new token for any of them rather than matching one name. |
| `53000`, `53002` (signaling connection failed or timed out) from `connect()` | `OT_CONNECT_FAILED` from `session.connect` |
| `53100`–`53102`, `53106` (room name invalid, room not found) | Room names are the app's own now: the token endpoint validates them. A wrong `sessionId` is `OT_INVALID_SESSION_ID`. |
| `53105` (room full) | `OT_CONNECTION_LIMIT_EXCEEDED` from `session.connect` |
| `53400`–`53407` (media negotiation or connection failed) | `OT_ICE_WORKFLOW_FAILED`, `OT_CREATE_PEER_CONNECTION_FAILED`, `OT_SET_REMOTE_DESCRIPTION_FAILED` from `session.publish` / `session.subscribe` |
| `trackPublicationFailed` / `trackSubscriptionFailed` | The error from `session.publish` / `session.subscribe` |
| `20104`, `53000`, `53204` on the room's `disconnected` (reconnection failed) | `sessionDisconnected` with `reason: 'networkDisconnected'`, without a cause (`recipe-connect-disconnect.md`) |
| `53001`, `53405` on `reconnecting` | `sessionReconnecting`, without a cause (`recipe-connect-disconnect.md`) |
| `53118` (room completed) | No equivalent: a session never ends. A server that ends the call removes each client with `forceDisconnect`, and they get `sessionDisconnected` with `reason: 'forceDisconnected'`. |
| `53205` (duplicate identity) | No equivalent (see Pitfalls) |
| `NotAllowedError`, `SecurityError` | `OT_USER_MEDIA_ACCESS_DENIED` |
| `NotFoundError` | `OT_NO_DEVICES_FOUND` |
| `NotReadableError` | `OT_HARDWARE_UNAVAILABLE` |
| `OverconstrainedError` | `OT_CONSTRAINTS_NOT_SATISFIED` |
| `TypeError` (no `navigator.mediaDevices`, insecure context) | `OT_USER_MEDIA_ACCESS_DENIED` in Chrome, `OT_NOT_SUPPORTED` elsewhere. Check `window.isSecureContext`. |
| Logging every error | `OT.on('exception', ({ code, title, message }) => …)` |

## What behaves differently

- **Your own connection fires `connectionCreated`.** Twilio's `participantConnected` is for remote participants only. Vonage fires `connectionCreated` for every connection in the session, this client's included. `connectionDestroyed` never fires for your own connection; `sessionDisconnected` does.
- **Participants already in the room arrive as events.** Right after `sessionConnected`, the SDK fires `connectionCreated` for every connection in the session, then `streamCreated` for every stream. A `session.connect(token, callback)` callback runs before those events; code after `await session.connect.promise(token)` runs after them.
- **Leaving fires nothing for the others.** When this client disconnects, the SDK drops the other connections without `connectionDestroyed` events. Twilio apps often loop over `room.participants` in the `disconnected` handler (the example does); the Vonage app clears its own map in `sessionDisconnected`.
- **A reason comes with every leave.** `connectionDestroyed` carries `reason`: `clientDisconnected` (left, or closed the tab), `networkDisconnected` (the network dropped and the client did not reconnect), `forceDisconnected` (a moderator or the server removed it), `mediaIdle` (nothing published or subscribed for 4 hours), `serverRotation`. Twilio gives no reason.
- **A connection is any client with a token.** As in Twilio, participants who don't publish are in the list. Server-side features that join a session, such as SIP calls and Experience Composer, are connections too. Tell them apart by the `data` the server put in their token.
- **Large sessions can turn the events off.** `OT.initSession(applicationId, sessionId, { connectionEventsSuppressed: true })`, used for large interactive broadcasts, stops `connectionCreated` and `connectionDestroyed` for other clients. Participants are then known only from their streams (`participantFor` in `streamCreated`, `recipe-subscribe.md`).
- **Errors are named, not numbered.** A Vonage error has a string `name` (`OT_*`) and a `message`. Some also carry a numeric `code`, but the reference marks it deprecated, not every error sets it, and the TypeScript types don't declare it. Twilio errors are `TwilioError`s identified by `code`.
- **Browser errors are translated.** Twilio passes `getUserMedia` errors through unchanged. Vonage maps them to `OT_*` names in `OT.initPublisher`, `session.publish`, and `OT.getUserMedia`.
- **Errors arrive where the call was made.** Each call reports its own failure in its callback or Promise (`session.connect`, `OT.initPublisher`, `session.publish`, `session.subscribe`, `session.signal`). The SDK also dispatches its errors as `exception` events on `OT`, so the same failure reaches both. Use `exception` for logging only.

## Pitfalls

- **Not skipping your own connection.** You show up in your own participant list with an empty tile, and every count is one too high.
- **Registering after connect.** `connectionCreated` for the participants already in the room fires right after connecting. Register it with the other handlers before `session.connect()`.
- **Keeping the map across calls.** Without `participants.clear()` on `sessionDisconnected`, records from the last call stay in the map after rejoining. Twilio rebuilt `room.participants` for each Room.
- **Leaving a departed participant on the main stage.** Twilio's dominant speaker moved the stage when the speaker left. Without it, a participant who leaves while shown there stays as a frozen or black frame unless `participantDisconnected` replaces them.
- **Counting connections as people.** SIP calls, Experience Composer, and a user's second tab are connections. Filter by the token `data` if the count or the list must mean people.
- **Relying on duplicate-identity kicks.** Twilio disconnects the older participant when a second one joins with the same identity (`53205`). Vonage lets both stay connected: the same person in two tabs appears twice. If the app depended on this, enforce it in the token endpoint, or remove the older connection server-side with `forceDisconnect`.
- **Porting numeric checks to `error.code`.** `code` is deprecated, and `error.code === 1004` matches some Vonage errors and silently misses others. Compare `error.name`.
- **Keeping browser error names.** `NotAllowedError` and the others never reach a Vonage app, so every device failure falls through to the raw message.
- **Showing `exception` events as UI.** The failure also reaches the call's callback or Promise, so the user sees it twice.

## Check it works

These steps use the buttons and names of the `quickstart` app in Twilio's [video-quickstart-js](https://github.com/twilio/video-quickstart-js). In your app, do the same checks with its own buttons and screens.

1. Join from browser A, then from B. A shows B's container; B shows A's. Neither shows a container for itself twice: `document.querySelectorAll('#participants > .participant').length` is 2 in each.
2. Join from a third browser C, then close C's tab. Within a few seconds C's container disappears from A and B.
3. In A, click B's thumbnail to pin B on the main stage, then leave from B. A's main stage switches to A's own video.
4. Leave from A and join again. A's container count matches the number of browsers in the room.
5. Block camera access for the site in A and join. The error modal shows the denied-permission text, not `OT_USER_MEDIA_ACCESS_DENIED: …`. Choose a camera, disconnect it, and join: the modal shows the device-not-available text.
6. Open the app from another device by the server's LAN IP over `http`. Joining shows the `navigator.mediaDevices` text.
7. Re-run `detect.mjs`. No `participants`, `participant-connected`, `participant-disconnected`, or `error-codes` hits remain in the ported files.
