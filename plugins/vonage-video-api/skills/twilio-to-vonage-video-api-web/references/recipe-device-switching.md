# Recipe: device-switching

Mapping IDs: `device-options`, `track-restart`
Depends on: `recipe-publish-unpublish.md` (the Publisher and `session.publish`), `recipe-connect-disconnect.md` (`initSession`, `connect`, the token response)
Worked example: [twilio/video-quickstart-js](https://github.com/twilio/video-quickstart-js) at `a6bb119`: `examples/mediadevices/src/helpers.js`, `examples/mediadevices/src/index.js`. Match the app's own code by the IDs in Detection, not by these file names.

This recipe ports choosing a camera, microphone, and speaker, and switching between them before and during a call. Choosing devices once at join (`deviceId` in the `connect` or `createLocalTracks` options, as in the example's main app) is ported in `recipe-publish-unpublish.md`, which maps them to `audioSource` / `videoSource`.

## Detection

| ID | Scanner matches | Also find by reading |
|---|---|---|
| `device-options` | `deviceId: {` (usually `{ exact: id }`), `{ deviceId }` in `connect`, `createLocalTracks`, `createLocal*Track` or `restart` options | Device IDs saved between visits (often in `localStorage`, like the example's `audioDeviceId` / `videoDeviceId`), and `null` used to mean "no device chosen yet". |
| `track-restart` | `.restart(` | The device picker that calls it, the preview that re-renders after it, and code that reads `track.mediaStreamTrack` afterwards (the mediadevices example's waveform). |

Code the scanner does not flag but this recipe also ports: `audioElement.setSinkId(id)` on attached remote audio (speaker selection), and the `createLocalAudioTrack` / `createLocalVideoTrack` fallback next to `restart` (flagged as `local-tracks`, ported below because the Publisher it creates is the one that is switched and published). Device lists from `navigator.mediaDevices.enumerateDevices()` and the `devicechange` listener are native and keep working.

Nearby IDs ported elsewhere: `local-tracks` and `preview-tracks` at join are `recipe-publish-unpublish.md`; `media-stream-track` is `direct`; `attach` (where the remote audio element comes from) is `recipe-subscribe.md`; `connect` and `disconnect` are `recipe-connect-disconnect.md`; `participant-connected` / `participant-disconnected` are `recipe-event-handling.md`.

## Before (Twilio)

Switching devices, `examples/mediadevices/src/helpers.js` (JSDoc removed). Without a track, a new one is created; with one, it is restarted on the new device:

```js
var Video = require('twilio-video');

function applyAudioOutputDeviceSelection(deviceId, audio) {
  return typeof audio.setSinkId === 'function'
    ? audio.setSinkId(deviceId)
    : Promise.reject('This browser does not support setting an audio output device');
}

function applyInputDeviceSelection(deviceId, localTrack, kind) {
  var constraints = { deviceId: { exact: deviceId } };
  if (localTrack) {
    return localTrack.restart(constraints).then(function() {
      return localTrack;
    });
  }
  return kind === 'audio'
    ? Video.createLocalAudioTrack(constraints)
    : Video.createLocalVideoTrack(constraints);
}
```

The device picker, preview, and room, `examples/mediadevices/src/index.js`. The local tracks are created before connecting, published with `connect`, and outlive the Room:

```js
let someRoom = null;
let localAudioTrack = null;
let localVideoTrack = null;
let deviceId;

// Attach the Track to the DOM.
function attachTrack(track, container) {
  let audioEl;
  if (track.kind === 'audio') {
    audioEl = track.attach();
    audioEl.className = 'remote-audio'
    deviceId ? applyAudioOutputDeviceSelection(deviceId, audioEl) : null;
    container.appendChild(audioEl)
  } else {
    container.appendChild(track.attach());
  }
}

// reads selected audio input, and updates preview and room to use the device.
async function applyAudioInputDeviceChange(event) {
  const waveformContainer = document.querySelector('div#audioinputwaveform');
  if (event) {
    event.preventDefault();
    event.stopPropagation();
  }
  localAudioTrack = await applyInputDeviceSelection(deviceSelections.audioinput.value, localAudioTrack, 'audio');
  const canvas = waveformContainer.querySelector('canvas');
  waveform.setStream(new MediaStream([localAudioTrack.mediaStreamTrack]));
  if (!canvas) {
    waveformContainer.appendChild(waveform.element);
  }
  maybeEnableConnectButton();
  return localAudioTrack;
}

// reads selected video input, and updates preview and room to use the device.
async function applyVideoInputDeviceChange(event) {
  if (event) {
    event.preventDefault();
    event.stopPropagation();
  }
  const video = document.querySelector('video#videoinputpreview');
  localVideoTrack = await applyInputDeviceSelection(deviceSelections.videoinput.value, localVideoTrack, 'video');
  localVideoTrack.attach(video);
  maybeEnableConnectButton();
  return localVideoTrack;
}

// reads selected audio output, and updates preview to use the device.
function applyAudioOutputDeviceChange(event) {
  if (event) {
    event.preventDefault();
  }
  deviceId = deviceSelections.audiooutput.value;
  document.querySelectorAll('.remote-audio').forEach(audioEl => {
    if (deviceId) {
      // Note: not supported on safari
      applyAudioOutputDeviceSelection(deviceId, audioEl)
        .then(() => {
          console.log(`Success, audio output device attached: ${deviceId}`);
        })
        .catch(error => {
          let errorMessage = error;
          console.error('ERROR: ', errorMessage);
        });
    }
  })
}

function maybeEnableConnectButton() {
  connectOrDisconnect.disabled = !(localAudioTrack && localVideoTrack);
}

async function connectOrDisconnectRoom(event) {
  event.preventDefault();
  event.stopPropagation();
  if (someRoom) {
    someRoom.disconnect();
    someRoom = null;
  } else {
    const creds = await getRoomCredentials();
    someRoom = await Video.connect(creds.token, {
      tracks: [localVideoTrack, localAudioTrack]
    });

    // sync the preview with connected tracks.
    applyVideoInputDeviceChange();
    applyAudioInputDeviceChange();

    someRoom.participants.forEach(participantConnected);

    // listen as participants connect/disconnect
    someRoom.on('participantConnected', participantConnected);
    someRoom.on('participantDisconnected', participantDisconnected);
  }
  updateRoomBlock(someRoom);
  connectOrDisconnect.disabled = false;
}
```

## After (Vonage)

`helpers.js`. Without a Publisher, one is created on the chosen device; with one, its source is switched. `getDevicesOfKind`, `ensureMediaPermissions`, and `getDeviceSelectionOptions` are native and stay as they are:

```js
const OT = require('@vonage/client-sdk-video');

// One call covers every Subscriber, now and later: there is no per-element sink to set.
function applyAudioOutputDeviceSelection(deviceId) {
  return OT.setAudioOutputDevice(deviceId);
}

function applyInputDeviceSelection(deviceId, publisher, kind) {
  if (publisher) {
    const switched = kind === 'audio'
      ? publisher.setAudioSource(deviceId)
      : publisher.setVideoSource(deviceId);
    return switched.then(() => publisher);
  }
  // One Publisher captures both kinds: the chosen device for this kind, the default for the other.
  // Resolve only once the devices are open: setVideoSource fails before that.
  return new Promise((resolve, reject) => {
    const newPublisher = OT.initPublisher(undefined, {
      insertDefaultUI: false,
      [`${kind}Source`]: deviceId
    }, error => (error ? reject(error) : resolve(newPublisher)));
  });
}
```

`index.js`. One Publisher replaces `localAudioTrack` and `localVideoTrack`. It is the preview before connecting, it is what `Connect` publishes, and it is kept when leaving, as Twilio kept its tracks:

```js
const OT = require('@vonage/client-sdk-video');

let session = null;
let publisher = null;
// Twilio named the room on connect; Vonage needs the name for the token request.
const roomName = `mediadevices-${Math.random().toString(36).slice(2, 10)}`;

const applyButtons = [
  document.querySelector('button#audioinputapply'),
  document.querySelector('button#videoinputapply')
];

function currentDeviceId(kind) {
  return kind === 'audio'
    ? publisher.getAudioSource().getSettings().deviceId
    : publisher.getVideoSource().deviceId;
}

// Switch one device at a time: overlapping switches can leave the Publisher reporting one
// camera while it sends another.
async function applyInputDevice(kind) {
  const select = deviceSelections[`${kind}input`];
  const isNew = !publisher;
  applyButtons.forEach(button => { button.disabled = true; });
  try {
    publisher = await applyInputDeviceSelection(select.value, publisher, kind);
    if (isNew) {
      // Without this, the SDK destroys the Publisher, and the preview, when the call ends.
      publisher.on('streamDestroyed', event => event.preventDefault());
      // The SDK switched microphones itself: the one in use was unplugged, or the system
      // default changed. Show the device it now uses.
      publisher.on('audioInputDeviceChanged', ({ device }) => {
        deviceSelections.audioinput.value = device.deviceId;
        showAudioWaveform();
      });
    }
  } catch (error) {
    // The Publisher keeps its previous device. Show that one again.
    console.error(`Could not use the selected ${kind} input:`, error.name);
    if (publisher) {
      select.value = currentDeviceId(kind);
    }
  } finally {
    applyButtons.forEach(button => { button.disabled = false; });
  }
}

function showAudioWaveform() {
  const waveformContainer = document.querySelector('div#audioinputwaveform');
  const canvas = waveformContainer.querySelector('canvas');
  // Every switch replaces the microphone track, so read it again each time.
  waveform.setStream(new MediaStream([publisher.getAudioSource()]));
  if (!canvas) {
    waveformContainer.appendChild(waveform.element);
  }
}

// reads selected audio input, and updates preview and room to use the device.
async function applyAudioInputDeviceChange(event) {
  if (event) {
    event.preventDefault();
    event.stopPropagation();
  }
  await applyInputDevice('audio');
  if (publisher) {
    showAudioWaveform();
  }
  maybeEnableConnectButton();
  return publisher;
}

// reads selected video input, and updates preview and room to use the device.
async function applyVideoInputDeviceChange(event) {
  if (event) {
    event.preventDefault();
    event.stopPropagation();
  }
  const video = document.querySelector('video#videoinputpreview');
  await applyInputDevice('video');
  if (publisher) {
    // Every switch replaces the camera track: render the current one.
    video.srcObject = new MediaStream([publisher.getVideoSource().track]);
  }
  maybeEnableConnectButton();
  return publisher;
}

// reads selected audio output, and applies it to every Subscriber.
function applyAudioOutputDeviceChange(event) {
  if (event) {
    event.preventDefault();
  }
  const deviceId = deviceSelections.audiooutput.value;
  // Note: not supported in every browser (see OT.setAudioOutputDevice in the Vonage reference)
  applyAudioOutputDeviceSelection(deviceId)
    .then(() => {
      console.log(`Success, audio output device attached: ${deviceId}`);
    })
    .catch(error => {
      console.error('ERROR: ', error.name, error.message);
    });
}

function maybeEnableConnectButton() {
  connectOrDisconnect.disabled = !publisher;
}

async function connectOrDisconnectRoom(event) {
  event.preventDefault();
  event.stopPropagation();
  if (session) {
    // The Publisher stays (see its streamDestroyed handler), so the preview keeps running.
    session.disconnect();
    session = null;
  } else {
    connectOrDisconnect.disabled = true;
    try {
      const creds = await getRoomCredentials(roomName);
      session = OT.initSession(creds.applicationId, creds.sessionId);

      // ...streamCreated (recipe-subscribe.md) and connectionCreated / connectionDestroyed
      // (recipe-event-handling.md) handlers, registered before connect.

      await session.connect.promise(creds.token);
      // Publish the Publisher the preview already uses: the devices are not opened twice.
      // Twilio then re-applied both devices to sync the preview; here the preview is the
      // published Publisher, so there is nothing to sync.
      await session.publish.promise(publisher);
    } catch (error) {
      // Leave again, but keep the Publisher: it is still the preview.
      if (session) {
        session.disconnect();
        session = null;
      }
      console.error('Could not join the room:', error.name || error.message);
    }
  }
  updateRoomBlock(session && { name: roomName });
  connectOrDisconnect.disabled = false;
}
```

`attachTrack` loses its `applyAudioOutputDeviceSelection` line, and the module-level `deviceId` goes: the speaker chosen with `OT.setAudioOutputDevice` also applies to Subscribers created later. The rest of `attachTrack` is `recipe-subscribe.md`. `getRoomCredentials` (`examples/util/getroomcredentials.js`) now sends the room name and returns the token response from `recipe-connect-disconnect.md`:

```js
async function getRoomCredentials(roomName, identity = randomName()) {
  const params = new URLSearchParams({ identity, roomName });
  const response = await fetch(`/token?${params}`);
  if (!response.ok) {
    throw new Error(`Could not get a token (${response.status})`);
  }
  return response.json();
}
```

General mapping for other apps:

| Twilio | Vonage |
|---|---|
| `connect` / `createLocalTracks` / `createLocal*Track` option `audio: { deviceId: { exact: id } }` | `OT.initPublisher(target, { audioSource: id })`, the plain ID string (`recipe-publish-unpublish.md`) |
| Option `video: { deviceId: { exact: id } }` | `OT.initPublisher(target, { videoSource: id })` |
| `localVideoTrack.restart({ deviceId: { exact: id } })` | `await publisher.setVideoSource(id)` |
| `localAudioTrack.restart({ deviceId: { exact: id } })` | `await publisher.setAudioSource(id)`. It also takes an audio `MediaStreamTrack`. |
| `restart({ facingMode: 'environment' })` to flip a phone camera | `await publisher.cycleVideo()` moves to the next camera and resolves with its `deviceId`. `facingMode` exists only at creation, as an `initPublisher` / `OT.getUserMedia` option. |
| `unpublishTrack(oldTrack)` + `publishTrack(newTrack)` to change device | `setVideoSource` / `setAudioSource`. The stream stays published; other participants see no `streamDestroyed`. |
| `localTrack.mediaStreamTrack` after a switch | `publisher.getVideoSource().track` / `publisher.getAudioSource()`, read again after every switch |
| The device a local track uses (`mediaStreamTrack.getSettings().deviceId`) | `publisher.getVideoSource().deviceId`; `publisher.getAudioSource().getSettings().deviceId` |
| `navigator.mediaDevices.enumerateDevices()` | Keep it, or `OT.getDevices()` (kinds `audioInput` / `videoInput`, same `deviceId` values). `OT.getAudioOutputDevices()` lists speakers. |
| `audioElement.setSinkId(id)` on each attached remote audio element | `OT.setAudioOutputDevice(id)` once; `OT.getActiveAudioOutputDevice()` reads it back |
| App code that restarts the microphone track on `devicechange` when the one in use disappears | Nothing: the SDK does it and fires the Publisher's `audioInputDeviceChanged`. Keep the app's code only with `disableAudioInputDeviceManagement: true`. |

## What behaves differently

- **One Publisher for both devices.** Twilio has a track per device, so the example can create the audio track first and the video track later. Vonage captures both in one Publisher, so the first device choice opens the camera and the microphone (the other kind on its default device), and later choices switch the existing Publisher (in the example, the first and later Apply clicks). A Publisher created with `audioSource: null` or `videoSource: null` can never gain that kind: `setAudioSource` rejects with `OT_NOT_SUPPORTED`, and `setVideoSource` rejects with `OT_SET_VIDEO_SOURCE_FAILURE`.
- **The track is replaced, not restarted.** `restart()` keeps the same `LocalTrack` object. `setVideoSource` / `setAudioSource` stop the old `MediaStreamTrack` (`readyState` `'ended'`) and put a new one in the Publisher. The Publisher's own element and the `MediaStream` from `mediaStreamAvailable` follow the switch; anything built from the old track (a `new MediaStream([track])` preview, a Web Audio meter) does not.
- **Camera switching needs a camera Publisher.** `setVideoSource` and `cycleVideo` reject with `OT_SET_VIDEO_SOURCE_FAILURE` (code 1040) for a screen-sharing Publisher or one whose `videoSource` is a `MediaStreamTrack`. To change those sources, create a new Publisher. It also rejects until `initPublisher` has finished opening the camera, so wait for its completion callback.
- **Switching with video off works.** After `publishVideo(false)`, `setVideoSource` succeeds and `getVideoSource().track` stays `null`; `publishVideo(true)` opens the new camera.
- **The SDK manages the microphone.** By default, on every `devicechange` the SDK moves the Publisher to the `default` microphone when the one in use was unplugged, or when the system default changed (for example, a headset was plugged in), even if the user had chosen another microphone. It fires `audioInputDeviceChanged` with the new `device` (`deviceId`, `label`), not for your own `setAudioSource` calls. Twilio leaves this to the app. Set `disableAudioInputDeviceManagement: true` in `initPublisher` only if the app handles device changes itself.
- **Speaker selection is global.** `OT.setAudioOutputDevice(id)` applies to all Subscribers, including later ones. It rejects with `OT_INVALID_AUDIO_OUTPUT_SOURCE` for an unknown ID. The Vonage reference lists the browsers that support it (desktop Chrome, Edge, Opera, Firefox 116+, Safari 26+).
- **Leaving ends the local media unless the app keeps it.** Twilio's local tracks outlive the Room. The SDK destroys a Publisher when its session disconnects, unless the Publisher's `streamDestroyed` handler calls `event.preventDefault()`. Then it can be published again on the next connect.

## Pitfalls

- **Passing `{ exact: id }`.** `setVideoSource({ exact: id })` rejects with `OT_INVALID_VIDEO_SOURCE` (code 1041). In `initPublisher`, a constraints object as `videoSource` is ignored without an error, and the default camera opens. Pass the ID string.
- **Switching before the camera is open.** `setVideoSource` straight after a synchronous `OT.initPublisher()` rejects with `OT_SET_VIDEO_SOURCE_FAILURE`. Switch after the completion callback (or `initPublisher.promise`) succeeds.
- **Overlapping switches.** Two `setVideoSource` calls in flight can leave `getVideoSource().deviceId` naming one camera while the track comes from the other. Disable the device controls until the switch settles.
- **Rendering the old track.** A preview or meter built from `getVideoSource().track` / `getAudioSource()` keeps showing the stopped track after a switch: a frozen or black preview, or a flat waveform. Rebuild it after every switch and in `audioInputDeviceChanged`, or render the SDK's element / `mediaStreamAvailable` stream (keep that element `muted`: the stream includes your microphone). The video track is also replaced by `publishVideo(true)` after `publishVideo(false)`, and by `applyVideoFilter` / `clearVideoFilter`: a copied track then shows the unfiltered camera in the self-view while other participants see the filter. Rebuild the preview after each of those too, from the current `getVideoSource().track`. In Firefox and Safari the SDK sets `srcObject` on its own element again after a track swap; do the same for any extra element that shows the stream. Assign the new stream straight over the old one: setting `srcObject = null` in between shows a black flash on every swap.
- **The device picker out of step.** After an automatic microphone switch, the picker still shows the old device. Update it in `audioInputDeviceChanged`. After a failed switch, the Publisher keeps its previous device: reset the picker from `currentDeviceId`.
- **Stale saved device IDs.** An ID saved in an earlier visit (for example in `localStorage`) can be gone. `initPublisher` then fails with `OT_CONSTRAINTS_NOT_SATISFIED`, and `setVideoSource` with `OT_INVALID_VIDEO_SOURCE`. Check the ID against `OT.getDevices()` first, or retry without it.
- **Device IDs before permission.** Before the user grants camera and microphone access, `enumerateDevices()` / `OT.getDevices()` return empty IDs and labels. The example asks for permission first (`ensureMediaPermissions`); keep that.
- **Losing the Publisher on leave.** Without the `streamDestroyed` `preventDefault()`, the Publisher is destroyed when the call ends: the preview stops, and the next `setVideoSource` rejects with `OT_SET_VIDEO_SOURCE_FAILURE`. Either keep it as above, or create a new Publisher for the next call.
- **Per-element `setSinkId`.** Calling `setSinkId` on a Subscriber's element misses Subscribers created later. Use `OT.setAudioOutputDevice`.

## Check it works

These steps use the buttons and names of the `examples/mediadevices` app in Twilio's [video-quickstart-js](https://github.com/twilio/video-quickstart-js). In your app, do the same checks with its own buttons and screens.

1. Load the page in a browser with two cameras and two microphones (or Chrome with `--use-fake-device-for-media-stream=device-count=2 --use-fake-ui-for-media-stream`). Choose a microphone: its input shows in any level meter the app has (in the example, the waveform moves and Connect is enabled).
2. Choose the second camera. The preview shows it, `publisher.getVideoSource().deviceId` equals the selected ID, and the browser shows one camera in use.
3. Join a room, and join the same room from a second browser. Switch camera and microphone in the first browser. The second browser sees and hears the new devices without the participant leaving or the stream being recreated (no `streamDestroyed`).
4. Leave the call. If the app keeps its preview between calls (the example does), the preview keeps running, and joining again publishes the same Publisher without opening the camera a second time.
5. Choose another speaker. Remote audio moves to it, including for a participant who joins afterwards. `OT.getActiveAudioOutputDevice()` returns the chosen ID.
6. Unplug the microphone in use. The device picker switches to the default microphone, any level meter keeps moving, and the second browser still hears the participant.
7. Re-run `detect.mjs`. No `device-options` or `track-restart` hits remain in the ported files. `track.stop()` on a native `MediaStreamTrack` (the example's `ensureMediaPermissions`) still matches `track-stop`; it is `n/a`.
