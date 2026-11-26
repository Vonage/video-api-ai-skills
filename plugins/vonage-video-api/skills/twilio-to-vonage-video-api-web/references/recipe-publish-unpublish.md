# Recipe: publish-unpublish

Mapping IDs: `local-participant`, `local-tracks`, `preview-tracks`, `publish-track`, `local-track-published`
Depends on: `recipe-connect-disconnect.md` (a connected `session`, and `identity` from the token response)
Worked example: [twilio/video-quickstart-js](https://github.com/twilio/video-quickstart-js) at `a6bb119`: `quickstart/src/index.js`, `quickstart/src/joinroom.js`, `quickstart/src/selectmedia.js`. Match the app's own code by the IDs in Detection, not by these file names.

This recipe captures the camera and microphone, publishes them, renders the self-view, and stops or restarts publishing. Rendering other participants is `recipe-subscribe.md`, which also defines `setupParticipantContainer` and `setMediaStream` used below. Together with `recipe-connect-disconnect.md`, these three recipes give a call you can test in two browsers.

## Detection

| ID | Scanner matches | Also find by reading |
|---|---|---|
| `local-tracks` | `createLocalTracks(`, `createLocalAudioTrack(`, `createLocalVideoTrack(` (also listed as `preview-tracks`; pick one in Analyze), `tracks: [localTrack]` in connect options | `connect()` without `tracks` captures and publishes media itself from its `audio` / `video` options, which both default to `true`. An app with no `createLocal*` call at join (like the example) gets its local media from `connectOptions.audio` / `connectOptions.video`, which the scanner flags only as `device-options` and `capture-options`. |
| `preview-tracks` | Same `createLocal*` pattern | Tracks that are only rendered or measured (a camera preview, a mic level meter) and stopped before joining. |
| `local-participant` | `.localParticipant`, `{ localParticipant } =` | Code that passes the local participant through the same path as remote ones (for example `participantConnected(room.localParticipant, room)`), and fallbacks such as `dominantSpeaker \|\| localParticipant`. |
| `publish-track` | `publishTrack(`, `unpublishTrack(`, `publishTracks(`, `unpublishTracks(` | The track creation and `stop()` calls around them, often in `visibilitychange` or device-change handlers. |
| `local-track-published` | `localParticipant.on('trackPublished' \| 'trackUnpublished' \| 'trackPublicationFailed')` | UI that waits for the local track to be published. |

Nearby IDs ported elsewhere: `capture-options` (`video: { width, height, frameRate }`) and `media-stream-track` are `direct`; `device-options` (`deviceId: { exact }`) is `recipe-device-switching.md`, except device IDs chosen once in the join options (`connect` or `createLocalTracks` options at join), which are ported below; `track-enable` and `track-stop` are `recipe-mute-unmute.md`; `attach` is `recipe-subscribe.md`.

## Before (Twilio)

Connect options, `quickstart/src/index.js`. `connect()` captures and publishes audio and video from these:

```js
const connectOptions = {
  // ...bandwidthProfile, dominantSpeaker, preferredVideoCodecs: `decide` rows

  // Capture 720p video @ 24 fps.
  video: { height: 720, frameRate: 24, width: 1280 }
};

connectOptions.audio = { deviceId: { exact: deviceIds.audio } };
connectOptions.name = roomName;
connectOptions.video.deviceId = { exact: deviceIds.video };
await joinRoom(token, connectOptions);
```

Local participant, mobile backgrounding, and cleanup, `quickstart/src/joinroom.js`:

```js
const room = await connect(token, connectOptions);

// Save the LocalVideoTrack.
let localVideoTrack = Array.from(room.localParticipant.videoTracks.values())[0].track;

// Handle the LocalParticipant's media.
participantConnected(room.localParticipant, room);

document.onvisibilitychange = async () => {
  if (document.visibilityState === 'hidden') {
    localVideoTrack.stop();
    room.localParticipant.unpublishTrack(localVideoTrack);
  } else {
    localVideoTrack = await createLocalVideoTrack(connectOptions.video);
    await room.localParticipant.publishTrack(localVideoTrack);
  }
};

room.once('disconnected', (room, error) => {
  localVideoTrack.stop();
  participantDisconnected(room.localParticipant, room);
  // ...
});
```

Pre-join device preview, `quickstart/src/selectmedia.js` and `quickstart/src/index.js`:

```js
async function applyInputDevice(kind, deviceId, render) {
  const [track] = await createLocalTracks({ [kind]: { deviceId } });
  if (localTracks[kind]) {
    localTracks[kind].stop();
  }
  localTracks[kind] = track;
  render(track);
}

// index.js: the camera preview render callback
videoTrack => {
  const $video = $('video', $selectCameraModal);
  videoTrack.attach($video.get(0))
}
```

## After (Vonage)

Publisher options, `index.js`. The room name and devices no longer go to `connect`; the devices go to the Publisher:

```js
const publisherOptions = {
  // ...ported `decide` rows that are Publisher options (for example preferredVideoCodecs)

  // Capture 720p video. Twilio asked for 24 fps; Vonage supports 30, 15, 7 or 1.
  resolution: '1280x720',
  frameRate: 30
};

// null means "no device chosen": leave the source undefined so the SDK uses the default.
publisherOptions.audioSource = deviceIds.audio || undefined;
publisherOptions.videoSource = deviceIds.video || undefined;
await joinRoom(credentials, publisherOptions);
```

Publish after connecting, `joinroom.js`. The local participant becomes a plain record for the UI plus a Publisher for the media:

```js
async function joinRoom({ applicationId, sessionId, token, identity }, publisherOptions) {
  // ...initSession, handlers, connect: recipe-connect-disconnect.md

  // The local participant in the UI. Its media comes from the Publisher. Participants already
  // in the room got their containers during connect, so move the local one to the front.
  const localParticipant = {
    sid: `p-${session.connection.connectionId}`,
    identity,
    mediaStream: null
  };
  setupParticipantContainer(localParticipant);
  $participants.prepend($(`div#${localParticipant.sid}`, $participants));

  // Keep initPublisher synchronous: its promise form resolves only once the camera is open,
  // which can be after videoElementCreated has fired.
  const publisher = OT.initPublisher(undefined, {
    ...publisherOptions,
    insertDefaultUI: false,
    name: identity
  });
  publisher.on('videoElementCreated', ({ element }) => {
    $(`div#${localParticipant.sid}`, $participants).append(element);
  });
  publisher.on('mediaStreamAvailable', ({ mediaStream }) => {
    setMediaStream(localParticipant, mediaStream);
  });

  try {
    await session.publish.promise(publisher);
  } catch (error) {
    // Release the camera and microphone and leave, so the user is never half-joined.
    // The sessionDisconnected handler isn't registered yet, so clear the UI here.
    publisher.destroy();
    session.disconnect();
    $participants.empty();
    throw error;
  }

  if (isMobile) {
    // Twilio stopped and unpublished the camera track; Vonage keeps the stream and turns video off.
    document.onvisibilitychange = () => {
      publisher.publishVideo(document.visibilityState !== 'hidden', error => {
        // Turning video back on reopens the camera, which can fail (recipe-mute-unmute.md).
        if (error) {
          console.warn('Could not turn the camera back on:', error.name);
        }
      });
    };
  }

  // ...leave button and the sessionDisconnected handler: recipe-connect-disconnect.md.
  // Drop `localVideoTrack.stop()` there: the SDK destroys the Publisher on disconnect.
}
```

Stopping and restarting publishing in general:

| Twilio | Vonage |
|---|---|
| `connect(token, { audio, video })` | `session.connect(token)`, then `session.publish(OT.initPublisher(target, { audioSource, videoSource }))` |
| `connect(token, { tracks })` with tracks from `createLocalTracks` | Pass the tracks' devices as `audioSource` / `videoSource`, or the `MediaStreamTrack`s themselves (`track-from-media`) |
| `unpublishTrack(videoTrack)` while staying in the call | `publisher.publishVideo(false)`; `publishAudio(false)` for audio |
| `publishTrack(newVideoTrack)` after that | `publisher.publishVideo(true)` |
| `unpublishTracks(allTracks)` | `session.unpublish(publisher)`. This destroys the Publisher unless its `streamDestroyed` handler calls `event.preventDefault()`. |
| `publishTrack(track)` for a second video source (screen share) | A second Publisher: `recipe-screen-share.md` |
| `localParticipant.on('trackPublished')` | `await session.publish.promise(publisher)`, or `publisher.on('streamCreated')` |
| `localParticipant.on('trackPublicationFailed')` | The rejection of `session.publish.promise(publisher)` |

Pre-join device preview, `selectmedia.js`. No session is needed; the preview tracks become native `MediaStreamTrack`s:

```js
async function applyInputDevice(kind, deviceId, render) {
  // Before the user grants permission, device IDs are empty: use the default device.
  const source = deviceId || undefined;
  const stream = await OT.getUserMedia(kind === 'audio'
    ? { audioSource: source, videoSource: null }
    : { audioSource: null, videoSource: source });
  const [track] = stream.getTracks();
  if (localTracks[kind]) {
    localTracks[kind].stop();
  }
  localTracks[kind] = track;
  render(track);
}

