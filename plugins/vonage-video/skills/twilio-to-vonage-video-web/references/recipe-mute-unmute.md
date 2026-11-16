# Recipe: mute-unmute

Mapping IDs: `track-enable`, `track-stop`, `track-enabled-event`
Depends on: `recipe-publish-unpublish.md` (a published `publisher`), `recipe-subscribe.md` (Subscribers for the remote side)
Worked example: [twilio/video-quickstart-js](https://github.com/twilio/video-quickstart-js) at `a6bb119`: `examples/localmediacontrols/src/helpers.js`, `examples/localmediacontrols/src/index.js`. Match the app's own code by the IDs in Detection, not by these file names.

This recipe ports muting and unmuting your own microphone and camera, and reacting when another participant mutes theirs. Starting or stopping the whole Publisher is `recipe-publish-unpublish.md`.

## Detection

| ID | Scanner matches | Also find by reading |
|---|---|---|
| `track-enable` | `.enable(`, `.disable(` | `track.enable(false)` (same as `disable()`). Mute buttons that loop over `localParticipant.audioTracks` / `videoTracks` (reported as `participant-tracks`). Local `track.isEnabled` reads that set button state. |
| `track-stop` | `.stop(` on a name containing `track` | What the stop is for: turning the camera off while staying in the call (port here), releasing local media when leaving (nothing to port, see below), or stopping a preview or native `MediaStreamTrack` (`n/a` after `recipe-publish-unpublish.md`). Stops on published tracks when leaving or backgrounding are ported by `recipe-publish-unpublish.md`; stops on preview tracks become `n/a`. |
| `track-enabled-event` | `.on('trackEnabled' \| 'trackDisabled' \| 'enabled' \| 'disabled')` | Handlers registered inside a `trackSubscribed` handler (as in the example below). `'enabled'` / `'disabled'` listeners on local tracks that update the app's own buttons. `publication.isTrackEnabled`. |

Nearby IDs ported elsewhere: `remote-enabled` (remote `track.isEnabled`) is `direct` (`stream.hasAudio` / `stream.hasVideo`) and is shown below; `publish-track` (`unpublishTrack` to turn the camera off) is `recipe-publish-unpublish.md`; `track-stopped` is `direct` (Publisher `mediaStopped`); `participant-tracks` and `attach` are `recipe-subscribe.md`; track switch-off is `bandwidth-profile` (`decide`).

## Before (Twilio)

Muting your own media and watching remote mutes, `examples/localmediacontrols/src/helpers.js` (JSDoc removed):

```js
function muteOrUnmuteYourMedia(room, kind, action) {
  const publications = kind === 'audio'
    ? room.localParticipant.audioTracks
    : room.localParticipant.videoTracks;

  publications.forEach(function(publication) {
    if (action === 'mute') {
      publication.track.disable();
    } else {
      publication.track.enable();
    }
  });
}

function muteYourAudio(room) {
  muteOrUnmuteYourMedia(room, 'audio', 'mute');
}

function muteYourVideo(room) {
  muteOrUnmuteYourMedia(room, 'video', 'mute');
}

function unmuteYourAudio(room) {
  muteOrUnmuteYourMedia(room, 'audio', 'unmute');
}

function unmuteYourVideo(room) {
  muteOrUnmuteYourMedia(room, 'video', 'unmute');
}

function participantMutedOrUnmutedMedia(room, onMutedMedia, onUnmutedMedia) {
  room.on('trackSubscribed', function(track, publication, participant) {
    track.on('disabled', function() {
      return onMutedMedia(track, participant);
    });
    track.on('enabled', function() {
      return onUnmutedMedia(track, participant);
    });
  });
}
```

Joining, the buttons, and the remote side, `examples/localmediacontrols/src/index.js` (inside its async IIFE). `roomP1` publishes the camera and microphone; `roomP2` is a second participant in the same page that only views:

```js
// Get the credentials to connect to the Room.
const credsP1 = await getRoomCredentials();
const credsP2 = await getRoomCredentials();

// Create room instance and name for participants to join.
const roomP1 = await Video.connect(credsP1.token);

// Set room name for participant 2 to join.
roomName = roomP1.name;

// Connecting remote participants.
const roomP2 = await Video.connect(credsP2.token, {
  name: roomName,
  tracks: []
});

// Muting audio track and video tracks click handlers
muteAudioBtn.onclick = () => {
  const mute = !muteAudioBtn.classList.contains('muted');
  const activeIcon = document.getElementById('activeIcon');
  const inactiveIcon = document.getElementById('inactiveIcon');

  if(mute) {
    muteYourAudio(roomP1);
    muteAudioBtn.classList.add('muted');
    muteAudioBtn.innerText = 'Enable Audio';
    activeIcon.id = 'inactiveIcon';
    inactiveIcon.id = 'activeIcon';

  } else {
    unmuteYourAudio(roomP1);
    muteAudioBtn.classList.remove('muted');
    muteAudioBtn.innerText = 'Disable Audio';
    activeIcon.id = 'inactiveIcon';
    inactiveIcon.id = 'activeIcon';
  }
}

muteVideoBtn.onclick = () => {
  const mute = !muteVideoBtn.classList.contains('muted');

  if(mute) {
    muteYourVideo(roomP1);
    muteVideoBtn.classList.add('muted');
    muteVideoBtn.innerText = 'Enable Video';
  } else {
    unmuteYourVideo(roomP1);
    muteVideoBtn.classList.remove('muted');
    muteVideoBtn.innerText = 'Disable Video';
  }
}

// Starts video upon P2 joining room
roomP2.on('trackSubscribed', track => {
  if (track.isEnabled) {
    if (track.kind === 'audio') {
      audioPreview.appendChild(track.attach());
    } else{
      videoPreview.appendChild(track.attach());
    }
  }
});

participantMutedOrUnmutedMedia(roomP2, track => {
  track.detach().forEach(element => {
    element.srcObject = null;
    element.remove();
  });
}, track => {
    if (track.kind === 'audio') {
      audioPreview.appendChild(track.attach());
    }
    if (track.kind === 'video') {
      videoPreview.appendChild(track.attach());
    }
});

// Disconnect from the Room
window.onbeforeunload = () => {
  roomP1.disconnect();
  roomP2.disconnect();
  roomName = null;
}
```

## After (Vonage)

`helpers.js`. Muting is a Publisher call per kind instead of a loop over tracks, and it returns a Promise. It does not throw; the Promise rejects when:

- **Audio, either way:** the Publisher is not published (before `session.publish` succeeds, or after it is unpublished, destroyed, or the session disconnects): `Cannot publish audio before publishing to a session`.
- **Video on:** the camera cannot be reopened: `OT_HARDWARE_UNAVAILABLE` (another app holds it), `OT_USER_MEDIA_ACCESS_DENIED`, `OT_NO_DEVICES_FOUND` (camera unplugged).
- **Video, either way:** the Publisher has no video source (`videoSource: null`): `OT_NOT_SUPPORTED`.

Remote changes come from the session:

```js
function muteOrUnmuteYourMedia(publisher, kind, action) {
  const enabled = action === 'unmute';
  return kind === 'audio'
    ? publisher.publishAudio.promise(enabled)
    : publisher.publishVideo.promise(enabled);
}

function muteYourAudio(publisher) {
  return muteOrUnmuteYourMedia(publisher, 'audio', 'mute');
}

function muteYourVideo(publisher) {
  return muteOrUnmuteYourMedia(publisher, 'video', 'mute');
}

function unmuteYourAudio(publisher) {
  return muteOrUnmuteYourMedia(publisher, 'audio', 'unmute');
}

function unmuteYourVideo(publisher) {
  return muteOrUnmuteYourMedia(publisher, 'video', 'unmute');
}

// Calls onMutedMedia / onUnmutedMedia with ('audio' | 'video', stream).
function participantMutedOrUnmutedMedia(session, onMutedMedia, onUnmutedMedia) {
  session.on('streamPropertyChanged', function({ stream, changedProperty, newValue }) {
    if (changedProperty !== 'hasAudio' && changedProperty !== 'hasVideo') {
      return;
    }
    // The session reports changes to your own stream too.
    if (stream.connection.connectionId === session.connection.connectionId) {
      return;
    }
    const kind = changedProperty === 'hasAudio' ? 'audio' : 'video';
    return newValue ? onUnmutedMedia(kind, stream) : onMutedMedia(kind, stream);
  });
}
```

`index.js`, inside the same async IIFE. Twilio's demo joins one room twice from one page, but `OT.initSession()` returns the existing Session for a `sessionId`, so a page is one participant: each tab joins once, publishes, and shows the other participants. Open the page in a second tab with the same `?room=` to see the remote side. `getRoomCredentials(roomName)` is the port of `examples/util/getroomcredentials.js` in `recipe-screen-share.md`.

The buttons act on `publisher` once it is published, wait for the change, and keep the button in step when turning the camera back on fails. The remote side is registered before `connect()`. The Subscriber's element plays audio and video, so it stays in the page; video is hidden instead of detached, and audio needs nothing:

```js
// Keep both buttons disabled until the publish below succeeds.
muteAudioBtn.disabled = true;
muteVideoBtn.disabled = true;

// One participant per page: a second tab with the same ?room= is the remote participant.
const params = new URLSearchParams(window.location.search);
roomName = params.get('room') || `localmediacontrols-${Math.random().toString(36).slice(2, 10)}`;
params.set('room', roomName);
window.history.replaceState(null, '', `?${params}`);

const creds = await getRoomCredentials(roomName);
const session = OT.initSession(creds.applicationId, creds.sessionId);

// The remote side, registered before connect() so participants already in the room are shown.
session.on('streamCreated', ({ stream }) => {
  const subscriber = session.subscribe(stream, undefined, { insertDefaultUI: false }, error => {
    if (error) {
      console.warn('Could not subscribe:', error.message);
    }
  });
  let videoElement = null;
  subscriber.on('videoElementCreated', ({ element }) => {
    videoElement = element;
    // The stream can arrive with video already off (Twilio: track.isEnabled).
    element.style.opacity = stream.hasVideo ? '' : '0';
    videoPreview.appendChild(element);
  });
  // Fires whenever video stops or resumes: the publisher muted it (reason 'publishVideo'),
  // the network dropped it (reason 'quality'), and so on.
  subscriber.on('videoDisabled', () => {
    if (videoElement) {
      videoElement.style.opacity = '0';
    }
  });
  subscriber.on('videoEnabled', () => {
    if (videoElement) {
      videoElement.style.opacity = '';
    }
  });
});

// Twilio removed the muted track's element here. Use these callbacks for mute indicators only.
participantMutedOrUnmutedMedia(session, kind => {
  videoPreview.classList.add(`${kind}-muted`);
}, kind => {
  videoPreview.classList.remove(`${kind}-muted`);
});

session.on('sessionDisconnected', () => {
  // The SDK destroys the Publisher, and the next call's Publisher starts unmuted.
  // Reset the buttons to match, disabled until the next publish succeeds.
  for (const button of [muteAudioBtn, muteVideoBtn]) {
    button.disabled = true;
    button.classList.remove('muted');
  }
  muteAudioBtn.innerText = 'Disable Audio';
  muteVideoBtn.innerText = 'Disable Video';
});

await session.connect.promise(creds.token);

// Disconnect from the Session
window.onbeforeunload = () => {
  session.disconnect();
  roomName = null;
}

// Twilio's connect() published the camera and microphone (recipe-publish-unpublish.md).
// The demo shows no self-view, so the Publisher's element is not added to the page.
const publisher = OT.initPublisher(undefined, { insertDefaultUI: false });
try {
  await session.publish.promise(publisher);
} catch (error) {
  // Release the camera and microphone. This tab still sees and hears the others.
  publisher.destroy();
  console.warn('Could not publish:', error.name);
  return;
}
muteAudioBtn.disabled = false;
muteVideoBtn.disabled = false;

// Muting audio track and video tracks click handlers.
// Both ignore clicks while a change runs, and re-enable only if still published:
// sessionDisconnected may have disabled the button in the meantime.
muteAudioBtn.onclick = async () => {
  const mute = !muteAudioBtn.classList.contains('muted');
  const activeIcon = document.getElementById('activeIcon');
  const inactiveIcon = document.getElementById('inactiveIcon');
  muteAudioBtn.disabled = true;

  try {
    if(mute) {
      await muteYourAudio(publisher);
      muteAudioBtn.classList.add('muted');
      muteAudioBtn.innerText = 'Enable Audio';
      activeIcon.id = 'inactiveIcon';
      inactiveIcon.id = 'activeIcon';

    } else {
      await unmuteYourAudio(publisher);
      muteAudioBtn.classList.remove('muted');
      muteAudioBtn.innerText = 'Disable Audio';
      activeIcon.id = 'inactiveIcon';
      inactiveIcon.id = 'activeIcon';
    }
  } catch (error) {
    // Only when the Publisher is no longer published. The button keeps its state.
    console.warn('Could not change the microphone:', error.message);
  } finally {
    muteAudioBtn.disabled = !publisher.session;
  }
}

muteVideoBtn.onclick = async () => {
  const mute = !muteVideoBtn.classList.contains('muted');
  // Turning video on reopens the camera, which takes a moment.
  muteVideoBtn.disabled = true;

  try {
    if(mute) {
      await muteYourVideo(publisher);
      muteVideoBtn.classList.add('muted');
      muteVideoBtn.innerText = 'Enable Video';
    } else {
      try {
        await unmuteYourVideo(publisher);
        muteVideoBtn.classList.remove('muted');
        muteVideoBtn.innerText = 'Disable Video';
      } catch (error) {
        // The camera could not be reopened (OT_HARDWARE_UNAVAILABLE when another app holds it,
        // OT_USER_MEDIA_ACCESS_DENIED, OT_NO_DEVICES_FOUND, ...). Video is still off, but the
        // Publisher is left asking for it: set it back to off, as the button still shows.
        console.warn('Could not turn the camera on:', error.name);
        await muteYourVideo(publisher);
      }
    }
  } catch (error) {
    console.warn('Could not change the camera:', error.name);
  } finally {
    muteVideoBtn.disabled = !publisher.session;
  }
}
```

Elsewhere in the file, `require('twilio-video')` becomes `const OT = require('@vonage/client-sdk-video')` (`import`), and the `audioPreview` constant goes: that container is no longer used.

If the app also shows the stream on a main stage (`setMediaStream` in `recipe-subscribe.md`), hide that copy in the same `videoDisabled` / `videoEnabled` handlers.

General mapping for other apps:

| Twilio | Vonage |
|---|---|
| `localAudioTrack.disable()` / `enable()` / `enable(bool)` | `publisher.publishAudio(bool)`, or `await publisher.publishAudio.promise(bool)` once published |
| `localVideoTrack.disable()` / `enable()` / `enable(bool)` | `publisher.publishVideo(bool)`, or `await publisher.publishVideo.promise(bool)`. Await it when turning video on: it reopens the camera and can fail. |
| `localVideoTrack.stop()` + `unpublishTrack()` to turn the camera off, then `createLocalVideoTrack()` + `publishTrack()` | `publisher.publishVideo(false)`, then `publisher.publishVideo(true)`. A camera source is released and reopened. |
| `localTrack.stop()` when leaving | Nothing: the SDK destroys the Publisher on `sessionDisconnected`. To release devices without leaving, `publisher.destroy()` (`recipe-publish-unpublish.md`). |
| Joining muted: disable the tracks right after `createLocalTracks()` / `connect()` | `OT.initPublisher(target, { publishAudio: false, publishVideo: false })` |
| Local `track.isEnabled` | The state your controls last set successfully. Not `publisher.stream.hasAudio` / `hasVideo` straight after unmuting (see below). |
| Local `track.on('enabled' \| 'disabled')` | Update the UI after the `publishAudio` / `publishVideo` call, or from session `streamPropertyChanged` for your own stream |
| Remote `track.on('enabled' \| 'disabled')`, `trackEnabled` / `trackDisabled` on the participant or room | `session.on('streamPropertyChanged')` with `changedProperty` `'hasAudio'` / `'hasVideo'` and `newValue`; for video shown on screen, Subscriber `videoEnabled` / `videoDisabled` |
| Remote `track.isEnabled`, `publication.isTrackEnabled` | `stream.hasAudio` / `stream.hasVideo` |
| Muting a remote participant for yourself only (`audioElement.muted = true`, detaching the track) | `subscriber.subscribeToAudio(false)` / `subscribeToVideo(false)`. Other participants are not affected. |

## What behaves differently

- **Mute is a Publisher property.** Twilio disables each local track. A Vonage Publisher sends one stream, and `publishAudio` / `publishVideo` turn its audio or video on and off. The stream stays published; other participants get `streamPropertyChanged`, not `streamDestroyed`.
- **Turning video off releases the camera.** For a camera source, `publishVideo(false)` stops the camera track (the camera light goes off) and sends blank frames. `publishVideo(true)` asks for the camera again: it takes a moment and can fail, for example with `OT_HARDWARE_UNAVAILABLE` when another app now holds the camera. Twilio's `disable()` keeps the camera open, and `enable()` is instant. A Publisher whose `videoSource` is a `MediaStreamTrack` is only disabled; that source keeps running.
- **Muting audio keeps the microphone open.** `publishAudio(false)` disables the microphone track, as Twilio's `disable()` does. The browser's microphone indicator stays on.
- **`publishAudio.promise()` needs a published Publisher.** It rejects with `Cannot publish audio before publishing to a session`. `publishVideo.promise()` does not check, and before publishing it changes only local capture. Before publishing, use the synchronous calls or the `publishAudio` / `publishVideo` options of `OT.initPublisher`.
- **Your own stream state lags on unmute.** `publisher.stream.hasAudio` / `hasVideo` turn `false` as soon as you mute, but turn `true` only after the server confirms the unmute. Twilio's local `track.isEnabled` changes at once.
- **Remote events come from the session.** Twilio fires `disabled` / `enabled` on each subscribed track. Vonage fires one session `streamPropertyChanged` for every stream in the session, subscribed or not, including your own. There is no Subscriber event for audio; for video, the Subscriber fires `videoDisabled` / `videoEnabled` with a `reason`.
- **Video can stop without anyone muting.** A Subscriber fires `videoDisabled` with reason `'quality'` when the network drops video (audio fallback), and with `'subscribeToVideo'` when the app turns it off. `stream.hasVideo` stays `true` in those cases. Twilio reports these as track switch-off (`bandwidth-profile`), not as `disabled`.
- **One Session per page.** Twilio's demo connects the page to one room twice, as a publisher and as a viewer. `OT.initSession()` returns the existing Session object for a `sessionId`, a second `connect()` on it only logs `Cannot connect, the session is already connecting` (its promise never settles), and session `streamCreated` never fires for your own streams. The port runs one participant per tab. Apps with one participant per page need no change.
- **Vonage can mute you remotely.** A client whose token has the `moderator` role can call `session.forceMuteStream()` or `forceMuteAll()`. The muted Publisher fires `muteForced` and stops sending audio. Twilio Video has no client-side equivalent. The token endpoint in `assets/token-endpoint.js` issues `publisher` tokens, which cannot force-mute.

## Pitfalls

- **Detaching the remote element on mute.** Porting `track.detach()` / `element.remove()` to the Subscriber's element stops the audio as well, and Vonage won't recreate the element on unmute. Hide video with CSS; do nothing to the element for audio.
- **Hiding video only on `streamPropertyChanged`.** It misses video dropped for quality, which leaves a frozen or black tile. Drive the `<video>` from the Subscriber's `videoDisabled` / `videoEnabled`, and use `streamPropertyChanged` for mute indicators.
- **Treating your own stream as remote.** Session `streamPropertyChanged` includes your own stream. Skip it, or a "participant muted" indicator lights up for yourself.
- **Not awaiting `publishVideo(true)`.** Flipping the button before the camera reopens shows video as on when it may fail. Disable the button while it runs. On failure, video stays off but the Publisher still has video requested; call `publishVideo(false)` so it matches the button again.
- **Rendering from `publisher.stream` right after unmuting.** It still says `false` until the server confirms. Use the result of the call.
- **Mute controls before publishing.** With no published Publisher, `publishAudio.promise` rejects, and the other calls change only local capture. Keep the controls disabled until `session.publish` succeeds.
- **Carrying mute state into the next call.** The Publisher is destroyed on `sessionDisconnected`, and a new one starts unmuted unless `initPublisher` options say otherwise. Reset the buttons when the call ends, or pass the saved state to the next `initPublisher` on purpose.
- **Unpublishing to mute.** `session.unpublish(publisher)` or `publisher.destroy()` ends the stream for both audio and video, and other participants get `streamDestroyed`. Use `publishAudio(false)` / `publishVideo(false)`.
- **Ignoring `muteForced`.** If any client gets a `moderator` token, listen for the Publisher's `muteForced` and show the microphone as muted. Otherwise the button says unmuted while no audio is sent.

## Check it works

These steps use the buttons and names of the `examples/localmediacontrols` app in Twilio's [video-quickstart-js](https://github.com/twilio/video-quickstart-js). In your app, do the same checks with its own buttons and screens.

1. Open the page in tab A, then open the same URL, including `?room=`, in tab B (or another browser). Each tab shows the other in RemoteParticipant View. Mute audio in A. B hears nothing, and B's container gets the `audio-muted` class. A's microphone indicator stays on. Unmute: B hears A again.
2. Disable video in A. A's camera light turns off, and B's tile for A hides its video while A's audio continues. Enable video: the camera light comes on, and B sees A's video again.
3. Disable video in A, open the camera in another app (or unplug it), then click Enable Video in A. A logs `Could not turn the camera on`, the button still says Enable Video, and B still sees A's video as off.
4. With A's video off, join from B. B's tile for A starts hidden, and B hears A.
5. Mute A, leave, and rejoin. A's buttons show unmuted, are disabled until A publishes, and A is heard.
6. Re-run `detect.mjs`. No `track-enable` or `track-enabled-event` hits remain in the ported files. Any `track-stop` hit left is a native `MediaStreamTrack` (`n/a`) or belongs to another recipe.
