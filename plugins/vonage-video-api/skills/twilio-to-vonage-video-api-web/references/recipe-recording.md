# Recipe: recording

Mapping IDs: `recording`
Depends on: `recipe-token-server.md` (the `video` server client, the room name → `sessionId` map, a routed session), `recipe-connect-disconnect.md` (session handlers registered before `session.connect()`, the `sessionDisconnected` handler).
Worked example: [twilio/twilio-video-app-react](https://github.com/twilio/twilio-video-app-react) release 0.11.7: `server/index.ts`, `src/state/index.tsx`, `src/hooks/useIsRecording/useIsRecording.ts`, `src/components/MenuBar/Menu/Menu.tsx`. Twilio's `video-quickstart-js`, the example in the other recipes, has no recording. Match the app's own code by the ID in Detection, not by these file names.

This recipe moves recording from Twilio Recordings, Recording Rules and Compositions to Vonage archiving: the server endpoints that start and stop it, the recording state every client shows, and, where the Twilio app had them, the status callback and the path to the finished file. The concepts behind it (output modes, layouts, lifecycle states, storage) are in the `vonage-video-api-archiving` skill (`npx skills add Vonage/video-api-ai-skills --skill vonage-video-api-archiving`); read it if it is installed. A transcript of the recording is `recipe-post-call-transcription.md`.

## Detection

| ID | Scanner matches | Also find by reading |
|---|---|---|
| `recording` | `recordingRules`, `recordParticipantsOnConnect`, `.video.v1.recordings`, `.video.v1.compositions`, `.video.v1.compositionHooks`, `compositions`, `.isRecording`, `on('recordingStarted')`, `on('recordingStopped')` | The route behind the control. It can come from a package, not the app's code: the React app's `/recordingrules` is served by `@twilio-labs/plugin-rtc`, an `other-package` hit. The client request to it, the menu item or button, the recording badge and notices. Status callback routes that read `recording-completed` or `composition-available`. Code that downloads or links media (`/Media`). Where finished files go (Twilio's external S3 settings are in the Twilio Console, not the repo). Rules that name a `kind`, a `publisher` or a `track`. |

Nearby IDs ported elsewhere: `client.video.v1.rooms.create(...)` and room status callbacks stay `rest-api`. `recordParticipantsOnConnect` is set in `recipe-token-server.md` (session options) but decided here. `receiveTranscriptions` is `transcriptions` (live captions), and a transcript made from the recording is `post-call-transcription`.

## What maps to what

Decide these in the plan before writing code. The first column is what the Twilio app does, not what Twilio offers.

| The Twilio app | Vonage | Plan note |
|---|---|---|
| Starts and stops recording from a control, with recording rules `include all` / `exclude all` | Server endpoints that call `startArchive(sessionId)` and `stopArchive(archiveId)`. The session keeps `archiveMode` manual. | The control stays the only trigger |
| Records every room from the start (`recordParticipantsOnConnect: true`) and has no control | `archiveMode: ArchiveMode.ALWAYS` in `createSession()`. Composed only, and the server cannot stop it. | It records and bills every session: list under Risks |
| Makes a Composition or a Composition Hook so people can watch the recording | A composed archive (the default `outputMode`). It is one playable MP4 as delivered. | Remove the composition step; set `layout` and `resolution` at start |
| Reads the per-track Recordings in its own pipeline | `outputMode: ArchiveOutputMode.INDIVIDUAL`: a ZIP with one file per stream and a manifest. Not playable as delivered. | The pipeline's input format changes: list under Risks |
| Rules by `kind` (audio only, or video only) | `hasVideo: false` or `hasAudio: false` at start | |
| Rules by `publisher` or `track` | `streamMode: StreamMode.MANUAL`, then `addArchiveStream(archiveId, streamId, audio, video)` and `removeArchiveStream(archiveId, streamId)`. The server must learn stream IDs from the client or from session monitoring callbacks. | A decision of its own; otherwise record everyone and list it under Risks |
| Reads `room.isRecording`, `recordingStarted`, `recordingStopped` | Session `archiveStarted` / `archiveStopped` | |
| Handles `statusCallback` events for recordings or compositions | One archive status callback URL, set on the Vonage application ("Variants") | The URL is the user's step in the Vonage dashboard |
| Stores files in its own S3 bucket | An archive storage target on the Vonage account (S3, S3-compatible or Azure) | The user's step. Without it files stay in Vonage storage for 72 hours |

## Before (Twilio)

`server/index.ts`. The route is behind the app's auth, and the handler comes from a Twilio package:

```ts
const recordingRulesFunction: ServerlessFunction = require('@twilio-labs/plugin-rtc/src/serverless/functions/recordingrules')
  .handler;
const recordingRulesEndpoint = createExpressHandler(recordingRulesFunction);

app.all('/recordingrules', authMiddleware, recordingRulesEndpoint);
```

Inside the package, the handler calls `client.video.rooms(room_sid).recordingRules.update({ rules })`.

`src/state/index.tsx`. The client sends the Room SID and the rules:

```ts
updateRecordingRules: async (room_sid, rules) => {
  const endpoint = process.env.REACT_APP_TOKEN_ENDPOINT || '/recordingrules';

  return fetch(endpoint, {
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ room_sid, rules }),
    method: 'POST',
  }).then(async res => {
    const jsonResponse = await res.json();
    if (!res.ok) {
      const recordingError = new Error(jsonResponse.error?.message || 'There was an error updating recording rules');
      recordingError.code = jsonResponse.error?.code;
      return Promise.reject(recordingError);
    }
    return jsonResponse;
  });
},
```

`src/components/MenuBar/Menu/Menu.tsx`. One menu item starts and stops:

```tsx
if (isRecording) {
  updateRecordingRules(room!.sid, [{ type: 'exclude', all: true }]);
} else {
  updateRecordingRules(room!.sid, [{ type: 'include', all: true }]);
}
```

`src/hooks/useIsRecording/useIsRecording.ts`. Every client shows the Room's state:

```ts
const [isRecording, setIsRecording] = useState(Boolean(room?.isRecording));

useEffect(() => {
  if (room) {
    setIsRecording(room.isRecording);

    const handleRecordingStarted = () => setIsRecording(true);
    const handleRecordingStopped = () => setIsRecording(false);

    room.on('recordingStarted', handleRecordingStarted);
    room.on('recordingStopped', handleRecordingStopped);
    return () => {
      room.off('recordingStarted', handleRecordingStarted);
      room.off('recordingStopped', handleRecordingStopped);
    };
  }
}, [room]);
```

## After (Vonage)

### 1. Server: start and stop endpoints

Next to the token route, behind the same auth, using `video` and `sessions` from `recipe-token-server.md`. The client sends the room name. The server resolves the `sessionId`: it never takes one from the client, and never creates a session here.

```js
const { ArchiveOutputMode } = require('@vonage/video');

app.use(express.json());

// The session the token route created for this room, or undefined. Recording never creates one.
function existingSessionIdFor(roomName) {
  return sessions.get(roomName);
}

app.post('/recording/start', authMiddleware, async (request, response) => {
  const roomName = request.body.room_name;
  const sessionId = roomName && (await existingSessionIdFor(roomName));
  if (!sessionId) {
    return response.status(404).json({ error: { message: 'Room not found' } });
  }
  try {
    const archive = await video.startArchive(sessionId, {
      name: roomName,
      outputMode: ArchiveOutputMode.COMPOSED
    });
    // An ID and a status ('started'), not a file. The file exists only after the archive stops.
    response.json({ archiveId: archive.id, status: archive.status });
  } catch (error) {
    // Vonage answers 404 when nobody is connected to the session, and 409 when the session is
    // already being recorded or is relayed. Do not report every failure as "already recording".
    const status = error.response && error.response.status;
    console.error('Could not start recording:', status, error.message);
    if (status === 404) {
      return response.status(409).json({ error: { message: 'Nobody is in the call yet' } });
    }
    if (status === 409) {
      return response.status(409).json({ error: { message: 'Recording is already running, or this call cannot be recorded' } });
    }
    response.status(502).json({ error: { message: 'Could not start recording' } });
  }
});

app.post('/recording/stop', authMiddleware, async (request, response) => {
  const roomName = request.body.room_name;
  const sessionId = roomName && (await existingSessionIdFor(roomName));
  if (!sessionId) {
    return response.status(404).json({ error: { message: 'Room not found' } });
  }
  try {
    // Found by session, so any server instance can stop it, and one that already stopped is skipped.
    const { items } = await video.searchArchives({ sessionId });
    const running = items.filter(archive => archive.status === 'started' || archive.status === 'paused');
    await Promise.all(running.map(archive => video.stopArchive(archive.id)));
    response.json({ stopped: running.map(archive => archive.id) });
  } catch (error) {
    console.error('Could not stop recording:', error.message);
    response.status(502).json({ error: { message: 'Could not stop recording' } });
  }
});
```

Keep the error body in the shape the client already reads (`error.message` here), and keep the app's own check of who may record in front of both routes. If the app has a record of recordings, save `archive.id` there when the archive starts: the archive ID is the key for everything that follows.

Options at start, when the plan asks for them: `resolution: Resolution.HD_LANDSCAPE` (the default is 640x480), `layout: { type: LayoutType.BEST_FIT, screenshareType: LayoutType.VERTICAL_PRESENTATION }` to put a shared screen in the main position, `hasVideo: false` for audio only, and `outputMode: ArchiveOutputMode.INDIVIDUAL` for per-stream files. All are fixed for that archive once it starts, except the layout (`updateArchiveLayout`).

### 2. Client: the control calls the server

`src/state/index.tsx`. Two requests replace the rules request, and the room name replaces the Room SID:

```ts
const postRecording = (action: 'start' | 'stop', room_name: string) =>
  fetch(`/recording/${action}`, {
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ room_name }),
    method: 'POST',
  }).then(async res => {
    const jsonResponse = await res.json();
    if (!res.ok) {
      return Promise.reject(new Error(jsonResponse.error?.message || 'There was an error updating the recording'));
    }
    return jsonResponse;
  });
```

`Menu.tsx`. The same menu item, with no rules:

```tsx
if (isRecording) {
  stopRecording(room.name);
} else {
  startRecording(room.name);
}
```

The request's result does not set `isRecording`. Step 3 does.

### 3. Client: recording state from archive events

Register these with the other session handlers, before `session.connect()`. A client that joins while an archive is running gets `archiveStarted` as it connects, which replaces reading `room.isRecording`.

```ts
// Archive IDs running in this session. Two can run at once (recipe-post-call-transcription.md).
const runningArchives = new Set<string>();

session.on('archiveStarted', event => {
  runningArchives.add(event.id);
  setIsRecording(true);
});

session.on('archiveStopped', event => {
  runningArchives.delete(event.id);
  setIsRecording(runningArchives.size > 0);
});

session.on('sessionDisconnected', () => {
  runningArchives.clear();
  setIsRecording(false);
});
```

`useIsRecording` then returns that state instead of listening to the Room. The recording badge and the "recording started / stopped" notices keep reading it.

## Variants

- **The app handles recording or composition status callbacks, or shows finished recordings.** Add one callback route and set its public HTTPS URL as the archive status callback on the Vonage application (the user's step; name the route in the report). Vonage posts the archive as JSON on every status change. Treat the body as a hint and read the archive again with the server's own credentials:

  ```js
  app.post('/vonage/archive-status', async (request, response) => {
    response.sendStatus(200); // answer first; do slow work afterwards
    try {
      const archive = await video.getArchive(request.body.id);
      if (archive.status === 'available' || archive.status === 'uploaded' || archive.status === 'failed') {
        await recordings.finish(archive.id, archive.status, archive.reason); // the app's own record
      }
    } catch (error) {
      console.error('Archive status callback failed:', error.message);
    }
  });
  ```

  `stopped` is not the end: the file is ready at `available` (Vonage storage) or `uploaded` (the account's storage target), or the archive `failed`. Make the handler safe to run twice and out of order. For a download, call `getArchive(archiveId)` when the user asks and redirect to `archive.url`: the link works for about 10 minutes, so never store it. With a storage target there is no `url`; read the file from the bucket.
- **The app only starts and stops recording** (the React app). Port the endpoints and the state, add no callback route and no recordings list, and list under Remaining work that finished recordings are in the Vonage account or its storage target, with the storage target as the user's step.
- **Every room is recorded** (`recordParticipantsOnConnect: true`, no control). Set `archiveMode: ArchiveMode.ALWAYS` in `createSession()` and add no start or stop endpoint. Keep the indicator from step 3.
- **Compositions.** Delete the code that creates a Composition or a Composition Hook after the room ends, and its polling or callback. Move its `videoLayout` and `resolution` choices to `layout` and `resolution` on `startArchive`. A custom Twilio layout has no automatic translation: use best fit, and offer a custom CSS layout as its own decision.

## What behaves differently

- **A recording is one archive, started and stopped.** Twilio rules can be changed many times in a Room and add to the same set of track recordings. Each Vonage start makes a new archive with its own ID and file, so start, stop, start gives two files.
- **Starting needs someone connected, in a routed session.** A start with nobody connected fails, and so does a start in a relayed session. A relayed session cannot be switched: it needs a new routed session.
- **One archive runs per session**, unless each start passes its own `multiArchiveTag`. A second plain start fails with 409.
- **The file is not ready when stop returns.** The stop call answers `stopped`. The file comes later and is reported to the status callback URL, not to the caller.
- **Archives stop by themselves**: 60 seconds after the last client leaves, after 60 minutes with nobody publishing, and at 4 hours of recording. Twilio recorded for as long as the Room ran.
- **Session migration and server rotation stop a manual archive.** Every client gets `archiveStopped` and the indicator goes off. Recording continues only if someone starts it again (automatic archives restart by themselves).
- **Storage.** Twilio keeps recordings until they are deleted. Vonage keeps a file for 72 hours unless the account has a storage target.
- **Recording state arrives by event only.** There is no `isRecording` property to read; `archiveStarted` on connect covers the late joiner.

## Pitfalls

- **Recording rules ported as `archiveMode: ALWAYS`.** A control that switches rules on is "record when asked". `ALWAYS` records and bills every session, including test calls, and the server cannot stop it. Use it only for `recordParticipantsOnConnect: true`.
- **Starting the archive on join or in the token route.** Same billing problem, and a failing start then delays every join.
- **Every start failure reported as "already recording".** The 404 (nobody connected) and a relayed session look the same to the user and are never fixed. Read the HTTP status, as above.
- **Indicator from the button.** Other participants never pressed it, and the start may have failed. Only `archiveStarted` and `archiveStopped` set it.
- **Clearing the indicator on any `archiveStopped`.** With two archives running, the first to stop turns it off. Track archive IDs, as above.
- **Trusting a `sessionId` or archive ID from the client.** Any signed-in user could then record or stop another room. The client names the room, and the server resolves the rest behind the app's own permission check.
- **Creating a session in the recording route** for a room name nobody has joined. Answer 404.
- **The running archive ID kept in one server instance's memory.** Another instance, or the same one after a restart, cannot stop it. Find it by session, or keep it in the shared store.
- **Porting the composition step.** A composed archive is already the playable file. Creating something "after the room ends" has no Vonage call to map to.
- **Treating the start or stop response as the recording**, or waiting in the stop request until the file exists. Use the status callback.
- **Leaving storage for later.** With no storage target, a recording nobody downloaded is gone after 72 hours. List the storage target and the callback URL under the report's Before production.
- **`multiArchiveTag` is missing from the `@vonage/video` 1.32.1 typings.** The SDK sends it when present. In TypeScript, add it to the options type; do not cast the whole call to `any`.
- **Recording checked only with a mocked SDK.** Unit tests cannot show that a routed session, a connected client and the account allow archiving. Report recording as unverified until step 2 of "Check it works" has run with real credentials.

## Check it works

1. Without credentials: unit-test both routes with `video` mocked (unknown room → 404, start failure by status, stop with nothing running), and the client state (`archiveStarted` on connect shows the indicator, two archives, `sessionDisconnected` clears it). In the join smoke test, fire `archiveStarted` before `session.connect` resolves and check that nothing throws.
2. With credentials: join one room from two tabs. Start recording in the first: the indicator appears in both. Join from a third tab: it shows the indicator at once. Stop from the second tab: the indicator clears everywhere.
3. The archive is in the Vonage dashboard for that application, or `video.getArchive(archiveId)` returns it, and its status reaches `available` or `uploaded`. With a callback route, its log shows the status changes.
4. Start with nobody else in the room and with a second start while one runs: each shows its own message, and joining still works.
5. Leave with everyone while recording: the archive stops by itself about a minute later.
6. Re-run `detect.mjs`: no `recording` hit remains, except the app's own `isRecording` state name.
