# Recipe: reconnection

Mapping IDs: `participant-reconnecting`, `participant-state`
Depends on: `recipe-connect-disconnect.md` (session lifecycle: `sessionReconnecting`, `sessionReconnected`, `sessionDisconnected`), `recipe-subscribe.md` (a Subscriber per remote stream), `recipe-publish-unpublish.md` (the local Publisher)
Worked example: [twilio/video-quickstart-js](https://github.com/twilio/video-quickstart-js) at `a6bb119`: `examples/remotereconnection/src/helpers.js`, `examples/remotereconnection/src/index.js`. Match the app's own code by the IDs in Detection, not by these file names.

This recipe ports reconnection states per participant: your own (`localParticipant` `reconnecting` / `reconnected`) and other participants' (`participantReconnecting` / `participantReconnected`). The room-level `room.on('reconnecting' | 'reconnected' | 'disconnected')` and `room.state` are `recipe-connect-disconnect.md`.

## Detection

| ID | Scanner matches | Also find by reading |
|---|---|---|
| `participant-reconnecting` | `.on('participantReconnecting' \| 'participantReconnected')`; `.on('reconnecting' \| 'reconnected')` on a name containing `participant` | The same events on a variable that holds a participant under another name. Handlers that hide or grey out a participant's tile, or pause something, while it reconnects. |
| `participant-state` | `participant.state` (any name containing `participant`) | Comparisons with `'connected'`, `'reconnecting'`, `'disconnected'`. State values passed on to UI code, as in the example below. |

Nearby IDs ported elsewhere: `room-reconnecting`, `room-state`, `room-disconnected` (`recipe-connect-disconnect.md`); `local-participant` on the same lines is ported here as the session; `participant-tracks`, `track-subscribed`, `attach` (`recipe-subscribe.md`); `local-tracks` (`recipe-publish-unpublish.md`). In the example, `connect-region` (`region: 'au1'`) is `decide`, and `sdk-internals` (the Simulate Reconnection buttons) is `none`: both get a `MIGRATION-GAP` comment unless the user chose otherwise.

## Before (Twilio)

`examples/remotereconnection/src/helpers.js` (JSDoc removed):

```js
function handleRemoteParticipantReconnectionUpdates(room, updateParticipantState) {
  room.on('participantReconnecting', function(participant) {
    updateParticipantState(participant.state);
  });

  room.on('participantReconnected', function(participant) {
    updateParticipantState(participant.state);
  });
}

function handleLocalParticipantReconnectionUpdates(room, updateParticipantState) {
  const localParticipant = room.localParticipant;

  localParticipant.on('reconnecting', function() {
    updateParticipantState(localParticipant.state);
  });

  localParticipant.on('reconnected', function() {
    updateParticipantState(localParticipant.state);
  });
}

exports.handleLocalParticipantReconnectionUpdates = handleLocalParticipantReconnectionUpdates;
exports.handleRemoteParticipantReconnectionUpdates = handleRemoteParticipantReconnectionUpdates;
```

`examples/remotereconnection/src/index.js`. The page joins one room twice: `roomP1` shows its own media in Local View and P2's in Remote View, and `roomP2` publishes the same tracks so that there is a remote participant:

```js
const Video = require('twilio-video');
const getRoomCredentials = require('../../util/getroomcredentials');
const helpers = require('./helpers');
const handleLocalParticipantReconnectionUpdates = helpers.handleLocalParticipantReconnectionUpdates;
const handleRemoteParticipantReconnectionUpdates = helpers.handleRemoteParticipantReconnectionUpdates;

const p1Media = document.getElementById('p1-media');
const p2Media = document.getElementById('p2-media');
const P1simulateReconnection = document.getElementById('p1-simulate-reconnection');
const P2simulateReconnection = document.getElementById('p2-simulate-reconnection');

// Update UI to indicate remote side room state changes
const onRoomStateChange = (participant, newState) => {
  const oldRoomState = document.querySelector(`#${participant} div.current`)
  if (oldRoomState) {
    oldRoomState.classList.remove('current');
  }

  const newRoomState = document.querySelector(`#${participant} div.${newState}`)
  newRoomState.classList.add('current');
}

//Get the Tracks of the given Participant.
function getTracks(participant) {
  return Array.from(participant.tracks.values()).filter(function(publication) {
    return publication.track;
  }).map(function(publication) {
    return publication.track;
  });
}

