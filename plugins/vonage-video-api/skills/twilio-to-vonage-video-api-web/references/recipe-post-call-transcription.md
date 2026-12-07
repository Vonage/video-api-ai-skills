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

An individual-stream archive is not playable as delivered. If the Twilio app also gave users a recording to watch, start two archives of the same session, each with its own `multiArchiveTag`:

```js
const [recording, transcribed] = await Promise.all([
  video.startArchive(sessionId, {
    name: roomName,
    outputMode: ArchiveOutputMode.COMPOSED,
    multiArchiveTag: 'recording'
  }),
  video.startArchive(sessionId, {
    name: `${roomName}-transcript`,
    outputMode: ArchiveOutputMode.INDIVIDUAL,
    hasVideo: false,
    hasTranscription: true,
    transcriptionProperties: { primaryLanguageCode: 'en-US', hasSummary: false },
    multiArchiveTag: 'transcript'
  })
]);
await meetings.setArchives(roomName, { recordingId: recording.id, transcriptId: transcribed.id });
```

If one of the two starts fails, stop the other and report the failure, so the call is never half recorded. `/recording/stop` already stops every running archive of the session.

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
- **Reading the archive status as the transcript's.** `available` or `uploaded` on the archive only says the recording is ready.
- **`transcription` is missing from the `@vonage/video` 1.32.1 response typings**, like `multiArchiveTag` from the options. Pass your own type to `getArchive<T>()`; do not cast to `any`.
- **Turning it on for every recording.** The Twilio app may have transcribed only some calls. Keep that condition, and pass the option only for those.
- **Keeping the download-and-upload pipeline.** Code that fetched Twilio media and sent it to a speech-to-text service is removed, not pointed at the Vonage file, unless the user chose to keep their own transcription service (then it needs the individual-stream files, in their own format).
- **Building the stream-to-user record after the call.** By then stream IDs cannot be looked up.
- **Storing or sending the transcript link to a client.** Anyone holding it can read the transcript until it expires.
- **The default language** on calls that are not in US English.

## Check it works

1. Without credentials: unit-test the start route (the transcription options are passed, both archives carry a tag, a failed second start stops the first) and the callback handler with `video.getArchive` mocked for each transcription status, including `failed` with a good recording.
2. With credentials: record a short two-person call in which both speak, then stop. The callback log shows the archive finishing first and the transcription status reaching `available` or `uploaded` afterwards.
3. The stored transcript has both speakers under their own names, in time order, and no stream ID or channel number is shown to users.
4. With two archives: the composed one plays, and the indicator stays on until both have stopped.
5. Re-run `detect.mjs`: no `post-call-transcription` hit remains.