// index.js: the camera preview render callback
videoTrack => {
  const $video = $('video', $selectCameraModal);
  $video.get(0).srcObject = new MediaStream([videoTrack]);
}
```

Anything else that receives a preview track now gets a native `MediaStreamTrack`, such as a microphone level meter (the example's `miclevel.js`): `audioTrack.mediaStreamTrack` becomes `audioTrack`, and `audioTrack.on('started', …)` is dropped (the track is live when `getUserMedia` resolves).

## What behaves differently

- **Publishing is explicit.** Twilio `connect()` captures and publishes in one step and fails as a whole if the camera can't open. Vonage connects first; the Publisher captures media and `session.publish()` sends it. Either can fail after the session is connected, so the app needs its own cleanup (above).
- **One Publisher, one stream.** Twilio has a `LocalAudioTrack` and a `LocalVideoTrack`. A Vonage Publisher sends audio and video together as one stream. "Unpublish the video track" becomes `publishVideo(false)`: the stream stays, and other participants get `streamPropertyChanged` with `hasVideo` false instead of an unpublished track.
- **Turning video off releases the camera.** Twilio apps often stop the camera track when the page is backgrounded on mobile (the example does). For a camera source, Vonage's `publishVideo(false)` does the same: it stops the camera track and sends blank frames while the stream stays published. `publishVideo(true)` opens the camera again, which takes a moment and can fail if another app now holds it (`recipe-mute-unmute.md`). The microphone stays open; only `publisher.destroy()` (or `session.unpublish()`, which destroys it by default) releases both.
- **Your own stream is not a session event.** Session `streamCreated` fires only for other clients' streams. For your own, the Publisher fires `streamCreated` and `streamDestroyed`.
- **Rendering.** With `insertDefaultUI: false`, the SDK creates the self-view `<video>` (muted, so no echo) and passes it in `videoElementCreated`. `mediaStreamAvailable` gives the `MediaStream` for any extra element, such as the main stage. The `mirror` option only affects the default UI, so keep any mirroring CSS the app already has.
- **Capture settings.** `resolution` is one of a fixed list (`1920x1080`, `1280x960`, `1280x720`, `640x480`, `640x360`, `320x240`, `320x180`) and `frameRate` is `30`, `15`, `7` or `1`. If the camera can't deliver the requested setting, the SDK uses the next supported one. Twilio passes `width` / `height` / `frameRate` as `getUserMedia` constraints.
- **Device IDs are exact.** The SDK requests `audioSource` / `videoSource` as `deviceId: { exact: id }`. Twilio apps often pass `{ deviceId }` (the example's preview does), which browsers treat as a preference: Chrome can keep the camera that is already open. The Vonage port always opens the chosen device, and fails if it is gone (see Pitfalls).
- **Cleanup on leave.** The SDK destroys the Publisher on `sessionDisconnected`, which stops the camera and microphone. Twilio leaves stopping local tracks to the app.

## Pitfalls

- **Passing `null` as a source.** `audioSource: null` or `videoSource: null` publishes without that source. Apps often use `null` for "no device chosen yet" (the example does); map that to `undefined`. The same goes for the empty `deviceId` that `enumerateDevices()` returns before permission is granted, which a device picker can pass on its first call.
- **Copying `{ exact: deviceId }`.** `audioSource` and `videoSource` take the device ID string, not a constraints object. A constraints object is ignored without an error, and the default device opens.
- **Stale saved device IDs.** A device ID saved in `localStorage` during an earlier visit can be gone. `initPublisher` then fails with `OT_CONSTRAINTS_NOT_SATISFIED` instead of using another device (Twilio's `{ exact }` fails the same way). `recipe-device-switching.md` covers this.
- **Publishing before connect.** `session.publish()` on an unconnected session fails with `OT_NOT_CONNECTED`. `OT.initPublisher()` can run earlier (for example to show a preview while connecting); publish after `session.connect()` succeeds.
- **Leaking the camera on failure.** If `session.publish()` fails, the Publisher may already hold the camera. Call `publisher.destroy()` before surfacing the error.
- **Expecting browser error names.** User-facing error messages often key on the browser's `NotAllowedError`, `NotFoundError`, `NotReadableError` (the example's do). Vonage reports device failures as `OT_*` error names (`OT_USER_MEDIA_ACCESS_DENIED`, `OT_HARDWARE_UNAVAILABLE`, …). Rewrite the lookup against the Vonage error reference (`error-codes`, `recipe-event-handling.md`).
- **Self-view in the wrong place.** `connectionCreated` for participants already in the room fires during `session.connect()`, before the local container exists, so appending the local container puts it after them. Twilio's order (local first) needs a `prepend`.
- **Leaving UI behind when publish fails.** Containers created for other participants during connect stay on the page unless the failure path clears them; `sessionDisconnected` cleanup is not registered yet.
- **Waiting for local tracks in the session handler.** Code that expects the local participant's tracks in the same handler as remote ones (for example `participantConnected(room.localParticipant, room)`) never sees them through session `streamCreated`. Render the self-view from the Publisher.
- **Ending the call to turn the camera off.** `session.unpublish(publisher)` and `publisher.destroy()` stop audio too. For "camera off", use `publishVideo(false)`.
- **Reusing an unpublished Publisher.** After `session.unpublish()` without `preventDefault()`, the Publisher is destroyed; publishing it again fails. Create a new one, or keep it by calling `event.preventDefault()` in its `streamDestroyed` handler.
- **Two cameras open at join.** A preview that is still running when the Publisher starts holds the device twice, and on some phones the second open fails. Stop preview tracks before publishing, or publish the preview's Publisher instead of creating a second one (`preview-tracks` in `mapping.md`).

## Check it works

These steps use the buttons and names of the `quickstart` app in Twilio's [video-quickstart-js](https://github.com/twilio/video-quickstart-js). In your app, do the same checks with its own buttons and screens.

1. Join a room. Your own video appears in your thumbnail, without your own audio playing back, and the browser shows the camera and microphone in use.
2. Pick a non-default camera and microphone in the device modals, then join. The Publisher uses them (check the browser's site permissions popup or `publisher.getVideoSource().deviceId`).
3. Deny camera permission and join. The error modal appears, and a second browser in the same room never sees a participant from this attempt (the session was disconnected).
4. On a phone, join, send the browser to the background, then bring it back. The other participant sees video turn off and on again; audio continues throughout.
5. Click Leave. The camera and microphone indicators turn off.
6. Re-run `detect.mjs`. No `local-tracks`, `preview-tracks`, `local-participant`, `publish-track`, or `local-track-published` hits remain. A `.stop()` on a preview track (the example's `localTracks[kind].stop()`) still matches `track-stop`; it now stops a native `MediaStreamTrack`, so mark it `n/a` in the report.