(async function() {
  // (code snippet loading left out)

  // Get the credentials to connect to the Room.
  const credsP1 = await getRoomCredentials();
  const credsP2 = await getRoomCredentials();

  // Create Local Tracks
  const localTracks = await Video.createLocalTracks();

  // Create room instance and name for participants to join.
  const roomP1 = await Video.connect(credsP1.token, {
    region: 'au1',
    tracks: localTracks,
  });

  // Set room name for participant 2 to join.
  const roomName = roomP1.name;

  // Appends video/audio tracks when LocalParticipant is connected.
  getTracks(roomP1.localParticipant).forEach(track => {
    p1Media.appendChild(track.attach());
  });

  // Appends video/audio tracks when LocalParticipant is subscribed.
  roomP1.on('trackSubscribed', track => {
    p2Media.appendChild(track.attach());
  });

  // Connecting remote participants.
  const roomP2 = await Video.connect(credsP2.token, {
    name: roomName,
    region: 'au1',
    tracks: localTracks
  });

  // Simulate reconnection button functionalities, adding in region in order to extend reconnection time
  P1simulateReconnection.onclick = () => {
    roomP1._signaling._transport._twilioConnection._close({ code: 4999, reason: 'simulate-reconnect'});
  }

  P2simulateReconnection.onclick = () => {
    roomP2._signaling._transport._twilioConnection._close({ code: 4999, reason: 'simulate-reconnect'});
  }

  // Remote room listening on remote participant's (P1) reconnection state
  handleRemoteParticipantReconnectionUpdates(roomP1, state => {
    onRoomStateChange('p2', state);
  });

  handleLocalParticipantReconnectionUpdates(roomP1, state => {
    onRoomStateChange('p1', state);
  });

  // Disconnect from the Room
  window.onbeforeunload = () => {
    roomP1.disconnect();
    roomP2.disconnect();
    roomName = null;
  }
}());
```

## After (Vonage)

`helpers.js`. Vonage has no participant state, so each helper passes the state its events mean. Your own state comes from the session. For another participant, Vonage has no event about their connection to the session; the Subscriber for their stream reports when that stream is interrupted and when it resumes, so the remote helper takes a Subscriber:

```js
// Call for each Subscriber, right after session.subscribe().
function handleRemoteParticipantReconnectionUpdates(subscriber, updateParticipantState) {
  // The stream stopped arriving, and the SDK is reconnecting it.
  subscriber.on('disconnected', function() {
    updateParticipantState('reconnecting');
  });

  // Also fires once when the Subscriber first connects.
  subscriber.on('connected', function() {
    updateParticipantState('connected');
  });
}

function handleLocalParticipantReconnectionUpdates(session, updateParticipantState) {
  session.on('sessionReconnecting', function() {
    updateParticipantState('reconnecting');
  });

  session.on('sessionReconnected', function() {
    updateParticipantState('connected');
  });
}

exports.handleLocalParticipantReconnectionUpdates = handleLocalParticipantReconnectionUpdates;
exports.handleRemoteParticipantReconnectionUpdates = handleRemoteParticipantReconnectionUpdates;
```

`index.js`. `OT.initSession()` returns the same Session for a `sessionId`, so one page is one participant: Local View shows this tab, and Remote View shows the participant in a second tab opened with the same `?room=`. `getTracks()` goes: the Publisher and the Subscriber render the media. `getRoomCredentials(roomName)` is the port of `examples/util/getroomcredentials.js` in `recipe-data-messages.md`.

```js
const OT = require('@vonage/client-sdk-video');
const getRoomCredentials = require('../../util/getroomcredentials');
const helpers = require('./helpers');
const handleLocalParticipantReconnectionUpdates = helpers.handleLocalParticipantReconnectionUpdates;
const handleRemoteParticipantReconnectionUpdates = helpers.handleRemoteParticipantReconnectionUpdates;

const p1Media = document.getElementById('p1-media');
const p2Media = document.getElementById('p2-media');
const P1simulateReconnection = document.getElementById('p1-simulate-reconnection');
const P2simulateReconnection = document.getElementById('p2-simulate-reconnection');

