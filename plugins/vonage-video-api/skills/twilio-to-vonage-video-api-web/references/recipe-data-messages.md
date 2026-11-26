# Recipe: data-messages

Mapping IDs: `data-track`
Depends on: `recipe-connect-disconnect.md` (a connected `session`, joined with the `{ applicationId, sessionId, token, identity }` response from `recipe-token-server.md`)
Worked example: [twilio/video-quickstart-js](https://github.com/twilio/video-quickstart-js) at `a6bb119`: `examples/datatracks/src/helpers.js`, `examples/datatracks/src/index.js`, `examples/util/getroomcredentials.js`. Match the app's own code by the IDs in Detection, not by these file names.

This recipe ports sending and receiving app data over a Twilio DataTrack (chat, reactions, control messages) to Vonage signaling: `session.signal()` and the `signal:<type>` event.

## Detection

| ID | Scanner matches | Also find by reading |
|---|---|---|
| `data-track` | `LocalDataTrack`, `dataTrack.send(`, `.dataTracks`, `tracks: [dataTrack…]`, `.on('message' \| 'trackMessage')` | The `LocalDataTrack` options (`name`, `ordered`, `maxPacketLifeTime`, `maxRetransmits`). What is sent: strings, or `ArrayBuffer` / typed arrays / `Blob`. `track.kind === 'data'` branches in `trackSubscribed` / `trackPublished` handlers (reported as `track-kind`). The variable the app keeps the published `LocalDataTrack` in, and what enables the send UI. |

Nearby IDs on the same lines: `track-subscribed`, `track-kind`, `track-name`, `publication`, `local-track-published`, and `participants` hits in data-track code are ported here, because a Vonage signal is not a track. Classify them with the ID the scanner gives and write "ported by `recipe-data-messages.md`" in the plan. `participant-connected` / `participant-disconnected` (the "has connected" lines in the example) are `recipe-event-handling.md`; the minimal port is shown below so the example keeps working.

## Before (Twilio)

`examples/datatracks/src/helpers.js` (JSDoc removed):

```js
var Video = require('twilio-video');

async function connectToRoomWithDataTrack(token, roomName) {
  const localDataTrack = new Video.LocalDataTrack({
    name: 'chat',
  });

  const room = await Video.connect(token, {
    name: roomName,
    tracks: [localDataTrack],
  });

  return room;
}

function sendChatMessage(dataTrack, message) {
  dataTrack.send(message);
}

function receiveChatMessages(room, onMessageReceived) {
  room.participants.forEach(function(participant) {
    participant.dataTracks.forEach(function(publication) {
      if (publication.isSubscribed && publication.trackName === 'chat') {
        publication.track.on('message', function(msg) {
          onMessageReceived(msg, participant);
        });
      }
    });
  });

  room.on('trackSubscribed', function(track, publication, participant) {
    if (track.kind === 'data' && track.name === 'chat') {
      track.on('message', function(msg) {
        onMessageReceived(msg, participant);
      });
    }
  });
}

exports.connectToRoomWithDataTrack = connectToRoomWithDataTrack;
exports.sendChatMessage = sendChatMessage;
exports.receiveChatMessages = receiveChatMessages;
```

`examples/util/getroomcredentials.js` (the name lists are unchanged and left out):

```js
async function getRoomCredentials(identity = randomName()) {
  const response = await fetch(`/token?identity=${identity}`);
  const token = await response.text();
  return { identity, token };
}
```

`examples/datatracks/src/index.js`. The page has two chat panels, P1 and P2, that each connect to the room `Chat1`. P2's code is a copy of P1's with `P2` names and is left out here:

```js
const Video = require('twilio-video');
const getRoomCredentials = require('../../util/getroomcredentials');

const {
  sendChatMessage,
  receiveChatMessages,
  connectToRoomWithDataTrack,
} = require('./helpers');

const P1Connect = document.querySelector('input#p1-connectordisconnect');
const p1ChatLog = document.getElementById('p1-chat-log');
const p1MsgText = document.getElementById('p1-usermsg');
const p1Form = document.getElementById('p1-form');
const P1Submit = document.getElementById('P1-msg-submit');

let roomName = 'Chat1';
let roomP1 = null;

async function connectToOrDisconnectFromRoom(event, id, room, roomName) {
  event.preventDefault();
  return room
    ? disconnectFromRoom(id, room)
    : await connectToRoom(id, roomName);
}

async function connectToRoom(id, roomName) {
  const creds = await getRoomCredentials();
  const room = await connectToRoomWithDataTrack(creds.token, roomName);
  id.value = 'Disconnect from Room';
  return room;
}

function disconnectFromRoom(id, room) {
  room.disconnect();
  id.value = 'Connect to Room';
  room = null;
  return room;
}

function createMessages(fromName, message) {
  const pElement = document.createElement('p');
  pElement.className = 'text';
  pElement.classList.add(`${fromName}`);
  pElement.innerText = `${fromName}: ${message}`;
  return pElement;
}

(async function() {
  // (code snippet loading left out)

  // Disabling Submit buttons until after a Participant connects to a room with published data tracks
  P1Submit.disabled = true;

  let P1localDataTrack = null;

  // P1 Submit Click Handler
  function P1SubmitHandler(event) {
    event.preventDefault();
    const msg = p1MsgText.value;
    p1Form.reset();
    p1ChatLog.appendChild(createMessages('P1', msg));
    sendChatMessage(P1localDataTrack, msg);
    p1ChatLog.scrollTop = p1ChatLog.scrollHeight;
  }

  // P1 sends a text message over the Data Track
  P1Submit.addEventListener('click', P1SubmitHandler);

  // Connect P1
  P1Connect.addEventListener('click', async event => {
    event.preventDefault();

    // Appends text to DOM
    function appendText(text) {
      p1ChatLog.appendChild(createMessages('P2', text));
      p1ChatLog.scrollTop = p1ChatLog.scrollHeight;
    }

    // Connect P1 to Room
    let room = await connectToOrDisconnectFromRoom(
      event,
      P1Connect,
      roomP1,
      roomName
    );

    if (room) {
      roomP1 = room;
    } else {
      roomP1 = null;
      P1localDataTrack = null;
      P1Submit.disabled = true;
    }

    if (roomP1) {
      // Once the Data Track has been published, set the P1localDataTrack for use
      roomP1.localParticipant.on('trackPublished', publication => {
        if (publication.track.kind === 'data') {
          P1localDataTrack = publication.track;
          P1Submit.disabled = false;
        }
      });

      // P1 to announce connected RemoteParticipants
      roomP1.on('participantConnected', participant => {
        appendText('has connected');
      });

      // P1 Subscribe to tracks published by remoteParticipants and append them
      receiveChatMessages(roomP1, appendText);

      // P1 to announce disconnected RemoteParticipants.
      roomP1.on('participantDisconnected', participant => {
        appendText('has disconnected');
      });
    }
  });

  // Disconnect from the Room on page unload.
  window.onbeforeunload = function() {
    if (roomP1) {
      roomP1.disconnect();
      roomP1 = null;
    }
  };
})();
```

## After (Vonage)

`helpers.js`. There is no data track to create or publish: any connected client can signal. The track name becomes the signal type, sending returns a Promise, and one session listener receives from every participant, including those already in the room. `connectToRoomWithDataTrack` goes away; the page connects as in `recipe-connect-disconnect.md`.

```js
// The Twilio DataTrack name becomes the signal type.
const CHAT = 'chat';

// Resolves when the server accepted the signal; rejects with an OT error otherwise.
// Sent to every client in the session, including this one (see receiveChatMessages).
function sendChatMessage(session, message) {
  // retryAfterReconnect (default true): a message sent while reconnecting is sent after it.
  return session.signal({ type: CHAT, data: message });
}

// Calls onMessageReceived(message, from). `from` is the sender's Connection
// (identity: from.data), or null for a signal your server sent with the REST API.
function receiveChatMessages(session, onMessageReceived) {
  session.on(`signal:${CHAT}`, function({ data, from }) {
    // Your own broadcasts come back to you. The sender already shows them.
    if (from && from.connectionId === session.connection.connectionId) {
      return;
    }
    onMessageReceived(data, from);
  });
}

exports.sendChatMessage = sendChatMessage;
exports.receiveChatMessages = receiveChatMessages;
```

`examples/util/getroomcredentials.js`. The room name goes to the server with the token request, and the response is JSON (`recipe-connect-disconnect.md`):

```js
async function getRoomCredentials(roomName, identity = randomName()) {
  const params = new URLSearchParams({ identity, roomName });
  const response = await fetch(`/token?${params}`);
  if (!response.ok) {
    throw new Error(`Could not get a token (${response.status})`);
  }
  // { applicationId, sessionId, token, identity }
  return response.json();
}
```

`index.js`. `OT.initSession()` returns the same Session for a `sessionId`, so one page is one participant: the P2 panel and its code go, and a second tab (or browser) is the other participant. Handlers are registered before `connect()`, the Submit button is enabled once connected, and the panel is reset on `sessionDisconnected`, which also covers a dropped network. Messages are labelled with the sender's identity instead of a fixed `P2`. Variables holding the Session are named `session` / `sessionP1` instead of `room` / `roomP1`, so `detect.mjs` does not report `session.disconnect()` as a leftover Twilio `disconnect`:

```js
const OT = require('@vonage/client-sdk-video');
const getRoomCredentials = require('../../util/getroomcredentials');

const {
  sendChatMessage,
  receiveChatMessages,
} = require('./helpers');

const P1Connect = document.querySelector('input#p1-connectordisconnect');
const p1ChatLog = document.getElementById('p1-chat-log');
const p1MsgText = document.getElementById('p1-usermsg');
const p1Form = document.getElementById('p1-form');
const P1Submit = document.getElementById('P1-msg-submit');

let roomName = 'Chat1';
let sessionP1 = null;

async function connectToOrDisconnectFromRoom(event, id, session, roomName, onRoomCreated) {
  event.preventDefault();
  return session
    ? disconnectFromRoom(id, session)
    : await connectToRoom(id, roomName, onRoomCreated);
}

// onRoomCreated(session, identity) adds the session handlers before connect().
async function connectToRoom(id, roomName, onRoomCreated) {
  const creds = await getRoomCredentials(roomName);
  const session = OT.initSession(creds.applicationId, creds.sessionId);
  onRoomCreated(session, creds.identity);
  await session.connect.promise(creds.token);
  id.value = 'Disconnect from Room';
  return session;
}

// The rest of the cleanup runs in the sessionDisconnected handler.
function disconnectFromRoom(id, session) {
  session.disconnect();
  return null;
}

// fromName is now an identity, which can contain spaces, so it can't be a class name.
// className keeps the P1 (you) / P2 (others) styles from index.css.
function createMessages(fromName, message, className) {
  const pElement = document.createElement('p');
  pElement.className = 'text';
  pElement.classList.add(className);
  pElement.innerText = `${fromName}: ${message}`;
  return pElement;
}

(async function() {
  // (code snippet loading unchanged)

  // Disabling the Submit button until the Participant is connected to the session
  P1Submit.disabled = true;

  let P1identity = 'P1';

  // OT.initSession() returns the same Session for a sessionId, also after it disconnected,
  // and keeps its handlers. Add them once, or every message shows twice after reconnecting.
  const preparedRooms = new WeakSet();

  // P1 Submit Click Handler
  async function P1SubmitHandler(event) {
    event.preventDefault();
    const msg = p1MsgText.value;
    p1Form.reset();
    const pElement = createMessages(P1identity, msg, 'P1');
    p1ChatLog.appendChild(pElement);
    p1ChatLog.scrollTop = p1ChatLog.scrollHeight;
    try {
      await sendChatMessage(sessionP1, msg);
    } catch (error) {
      // OT_INVALID_PARAMETER (over 8 kB), OT_RATE_LIMIT_EXCEEDED, OT_NOT_CONNECTED, ...
      pElement.classList.add('failed');
      pElement.innerText += ' (not sent)';
      console.warn('Could not send the message:', error.name, error.message);
    }
  }

  // P1 sends a text message as a signal
  P1Submit.addEventListener('click', P1SubmitHandler);

  // Connect P1
  P1Connect.addEventListener('click', async event => {
    event.preventDefault();

    // Appends text to DOM
    function appendText(text, fromName, className = 'P2') {
      p1ChatLog.appendChild(createMessages(fromName, text, className));
      p1ChatLog.scrollTop = p1ChatLog.scrollHeight;
    }

    function onRoomCreated(session, identity) {
      P1identity = identity;
      if (preparedRooms.has(session)) {
        return;
      }
      preparedRooms.add(session);

      // P1 to announce RemoteParticipants. Also fires for those already in the session.
      session.on('connectionCreated', ({ connection }) => {
        if (connection.connectionId !== session.connection.connectionId) {
          appendText('has connected', connection.data);
        }
      });

      // P1 receives the chat messages of every RemoteParticipant
      receiveChatMessages(session, (message, from) => {
        appendText(message, from ? from.data : 'Server');
      });

      // P1 to announce disconnected RemoteParticipants.
      session.on('connectionDestroyed', ({ connection }) => {
        appendText('has disconnected', connection.data);
      });

      // The call ended: the Leave click, or the network was lost and could not be restored.
      session.on('sessionDisconnected', ({ reason }) => {
        if (reason !== 'clientDisconnected') {
          appendText(`was disconnected (${reason})`, P1identity, 'P1');
        }
        sessionP1 = null;
        P1Submit.disabled = true;
        P1Connect.value = 'Connect to Room';
      });
    }

    // Connect P1 to Room
    P1Connect.disabled = true;
    try {
      sessionP1 = await connectToOrDisconnectFromRoom(
        event,
        P1Connect,
        sessionP1,
        roomName,
        onRoomCreated
      );
    } catch (error) {
      sessionP1 = null;
      console.warn('Could not connect:', error.name, error.message);
    }
    P1Connect.disabled = false;
    P1Submit.disabled = !sessionP1;
  });

  // Disconnect from the Room on page unload.
  window.onbeforeunload = function() {
    if (sessionP1) {
      sessionP1.disconnect();
      sessionP1 = null;
    }
  };
})();
```

In `public/index.html`, remove the P2 panel (`p2-connectordisconnect`, `p2-chat-log`, `p2-form`, `P2-msg-submit`). The token endpoint maps `Chat1` to one `sessionId`, so every tab that connects chats in the same room, as with Twilio.

General mapping for other apps:

| Twilio | Vonage |
|---|---|
| `new LocalDataTrack({ name })` + `connect(token, { tracks: [dataTrack] })` or `localParticipant.publishTrack(dataTrack)` | Nothing to create or publish. Use `name` as the signal `type`. Allow sending once `session.connect` succeeds. |
| `dataTrack.send(string)` | `await session.signal({ type, data: string })` |
| `dataTrack.send(ArrayBuffer \| typed array \| Blob)` | Strings only: encode (for example Base64 or JSON). The 8 kB limit applies to the encoded string. |
| `track.on('message', (data) => …)` per subscribed data track, plus `room.participants` loop for existing ones | One `session.on('signal:<type>', ({ data, from }) => …)` before `connect()`. Skip `from.connectionId === session.connection.connectionId`. |
| `room.on('trackMessage', (data, track, participant))` | `session.on('signal', ({ type, data, from }) => …)` (every type). Here `type` is `'signal:<type>'` (for example `'signal:chat'`), and `'signal'` for a signal sent without a type. |
| The sending `participant` (`identity`, `sid`) | `from` is a Connection: `from.data` (identity from the token), `from.connectionId`. `null` for signals your server sent with the REST API. |
| Several named data tracks | One signal type per purpose (`chat`, `reaction`, …). Type: up to 128 characters, letters, digits, `-`, `_`, `~`. |
| `track.kind === 'data'` branches in `trackSubscribed` / `trackPublished` | Remove: signals never produce `streamCreated` or a Publisher. |
| Data track options `ordered`, `maxPacketLifeTime`, `maxRetransmits` | No equivalent. Remove them and note it in the plan if the app relied on unordered or lossy delivery. |
| (no Twilio equivalent) | `session.signal({ type, data, to: connection })` sends to one participant. |

## What behaves differently

- **No track, no subscription.** A DataTrack is published like media and each participant subscribes to it. A Vonage signal is a message on the session: any connected client can send and receive, with no Publisher and no `streamCreated`. Signaling works for participants who publish no media.
- **You receive your own broadcasts.** A signal without `to` goes to every client in the session, including the sender. Twilio never delivers a DataTrack message back to its sender. Skip signals whose `from.connectionId` is your own `session.connection.connectionId`, or stop rendering locally and render your own message when it comes back.
- **Sending can fail, and says so.** `dataTrack.send()` returns nothing. `session.signal()` returns a Promise that rejects with `OT_NOT_CONNECTED` before connect or after disconnect, `OT_INVALID_PARAMETER` for a bad type or data over 8 kB, `OT_NOT_FOUND` when the `to` connection has left, and `OT_RATE_LIMIT_EXCEEDED`. Resolving means the server accepted it, not that anyone received it.
- **Smaller limit, strings only.** The `data` string can be up to 8 kB, counted as the length of `JSON.stringify(data)`, so quotes, newlines, and other escaped characters count extra. Twilio allows 16 KiB and binary data. Send large content by reference (a URL or ID the receiver fetches).
- **Messages go through the Vonage server**, over the session's signaling connection, not a WebRTC data channel. It also works in relayed (peer-to-peer) sessions. It is meant for chat and control messages, not high-rate streams such as cursor positions. Signals sent to the whole session count once per recipient for billing (see Vonage Video pricing).
- **Reconnection.** Signals you send while `sessionReconnecting` are sent after `sessionReconnected` (`retryAfterReconnect: true`, the default). Use `retryAfterReconnect: false` for messages that are useless when late, such as typing indicators. Signals others sent while you were reconnecting arrive when you reconnect. If reconnection fails, queued signals are lost.
- **No history.** As with Twilio, a participant who joins later gets nothing sent before. Keep chat history on your server if it must last.

## Pitfalls

- **Messages appear twice.** Appending your message locally and again when the echo arrives. Compare connection IDs, never display names.
- **Sending before connect, or after the call ended.** The Promise rejects. Keep the send control disabled until `session.connect` resolves, and disable it on `sessionDisconnected`, which also fires when the network was lost and could not be restored, not only on Leave.
- **Ignoring the returned Promise.** A failed send is otherwise silent, and an unhandled rejection is logged. Await it, or `catch` it, and show the message as not sent.
- **Registering the receive handler after `connect()`.** Messages sent right after you join can be missed. Register `signal:<type>` handlers right after `OT.initSession()`.
- **Adding the handlers again on every join.** `OT.initSession()` returns the cached Session for a `sessionId`, and `disconnect()` does not remove its handlers. Rejoining the same room in the same page adds a second `signal:<type>` handler, and every message shows twice. Register them once per Session object, as above.
- **Using `session.on('signal')` and `session.on('signal:chat')` for the same type.** Both fire for every chat signal, so the message is rendered twice. Use one.
- **Assuming `from` is set.** Signals your server sends through the REST API have `from: null`. Reading `from.connectionId` throws.
- **Signal types with spaces or dots.** Only letters, digits, `-`, `_`, and `~` are documented. A Twilio track name like `chat room` must be renamed for the type.
- **Trusting the content.** Any client in the session can send any type and data. Treat received data as untrusted text: render with `innerText` / `textContent`, never `innerHTML`, and `JSON.parse` inside `try`.
- **Using the identity as a class name or DOM id.** Twilio examples often label by a fixed `P1` / `P2` and reuse it as a CSS class. `from.data` is free text: `classList.add('Jolly Anna Berlin')` throws `InvalidCharacterError`. Keep fixed classes, and use `connectionId` (prefixed, see `SKILL.md`) for ids.
- **Using `from.data` for permissions.** It is the identity your token server put in the token, so it is safe to display. It is only as trustworthy as that endpoint (see the client-chosen identity risk in `recipe-token-server.md`).

## Check it works

These steps use the buttons and names of the `examples/datatracks` app in Twilio's [video-quickstart-js](https://github.com/twilio/video-quickstart-js). In your app, do the same checks with its own buttons and screens.

1. Open the page in tab A and tab B (or two browsers) and click Connect to Room in both. Submit is enabled in each once connected. A shows `<B's identity>: has connected`.
2. Send `hello` from A. A shows it once, labelled with A's identity. B shows it once, labelled with A's identity. Send from B: the same the other way round.
3. Paste 9000 characters into A's message box and submit. A marks the message `(not sent)` and logs `OT_INVALID_PARAMETER`. B shows nothing.
4. Click Disconnect from Room in B. A shows `<B's identity>: has disconnected`. B's Submit is disabled, and its button says Connect to Room. Connect B again and send from both sides: each message still shows once in each tab.
5. In A, turn the network off for a few seconds, send a message, and turn it back on. After A reconnects, B receives the message. Then turn A's network off until A shows `was disconnected (networkDisconnected)`: A's Submit is disabled.
6. Re-run `detect.mjs`. No `data-track`, `disconnect`, or `local-track-published` hits remain in the ported files. The only hit left is `token` on the client's `/token` request (allowed, see `recipe-connect-disconnect.md`).
