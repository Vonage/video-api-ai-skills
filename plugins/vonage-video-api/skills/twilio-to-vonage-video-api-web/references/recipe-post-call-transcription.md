# Recipe: post-call-transcription

Mapping IDs: `post-call-transcription`
Depends on: `recipe-recording.md` (the start and stop endpoints, the archive status callback route, recording state from archive events), `recipe-token-server.md` (the `video` server client, identity in the token `data`).
Worked example: none of Twilio's sample apps transcribes a finished call, so Before is a representative server, not code from a pinned commit. Match the app's own code by the ID in Detection.

This recipe moves a transcript made after the call from "send the Twilio recording to a speech-to-text service" to Vonage post-call transcription, which is an option on an archive. The concepts (statuses, result format, limits, matching channels to people) are in the `vonage-video-api-post-call-transcription` skill (`npx skills add Vonage/video-api-ai-skills --skill vonage-video-api-post-call-transcription`); read it if it is installed.

Text shown while people talk is not this recipe. Twilio Real-Time Transcriptions (`receiveTranscriptions`, the `transcription` event) is the `transcriptions` row, ported to Vonage Live Captions.

## Detection

| ID | Scanner matches | Also find by reading |
|---|---|---|
| `post-call-transcription` | `.intelligence.v2.transcripts`, `.intelligence.v2.services` (Twilio Conversational Intelligence, formerly Voice Intelligence) | Twilio Video has no post-call transcript of its own, so the code is on the server, after a `recording-completed` or `composition-available` status callback: a media download followed by a call to any speech-to-text service (other vendors' SDKs are not Twilio hits; find them by following the callback). Where the transcript is stored and shown. How speakers are named. Summaries made with another model. |

## Before (Twilio)

A composition is made when the room ends. Its status callback sends the audio to Conversational Intelligence, and a second webhook stores the result:

```js
// Twilio posts composition status changes here.
app.post('/twilio/composition-status', async (request, response) => {
  response.sendStatus(200);
  if (request.body.StatusCallbackEvent !== 'composition-available') {
    return;
  }
  const transcript = await client.intelligence.v2.transcripts.create({
    serviceSid: process.env.TWILIO_INTELLIGENCE_SERVICE_SID,
    channel: { media_properties: { media_url: request.body.MediaUri } },
    customerKey: request.body.RoomSid
  });
  await meetings.setTranscript(request.body.RoomSid, transcript.sid);
});

// Twilio posts here when the transcript is ready.
app.post('/twilio/transcript-ready', async (request, response) => {
  response.sendStatus(200);
  const sentences = await client.intelligence.v2.transcripts(request.body.transcript_sid).sentences.list();
  await meetings.saveTranscript(request.body.customer_key, sentences.map(s => ({ speaker: s.mediaChannel, text: s.transcript })));
});
```

## After (Vonage)

### 1. Ask for the transcript when the archive starts

There is no later step that transcribes a finished archive. The archive must be individual-stream and must record audio. In `/recording/start` from `recipe-recording.md`:

```js
const archive = await video.startArchive(sessionId, {
  name: roomName,
  outputMode: ArchiveOutputMode.INDIVIDUAL,
  hasTranscription: true,
  transcriptionProperties: {
    primaryLanguageCode: 'en-US', // the language spoken in the call; one per archive
    hasSummary: false
  }
});
```

An individual-stream archive is not playable as delivered. If the Twilio app also gave users a recording to watch, start two archives of the same session, each with its own `multiArchiveTag`. In the Twilio app one recording gave both the file and the transcript, so keep its one record control and start both from it:

```js
// The recording first. If it fails, nothing is running and the route reports it as before.
const recording = await video.startArchive(sessionId, {
  name: roomName,
  outputMode: ArchiveOutputMode.COMPOSED,
  multiArchiveTag: 'recording'
});
let transcriptId = null;
try {
  const transcribed = await video.startArchive(sessionId, {
    name: `${roomName}-transcript`,
    outputMode: ArchiveOutputMode.INDIVIDUAL,
    hasVideo: false,
    hasTranscription: true,
    transcriptionProperties: { primaryLanguageCode: 'en-US', hasSummary: false },
    multiArchiveTag: 'transcript'
  });
  transcriptId = transcribed.id;
} catch (error) {
  // Keep recording. Transcription can fail to start every time (region, encrypted archive),
  // and stopping the recording for it would make recording impossible.
  console.error('Could not start transcription:', error.response && error.response.status, error.message);
}
await meetings.setArchives(roomName, { recordingId: recording.id, transcriptId });
response.json({ archiveId: recording.id, status: recording.status, transcribed: transcriptId !== null });
```

When `transcribed` is false, tell the user that this call is recorded but will have no transcript. `/recording/stop` already stops every running archive of the session, and the indicator from `recipe-recording.md` stays on until both have stopped.

If the user chose transcription as its own control in Open decisions, use "Variant: transcription as its own control" below instead of this block.

### 2. Keep who published each stream

The transcript names channels and stream IDs, not people. Stream IDs can no longer be looked up after the session ends, so record them while the call runs. The token already carries the identity in its `data` (`recipe-token-server.md`). After publishing, the client reports its stream to the server, which takes the user from its own auth, not from the request:

```js
app.post('/recording/stream', authMiddleware, async (request, response) => {
  await meetings.addStream(request.body.room_name, request.body.stream_id, request.user.id);
  response.sendStatus(204);
});
```

Session monitoring callbacks (stream created, with the connection data) do the same without a client request, when the Vonage application has that callback URL set.

### 3. Read the transcript from the archive status callback

Transcription has its own status inside the archive, and it finishes after the recording does. It arrives on the same callback route as the archive status. Extend the handler from `recipe-recording.md`:

```js
app.post('/vonage/archive-status', async (request, response) => {
  response.sendStatus(200);
  try {
    const archive = await video.getArchive(request.body.id);
    const transcription = archive.transcription;
    if (!transcription) {
      return; // an archive started without transcription
    }
    if (transcription.status === 'failed') {
      await meetings.transcriptFailed(archive.id, transcription.reason);
    } else if (transcription.status === 'available') {
      // A short-lived link that needs no authentication: fetch now, on the server, and never store or forward it.
      const zip = await fetch(transcription.url).then(res => res.arrayBuffer());
      await meetings.saveTranscriptZip(archive.id, Buffer.from(zip));
    } else if (transcription.status === 'uploaded') {
      await meetings.transcriptInStorage(archive.id); // a ZIP in the archive's folder of the storage target
    }
  } catch (error) {
    console.error('Archive status callback failed:', error.message);
  }
});
```

The ZIP holds one JSON document: segments with text, a channel and timings, and channel metadata that gives the stream ID of each channel. Build what the app showed before (a readable transcript in time order) by mapping channel → stream ID → user with the record from step 2, and merge the channels of one user who republished. Read the field names from the delivered file and the transcription guide rather than guessing them.

## Variant: transcription as its own control

Only when the user answered "port as its own control" for `post-call-transcription` in Open decisions. Recording and transcription become two features: each has its own control, its own state and its own indicator, and each archive starts, stops and fails on its own. Steps 2 and 3 are unchanged.

**Name each archive by its kind**, so every client and every server instance can tell them apart. The name is the only thing the client's `archiveStarted` event carries besides the ID. Keep the room in the app's own record of archives, not in the name. In `/recording/start` from `recipe-recording.md`, set `name: 'recording'` and `multiArchiveTag: 'recording'`.

**Server.** A start route for the transcript, and stop routes that stop only their own kind. `/recording/stop` from `recipe-recording.md` stops every running archive of the session, which would end a running transcription too:

```js
// An archive with any other name, or none, is treated as a recording.
const archiveKind = archive => (archive.name === 'transcript' ? 'transcript' : 'recording');

app.post('/transcript/start', authMiddleware, async (request, response) => {
  const roomName = request.body.room_name;
  const sessionId = roomName && (await existingSessionIdFor(roomName));
  if (!sessionId) {
    return response.status(404).json({ error: { message: 'Room not found' } });
  }
  try {
    const archive = await video.startArchive(sessionId, {
      name: 'transcript',
      outputMode: ArchiveOutputMode.INDIVIDUAL,
      hasVideo: false,
      hasTranscription: true,
      transcriptionProperties: { primaryLanguageCode: 'en-US', hasSummary: false },
      multiArchiveTag: 'transcript'
    });
    await meetings.setTranscriptArchive(roomName, archive.id);
    response.json({ archiveId: archive.id, status: archive.status });
  } catch (error) {
    // Tell refusals apart as /recording/start does: 404 nobody connected, 409 already running or not possible.
    const status = error.response && error.response.status;
    console.error('Could not start transcription:', status, error.message);
    response.status(status === 404 || status === 409 ? 409 : 502).json({
      error: { message: status === 404 ? 'Nobody is in the call yet' : 'Could not start transcription' }
    });
  }
});

// Replaces the body of /recording/stop, and serves /transcript/stop with kind 'transcript'.
async function stopRunning(sessionId, kind) {
  const { items } = await video.searchArchives({ sessionId });
  const running = items.filter(
    archive => archiveKind(archive) === kind && (archive.status === 'started' || archive.status === 'paused')
  );
  await Promise.all(running.map(archive => video.stopArchive(archive.id)));
  return running.map(archive => archive.id);
}
```

Found by name and status, a stop works from any server instance and after server rotation gives the archive a new ID.

**Client.** A second control next to the record control, calling `/transcript/start` and `/transcript/stop` the same way `postRecording` calls the recording routes. Show a failed start through the app's existing error display, as the record control does. A start that only logs leaves the user thinking the call is being transcribed. Replace the handlers from step 3 of `recipe-recording.md` with state per kind:

```ts
type ArchiveKind = 'recording' | 'transcript';
const archiveKind = (name?: string): ArchiveKind => (name === 'transcript' ? 'transcript' : 'recording');

// Archive ID → kind, for every archive running in this session.
const runningArchives = new Map<string, ArchiveKind>();

const updateArchiveState = () => {
  const kinds = [...runningArchives.values()];
  setIsRecording(kinds.includes('recording'));
  setIsTranscribing(kinds.includes('transcript'));
};

session.on('archiveStarted', event => {
  runningArchives.set(event.id, archiveKind(event.name));
  updateArchiveState();
});

session.on('archiveStopped', event => {
  runningArchives.delete(event.id);
  updateArchiveState();
});

session.on('sessionDisconnected', () => {
  runningArchives.clear();
  updateArchiveState();
});
```

A transcription records everyone's audio, so its indicator is a recording notice too: show it to every participant, as the recording indicator is.

## What behaves differently

- **Asked for at start, not after.** The Twilio app decided after the room ended. On Vonage the decision is made when recording starts, and an archive started without the option stays without a transcript.
- **It needs an individual-stream archive with audio.** Composed archives and automatic archives (`archiveMode: ALWAYS`) are never transcribed. Run a second, tagged archive next to them.
- **One callback, two statuses.** No separate "transcript ready" webhook: the archive status callback carries the transcription status. The recording can succeed while the transcription fails.
- **Speakers are channels.** Each published audio stream is one channel. The app maps channels to people; nothing is diarized from mixed audio.
- **One language per archive**, set at start. The default is US English.
- **Limits.** A transcript covers at most 120 minutes, and it is billed per minute in addition to the archive. Availability depends on the project's region.
- **The built-in summary** replaces a summary step done with another service only if the user chooses it (`hasSummary: true`). Otherwise keep the app's own summarisation, fed from the Vonage transcript.

## Pitfalls

- **Porting it as live captions.** Captions are for text during the call, are billed differently, and produce no document afterwards.
- **Transcribing the composed archive**, or expecting a transcript from an automatically archived session.
- **Replacing the watchable recording with the individual-stream archive.** Users lose the playable file. Start both.
- **Starting two archives without `multiArchiveTag`.** The second start fails with 409.
- **One stop for every archive when transcription has its own control.** `/recording/stop` from `recipe-recording.md` stops all running archives, so stopping the recording also ends the transcript. Stop by kind.
- **Telling the kinds apart by archive ID on the client.** A client that joins late, or after server rotation, has only the IDs from `archiveStarted`. Use the name.
- **Reading the archive status as the transcript's.** `available` or `uploaded` on the archive only says the recording is ready.
- **`transcription` is missing from the `@vonage/video` 1.32.1 response typings**, like `multiArchiveTag` from the options. Pass your own type to `getArchive<T>()`; do not cast to `any`.
- **Turning it on for every recording.** The Twilio app may have transcribed only some calls. Keep that condition, and pass the option only for those.
- **Keeping the download-and-upload pipeline.** Code that fetched Twilio media and sent it to a speech-to-text service is removed, not pointed at the Vonage file, unless the user chose to keep their own transcription service (then it needs the individual-stream files, in their own format).
- **Building the stream-to-user record after the call.** By then stream IDs cannot be looked up.
- **Storing or sending the transcript link to a client.** Anyone holding it can read the transcript until it expires.
- **The default language** on calls that are not in US English.

## Check it works

1. Without credentials: unit-test the start route (the transcription options are passed, both archives carry a tag, a failed recording start starts no transcription, a failed transcription start keeps the recording running and returns `transcribed: false`) and the callback handler with `video.getArchive` mocked for each transcription status, including `failed` with a good recording.
2. With credentials: record a short two-person call in which both speak, then stop. The callback log shows the archive finishing first and the transcription status reaching `available` or `uploaded` afterwards.
3. The stored transcript has both speakers under their own names, in time order, and no stream ID or channel number is shown to users.
4. With two archives: the composed one plays, and the indicator stays on until both have stopped. With transcription as its own control: start both, stop the recording, and check that the transcription keeps running and its indicator stays on in every browser; a failed transcription start shows an error and leaves the recording alone.
5. Re-run `detect.mjs`: no `post-call-transcription` hit remains.