// Update UI to indicate remote side room state changes
const onRoomStateChange = (participant, newState) => {
  const oldRoomState = document.querySelector(`#${participant} div.current`)
  if (oldRoomState) {
    oldRoomState.classList.remove('current');
  }

  const newRoomState = document.querySelector(`#${participant} div.${newState}`)
  newRoomState.classList.add('current');
}

(async function() {
  // (code snippet loading unchanged)

  // One participant per page: a second tab with the same ?room= is the remote participant.
  const params = new URLSearchParams(window.location.search);
  const roomName = params.get('room') || `remotereconnection-${Math.random().toString(36).slice(2, 10)}`;
  params.set('room', roomName);
  window.history.replaceState(null, '', `?${params}`);

  // Get the credentials to connect to the Room.
  const creds = await getRoomCredentials(roomName);

  // MIGRATION-GAP(connect-region): signaling region 'au1' not ported — see migration plan
  const session = OT.initSession(creds.applicationId, creds.sessionId);

  // Remote View, registered before connect() so a participant already in the room is shown.
  session.on('streamCreated', ({ stream }) => {
    const subscriber = session.subscribe(stream, undefined, { insertDefaultUI: false }, error => {
      if (error) {
        console.warn('Could not subscribe:', error.message);
      }
    });
    subscriber.on('videoElementCreated', ({ element }) => {
      p2Media.appendChild(element);
    });

    // Remote View listening on the remote participant's reconnection state
    handleRemoteParticipantReconnectionUpdates(subscriber, state => {
      onRoomStateChange('p2', state);
    });
  });

  // The remote participant left, or could not reconnect (reason 'networkDisconnected').
  // The SDK removes the Subscriber's element. Reset the state for the next participant.
  session.on('streamDestroyed', () => {
    onRoomStateChange('p2', 'connected');
  });

  handleLocalParticipantReconnectionUpdates(session, state => {
    onRoomStateChange('p1', state);
  });

  // MIGRATION-GAP(sdk-internals): Simulate Reconnection not ported — see migration plan
  P1simulateReconnection.hidden = true;
  P2simulateReconnection.hidden = true;

  try {
    await session.connect.promise(creds.token);
  } catch (error) {
    // OT_AUTHENTICATION_ERROR (bad or expired token), OT_CONNECT_FAILED (network or firewall), ...
    console.warn('Could not connect:', error.name, error.message);
    return;
  }

  // Disconnect from the Session
  window.onbeforeunload = () => {
    session.disconnect();
  }

  // Twilio's connect() published localTracks (recipe-publish-unpublish.md); Local View shows them.
  const publisher = OT.initPublisher(undefined, { insertDefaultUI: false });
  publisher.on('videoElementCreated', ({ element }) => {
    p1Media.appendChild(element);
  });
  try {
    await session.publish.promise(publisher);
  } catch (error) {
    // Release the camera and microphone. This tab still sees the other participant.
    publisher.destroy();
    console.warn('Could not publish:', error.name);
  }
}());
```

`public/index.html` needs no change. The hidden buttons can be removed with the `MIGRATION-GAP` comments kept in `index.js`.

General mapping for other apps:

| Twilio | Vonage |
|---|---|
| `localParticipant.on('reconnecting')` / `on('reconnected')` | `session.on('sessionReconnecting')` / `session.on('sessionReconnected')` |
| `localParticipant.state` | The state the app last set from `sessionConnected`, `sessionReconnecting`, `sessionReconnected`, `sessionDisconnected` (same as `room-state`) |
| `room.on('participantReconnecting', participant)` | Subscriber `disconnected`, for each Subscriber of that participant's streams. Register when subscribing; find the participant with `subscriber.stream.connection`. |
| `room.on('participantReconnected', participant)` | Subscriber `connected` |
| `remoteParticipant.on('reconnecting' \| 'reconnected')` | The same Subscriber events |
| Remote `participant.state` | The app's own map, keyed by `stream.connection.connectionId`, set from the Subscriber events above and cleared on `connectionDestroyed` |
| `participantDisconnected` after a failed reconnection | `connectionDestroyed` and `streamDestroyed` with `event.reason === 'networkDisconnected'` (`'clientDisconnected'` is a normal leave) |

## What behaves differently

- **No participant state.** Twilio participants carry `state`. Vonage has no state on a Connection, Stream, or Subscriber: keep the value the app last set from events.
- **Remote reconnection is reported per stream, by your Subscriber.** Twilio tells every participant that someone's signaling connection is reconnecting. Vonage does not report another client's connection to the session. Instead, as the [joining a session guide](https://developer.vonage.com/en/video/guides/joining-session) describes, the Subscribers of a reconnecting client's streams report the drop: a Subscriber fires `disconnected` when its stream stops arriving and the SDK starts reconnecting it, `connected` when it resumes, and `destroyed` if it cannot be restored. A participant who publishes nothing has no Subscriber and gives no reconnection events; they only appear in `connectionDestroyed` if they never come back.
- **The cause can be on either side.** Subscriber `disconnected` means the stream from that participant to you is interrupted. It fires when the publisher's network drops, but also when yours does: while your session is reconnecting, every Subscriber can show `disconnected`. Twilio fires `participantReconnecting` only for the participant whose connection dropped. If the UI must tell the two apart, ignore Subscriber `disconnected` while your own session is reconnecting.
- **`connected` fires on first connect.** The Subscriber fires `connected` once when its media first connects, not only after `disconnected`. Twilio fires `participantReconnected` only after `participantReconnecting`.
- **Failure ends differently.** A Twilio participant that fails to reconnect fires `participantDisconnected`. With Vonage, their streams end with `streamDestroyed` and their connection with `connectionDestroyed`, both with reason `'networkDisconnected'`, after the platform detects the loss. The SDK destroys the Subscriber and removes its element.
- **Your own reconnection keeps everything.** During `sessionReconnecting`, the Publisher and Subscribers stay; the SDK reconnects them after `sessionReconnected`. Only `sessionDisconnected` ends the call (`recipe-connect-disconnect.md`).
- **Server rotation.** With session migration (`OT.initSession(applicationId, sessionId, { sessionMigration: true })`), Vonage moves the client to another server without any reconnection events. Without it, the client gets `sessionDisconnected` with reason `'serverRotation'`.
- **No way to simulate it.** Twilio's example closes the private signaling transport. Vonage has no public or private equivalent; test by turning the network off (see below).

## Pitfalls

- **Ending the call or removing the tile on Subscriber `disconnected`.** It is transient. Keep the Subscriber and its element; show a reconnecting indicator. Remove the tile on `streamDestroyed`.
- **Calling `session.unsubscribe()` and subscribing again on `disconnected`.** The SDK is already reconnecting the stream. Resubscribing restarts the media and can leave two tiles.
- **Expecting `sessionReconnecting` for other participants.** It fires only for this client.
- **Using `session.on('disconnected')` or `session.on('reconnecting')`.** Those are not Session events; nothing fires. The names are `sessionReconnecting`, `sessionReconnected`, `sessionDisconnected`. On the Subscriber, the names are `disconnected` and `connected`.
- **Registering the Subscriber events late.** Add them right after `session.subscribe()`, in the `streamCreated` handler, so an interruption during setup is not missed.
- **Treating the first `connected` as a recovery.** If the UI shows "reconnected" messages, only show them after a `disconnected`.
- **Stale per-participant state.** Delete the participant's entry on `connectionDestroyed`; Vonage never sends a final "disconnected" state for them.

## Check it works

These steps use the buttons and names of the `examples/remotereconnection` app in Twilio's [video-quickstart-js](https://github.com/twilio/video-quickstart-js). In your app, do the same checks with its own buttons and screens.

1. Open the page in tab A, then open the same URL, including `?room=`, on another computer or phone, B. Each Local View shows its own camera, and each Remote View shows the other. Both states say Connected. The Simulate Reconnection buttons are gone.
2. Turn B's network off (Wi-Fi off or cable out) for about 10 seconds, then back on. B's Local View state shows Reconnecting, then Connected. A's Remote View shows Reconnecting while B's video is frozen, then Connected when it resumes. A's Local View stays Connected.
3. Turn B's network off and leave it off. Once the platform reports B gone (`networkDisconnected`), A's Remote View element is removed and its state goes back to the initial Connected.
4. Turn A's own network off for a few seconds. A's Local View shows Reconnecting, then Connected; A's Remote View may show Reconnecting too, as described above.
5. Re-run `detect.mjs`. No `participant-reconnecting` or `participant-state` hits remain in the ported files. `subscriber.on('disconnected', …)` still matches `room-disconnected`: it is Vonage code, so list it as allowed in the plan's Verification plan.
