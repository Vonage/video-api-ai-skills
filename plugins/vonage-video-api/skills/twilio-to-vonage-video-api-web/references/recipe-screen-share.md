# Recipe: screen-share

Mapping IDs: `screen-share`
Depends on: `recipe-connect-disconnect.md` (a connected `session`, and the token response `{ applicationId, sessionId, token }`), `recipe-subscribe.md` (camera streams from other participants)
Worked example: [twilio/video-quickstart-js](https://github.com/twilio/video-quickstart-js) at `a6bb119`: `examples/screenshare/src/helpers.js`, `examples/screenshare/src/index.js`. Match the app's own code by the IDs in Detection, not by these file names.

This recipe ports capturing your screen, publishing it next to the camera, stopping it from the app or from the browser, and showing other participants' screens. Muting the camera is `recipe-mute-unmute.md`; switching cameras is `recipe-device-switching.md`.

## Detection

| ID | Scanner matches | Also find by reading |
|---|---|---|
| `screen-share` | `.getDisplayMedia(`, `new LocalVideoTrack(` (also listed as `track-from-media`; pick `screen-share` when the track comes from `getDisplayMedia`) | Everything that handles the screen track, which the scanner reports under other IDs: its `publishTrack` / `unpublishTrack` (`publish-track`), its `stopped` listener (`track-stopped`), `screenTrack.stop()` (`track-stop`), `screenTrack.attach()` for the self-view (`attach`), and the remote `trackPublished` / `trackUnpublished` / `subscribed` handlers that show it (`track-subscribed`, `track-unsubscribed`, `publication`, `attach`). Remote code that tells the screen from the camera by `track.name` / `publication.trackName` (`track-name`) or by a second video track per participant. Checks for `navigator.mediaDevices.getDisplayMedia` support. |

Screen-share code usually mixes IDs: the capture, publishing, stopping, and remote rendering of the shared screen are ported here, while `connect` and `disconnect` in the same files are `recipe-connect-disconnect.md` and `logger` is `direct`.

Nearby IDs ported elsewhere: `track-from-media` (a `LocalVideoTrack` from a camera or canvas track) is `direct`; `track-stopped` on camera or microphone tracks is `direct` (Publisher `mediaStopped`); `capture-options` is `direct` and does not apply to screens (see below); rendering camera streams is `recipe-subscribe.md`.

## Before (Twilio)

Capturing the screen, `examples/screenshare/src/helpers.js`:

```js
'use strict';

const Video = require('twilio-video');

/**
 * Create a LocalVideoTrack for your screen. You can then share it
 * with other Participants in the Room.
 * @param {number} height - Desired vertical resolution in pixels
 * @param {number} width - Desired horizontal resolution in pixels
 * @returns {Promise<LocalVideoTrack>}
 */
function createScreenTrack(height, width) {
  if (typeof navigator === 'undefined'
    || !navigator.mediaDevices
    || !navigator.mediaDevices.getDisplayMedia) {
    return Promise.reject(new Error('getDisplayMedia is not supported'));
  }
  return navigator.mediaDevices.getDisplayMedia({
    video: {
      height: height,
      width: width
    }
  }).then(function(stream) {
    return new Video.LocalVideoTrack(stream.getVideoTracks()[0]);
  });
}

exports.createScreenTrack = createScreenTrack;
```

Publishing, stopping, and the remote side, `examples/screenshare/src/index.js`. `roomLocal` shares; `roomRemote` is a second participant in the same page that only views:

```js
'use strict';

const Prism = require('prismjs');
const Video = require('twilio-video');
const getSnippet = require('../../util/getsnippet');
const getRoomCredentials = require('../../util/getroomcredentials');
const helpers = require('./helpers');
const createScreenTrack = helpers.createScreenTrack;
const captureScreen = document.querySelector('button#capturescreen');
const screenPreview = document.querySelector('video#screenpreview');
const stopScreenCapture = document.querySelector('button#stopscreencapture');
const remoteScreenPreview = document.querySelector('video.remote-screenpreview');

(async function() {
  // Load the code snippet.
  const snippet = await getSnippet('./helpers.js');
  const pre = document.querySelector('pre.language-javascript');
  pre.innerHTML = Prism.highlight(snippet, Prism.languages.javascript);

  const logger = Video.Logger.getLogger('twilio-video');
  logger.setLevel('silent');

  // Connect Local Participant (screen-sharer) to a room
  const localCreds = await getRoomCredentials();
  const roomLocal = await Video.connect(localCreds.token, {
    tracks: []
  });

  // Connect Remote Participant (screen-viewer) to the room
  const remoteCreds = await getRoomCredentials();
  const roomRemote = await Video.connect(remoteCreds.token, {
    name: roomLocal.name,
    tracks: []
  });

  // Hide the "Stop Capture Screen" button.
  stopScreenCapture.style.display = 'none';

  // The LocalVideoTrack for your screen.
  let screenTrack;

  captureScreen.onclick = async function() {
    try {
      // Create and preview your local screen.
      screenTrack = await createScreenTrack(720, 1280);
      screenTrack.attach(screenPreview);

      // Publish screen track to room
      await roomLocal.localParticipant.publishTrack(screenTrack);

      // When screen sharing is stopped, unpublish the screen track.
      screenTrack.on('stopped', () => {
        if (roomLocal) {
          roomLocal.localParticipant.unpublishTrack(screenTrack);
        }
        toggleButtons();
      });

      // Show the "Stop Capture Screen" button.
      toggleButtons();
    } catch (e) {
      alert(e.message);
    }
  };

  // Stop capturing your screen.
  const stopScreenSharing = () => screenTrack.stop();

  stopScreenCapture.onclick = stopScreenSharing;

  // Remote Participant handles screen share track
  if(roomRemote) {
    roomRemote.on('trackPublished', publication => {
      onTrackPublished('publish', publication, remoteScreenPreview);
    });

    roomRemote.on('trackUnpublished', publication => {
      onTrackPublished('unpublish', publication, remoteScreenPreview);
    });
  }

  // Disconnect from the Room on page unload.
  window.onbeforeunload = function() {
    if (roomLocal) {
      roomLocal.disconnect();
      roomLocal = null;
    }
    if (roomRemote) {
      roomRemote.disconnect();
      roomRemote = null;
    }
  };
}());

function toggleButtons() {
  captureScreen.style.display = captureScreen.style.display === 'none' ? '' : 'none';
  stopScreenCapture.style.display = stopScreenCapture.style.display === 'none' ? '' : 'none';
}

function onTrackPublished(publishType, publication, view) {
  if (publishType === 'publish') {
    if (publication.track) {
      publication.track.attach(view);
    }

    publication.on('subscribed', track => {
      track.attach(view);
    });
  } else if (publishType === 'unpublish') {
    if (publication.track) {
      publication.track.detach(view);
      view.srcObject = null;
    }

    publication.on('subscribed', track => {
      track.detach(view);
      view.srcObject = null;
    });
  }
}
```

## After (Vonage)

`helpers.js`. The SDK opens the browser's screen picker itself: the helper creates a Publisher with `videoSource: 'screen'` instead of calling `getDisplayMedia`. The SDK checks support and rejects with `OT_SCREEN_SHARING_NOT_SUPPORTED` where the browser can't share:

```js
'use strict';

const OT = require('@vonage/client-sdk-video');

/**
 * Create a Publisher for your screen. You can then publish it
 * to the Session.
 * @param {number} height - Maximum vertical resolution in pixels
 * @param {number} width - Maximum horizontal resolution in pixels
 * @returns {Promise<OT.Publisher>}
 */
function createScreenPublisher(height, width) {
  return new Promise(function(resolve, reject) {
    const publisher = OT.initPublisher(undefined, {
      videoSource: 'screen',
      // Twilio shared video only. Leave audioSource out to let Chrome and Edge offer the
      // tab's audio in the picker; the microphone is never used for a screen Publisher.
      audioSource: null,
      // A cap that keeps the aspect ratio. `resolution` and `frameRate` are for cameras.
      maxResolution: { width: width, height: height },
      // Keeps text sharp when bandwidth drops, at the cost of frame rate.
      // Use 'motion' when sharing video playback.
      videoContentHint: 'detail',
      insertDefaultUI: false
    }, function(error) {
      if (error) {
        // OT_USER_MEDIA_ACCESS_DENIED when the user cancels the picker or the OS blocks
        // screen recording; OT_SCREEN_SHARING_NOT_SUPPORTED in mobile browsers.
        publisher.destroy();
        reject(error);
      } else {
        resolve(publisher);
      }
    });
  });
}

exports.createScreenPublisher = createScreenPublisher;
```

`index.js`. One Session per page, so the viewer moves to a second tab (see below). The screen is published as a stream of its own, and the viewer picks screen streams by `stream.videoType`:

```js
'use strict';

const Prism = require('prismjs');
const OT = require('@vonage/client-sdk-video');
const getSnippet = require('../../util/getsnippet');
const getRoomCredentials = require('../../util/getroomcredentials');
const helpers = require('./helpers');
const createScreenPublisher = helpers.createScreenPublisher;
const captureScreen = document.querySelector('button#capturescreen');
const screenPreview = document.querySelector('video#screenpreview');
const stopScreenCapture = document.querySelector('button#stopscreencapture');
const remoteScreenPreview = document.querySelector('video.remote-screenpreview');

(async function() {
  // Load the code snippet.
  const snippet = await getSnippet('./helpers.js');
  const pre = document.querySelector('pre.language-javascript');
  pre.innerHTML = Prism.highlight(snippet, Prism.languages.javascript);

  OT.setLogLevel(OT.NONE);

  // OT.initSession() returns the same Session for the same sessionId, so a page is one
  // participant. Open this page in a second tab with the same ?room= to see the remote side.
  const params = new URLSearchParams(window.location.search);
  const roomName = params.get('room') || `screenshare-${Math.random().toString(36).slice(2, 10)}`;
  params.set('room', roomName);
  window.history.replaceState(null, '', `?${params}`);

  const creds = await getRoomCredentials(roomName);
  const session = OT.initSession(creds.applicationId, creds.sessionId);

  // Remote participants' screens. Registered before connect, so a screen that is already
  // shared when this tab joins is shown too.
  session.on('streamCreated', ({ stream }) => {
    if (stream.videoType !== 'screen') {
      return; // Camera streams: recipe-subscribe.md
    }
    const subscriber = session.subscribe(stream, undefined, { insertDefaultUI: false }, error => {
      if (error) {
        console.warn('Could not subscribe to the screen:', error.message);
      }
    });
    subscriber.on('videoElementCreated', ({ element }) => {
      // The SDK's element plays the stream (and its audio, if any). Show it in place of the
      // page's <video>, with the same id and class so the page's CSS applies.
      element.id = remoteScreenPreview.id;
      element.className = remoteScreenPreview.className;
      remoteScreenPreview.style.display = 'none';
      remoteScreenPreview.after(element);
    });
  });

  session.on('streamDestroyed', ({ stream }) => {
    if (stream.videoType === 'screen') {
      // The SDK removes the Subscriber's element.
      remoteScreenPreview.style.display = '';
    }
  });

  await session.connect.promise(creds.token);

  // Hide the "Stop Capture Screen" button.
  stopScreenCapture.style.display = 'none';

  // Hide the "Capture Screen" button where the browser can't share its screen.
  OT.checkScreenSharingCapability(response => {
    if (!response.supported || response.extensionRegistered === false) {
      captureScreen.style.display = 'none';
    }
  });

  // The Publisher for your screen.
  let screenPublisher;

  captureScreen.onclick = async function() {
    // Ignore clicks while the screen picker is open.
    captureScreen.disabled = true;
    let publisher;
    try {
      // Create and preview your local screen. Keep this the first await in the click
      // handler: browsers only open the picker in response to a user gesture.
      publisher = await createScreenPublisher(720, 1280);
      screenPreview.srcObject = new MediaStream([publisher.getVideoSource().track]);

      // Publish the screen as a second stream. A camera Publisher keeps publishing.
      await session.publish.promise(publisher);
      screenPublisher = publisher;

      // Every way sharing ends destroys the Publisher: the Stop button, the browser's own
      // "Stop sharing" control (the SDK unpublishes for you), a moderator's forceUnpublish,
      // and leaving the session.
      screenPublisher.on('destroyed', () => {
        screenPreview.srcObject = null;
        toggleButtons();
      });

      // Show the "Stop Capture Screen" button.
      toggleButtons();
    } catch (e) {
      // Stop capturing if publishing failed, so the browser stops sharing too.
      if (publisher) {
        publisher.destroy();
      }
      screenPreview.srcObject = null;
      alert(e.message);
    }
    captureScreen.disabled = false;
  };

  // Stop capturing your screen. Also unpublishes it.
  const stopScreenSharing = () => screenPublisher.destroy();

  stopScreenCapture.onclick = stopScreenSharing;

  // Disconnect from the Session on page unload.
  window.addEventListener('beforeunload', () => {
    session.disconnect();
  });
}());

function toggleButtons() {
  captureScreen.style.display = captureScreen.style.display === 'none' ? '' : 'none';
  stopScreenCapture.style.display = stopScreenCapture.style.display === 'none' ? '' : 'none';
}
```

`onTrackPublished` is gone: the session's `streamCreated` / `streamDestroyed` handlers replace it.

The shared `examples/util/getroomcredentials.js` sends the room name to the token endpoint from `recipe-connect-disconnect.md` and returns its JSON. The room name comes first because every caller now passes one:

```js
/**
 * Get the Session credentials from the server.
 * @param {string} roomName - the room to join; the server maps it to a sessionId.
 * @param {string} [identity] identitiy to use, if not specified use random name.
 * @returns {Promise<{applicationId: string, sessionId: string, token: string, identity: string}>}
 */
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
| `getDisplayMedia({ video: { width, height } })` + `new LocalVideoTrack(track)` | `OT.initPublisher(target, { videoSource: 'screen', maxResolution: { width, height } })`. Not `videoSource: displayTrack` (see Pitfalls). |
| `getDisplayMedia({ audio: true })` for tab or system audio | Leave `audioSource` unset on the screen Publisher. Chrome and Edge show a "Share audio" option in the picker; other browsers share video only. `audioSource: null` for video only. |
| `if (!navigator.mediaDevices.getDisplayMedia)` | `OT.checkScreenSharingCapability(r => r.supported)`, or handle `OT_SCREEN_SHARING_NOT_SUPPORTED` from `initPublisher` |
| `localParticipant.publishTrack(screenTrack)` | `session.publish(screenPublisher)`. The camera Publisher keeps publishing; the participant now has two streams. |
| `localParticipant.publishTrack(screenTrack)` after `unpublishTrack(cameraTrack)` (swap camera for screen) | Usually not needed on the web: publish the screen next to the camera, or `cameraPublisher.publishVideo(false)` while sharing. If the app does unpublish the camera, publish a new camera Publisher in the screen Publisher's `destroyed` handler, so every stop path brings it back. |
| `screenTrack.stop()` / `unpublishTrack(screenTrack)` | `screenPublisher.destroy()` (or `session.unpublish(screenPublisher)`, which also destroys it). Both stop the capture. |
| `screenTrack.on('stopped')` (the user stopped sharing in the browser UI) | Nothing to unpublish: the SDK unpublishes and destroys the Publisher. Update the UI in Publisher `destroyed`. `mediaStopped` fires first, for this path only. |
| `screenTrack.attach(previewEl)` | `previewEl.srcObject = new MediaStream([screenPublisher.getVideoSource().track])`, or append the element from Publisher `videoElementCreated` |
| Remote: `trackPublished` / `trackSubscribed` for the screen track, told apart by `track.name` | `session.on('streamCreated')` with `stream.videoType === 'screen'`. `stream.name` is the Publisher's `name` option, if the app still wants a label. |
| Remote: `trackUnpublished` / `trackUnsubscribed`, `track.detach()` | `session.on('streamDestroyed')`. The SDK removes the Subscriber's element. `event.reason` is `'mediaStopped'` when the sharer stopped from the browser UI. |
| `trackDimensionsChanged` on the screen track (the shared window was resized) | Publisher or Subscriber `videoDimensionsChanged` |
| `contentHint` set on the `MediaStreamTrack` | Publisher `videoContentHint` option (`'text'`, `'detail'`, `'motion'`, `''`), or `setVideoContentHint()` while publishing |
| Simulcast for the screen track (`bandwidth-profile`, `codec-preferences`) | Publisher `scalableScreenshare: true` (off by default). Port it only if the user chose to in those Open decisions. |

## What behaves differently

- **A second stream, not a second track.** Twilio adds a video track to the local participant. Vonage publishes a second stream on the same connection, with `videoType: 'screen'`. Other participants get one more `streamCreated` for that connection, and the camera stream is unaffected.
- **The SDK runs the picker.** `OT.initPublisher` with `videoSource: 'screen'` calls `getDisplayMedia`. Its completion handler fires once the user picks a surface. Failures are `OT_*` errors, not browser `DOMException`s: `OT_USER_MEDIA_ACCESS_DENIED` when the user cancels or macOS blocks screen recording, and `OT_SCREEN_SHARING_NOT_SUPPORTED` in mobile browsers, Safari 12 and older, and on pages not served over HTTPS (localhost is fine in Chrome).
- **Stopping from the browser UI unpublishes for you.** When the user clicks the browser's "Stop sharing", the Publisher fires `mediaStopped`, the SDK unpublishes and destroys it, and other participants get `streamDestroyed` with reason `'mediaStopped'`. Twilio only fires `stopped` on the track and leaves unpublishing to the app.
- **The size is a cap.** `maxResolution` (at most 1920 per side; 1920x1920 when not set) bounds the captured size and keeps the shared surface's aspect ratio. The camera options `resolution` and `frameRate` don't apply. Twilio passes `width` / `height` to `getDisplayMedia` as constraints.
- **Screen defaults.** A screen Publisher is not mirrored, uses `fitMode: 'contain'` in the default UI, and its Subscribers don't fall back to audio-only on a poor network. The SDK applies these only for `videoSource: 'screen'`.
- **Tab audio is on by default in Chromium.** With `audioSource` unset, a screen Publisher asks for the shared tab's or system's audio, not the microphone. Twilio's example asked for video only, hence `audioSource: null`.
- **One Session per page.** The example joins the same room twice from one page, as some demos do. `OT.initSession` returns the existing Session for a `sessionId`, and session `streamCreated` never fires for your own streams, so the port runs one participant per tab. Real apps already have one participant per page; nothing changes for them.

## Pitfalls

- **Passing your own `getDisplayMedia` track as `videoSource`.** It publishes, but the stream's `videoType` is `'custom'`, so viewers can't tell it is a screen, and the screen defaults above don't apply. Use `videoSource: 'screen'`.
- **Opening the picker after another `await`.** Browsers open the screen picker only in response to a user gesture; Safari throws `InvalidAccessError` otherwise. Make `createScreenPublisher` the first `await` in the click handler, and don't fetch tokens or wait for permissions before it.
- **Leaving the capture running when publish fails.** The Publisher already holds the screen, and the browser's sharing indicator stays on. Destroy it in the failure path.
- **Handling only your own Stop button.** Sharing also ends from the browser's "Stop sharing" control, a moderator's `forceUnpublish`, and `sessionDisconnected`. Reset the UI (and bring back the camera, if the app swapped it out) in the Publisher's `destroyed` handler, which covers all of them.
- **Showing the screen in the camera tile.** Code from `recipe-subscribe.md` that keys media by `stream.connection.connectionId` replaces the sharer's camera with their screen. Check `stream.videoType` in `streamCreated`, and key tiles by `stream.streamId`.
- **Reusing the page's `<video>` for the remote screen.** Copying the Subscriber's stream into it with `srcObject` leaves the SDK's element (which plays any tab audio) out of the page. Put the SDK's element on the page, as above, and use `srcObject` copies only for extra, muted views.
- **Previewing the whole screen at full size.** Sharing the entire screen while its preview is visible captures the preview again (a hall of mirrors). Keep the preview small, as the example does, or don't render it.
- **Setting `resolution` on a screen Publisher.** It is meant for cameras. Use `maxResolution`.

## Check it works

These steps use the buttons and names of the `examples/screenshare` app in Twilio's [video-quickstart-js](https://github.com/twilio/video-quickstart-js). In your app, do the same checks with its own buttons and screens.

1. Open the page in tab A, then open the same URL, including `?room=`, in tab B (or another browser).
2. In A, click Capture Screen and pick a window. A's Local Screen shows it, the button changes to Stop Screen Capture, and B's Remote Screen shows the window.
3. In A, click Stop Screen Capture. The browser's sharing indicator turns off, A's preview clears, the buttons swap back, and B's Remote Screen shows the placeholder again.
4. Share again from A, then stop with the browser's own "Stop sharing" control. A and B react as in step 3.
5. In A, click Capture Screen and cancel the picker. A shows an alert, the buttons don't change, and B sees nothing.
6. Share from A, then open the URL in tab C. C shows A's screen.
7. Close A while sharing. B's Remote Screen shows the placeholder.
8. Open the page in a mobile browser. The Capture Screen button is hidden.
9. Re-run `detect.mjs`. No `screen-share` hit remains, and no `track-stopped`, `track-stop`, `publish-track`, or `attach` hit remains in the ported screen-share code.
