# Recipe: subscribe

Mapping IDs: `track-subscribed`, `track-unsubscribed`, `attach`, `participant-tracks`, `publication`, `track-kind`, `track-started`
Depends on: `recipe-connect-disconnect.md` (handlers registered before `session.connect()`)
Worked example: [twilio/video-quickstart-js](https://github.com/twilio/video-quickstart-js) at `a6bb119`: `quickstart/src/joinroom.js`. Match the app's own code by the IDs in Detection, not by these file names.

This recipe subscribes to other participants' streams and renders them. It also defines the participant record, `setupParticipantContainer`, and `setMediaStream`, which `recipe-publish-unpublish.md` reuses for the self-view. Together with those two recipes, it gives a call you can test in two browsers.

Participant join and leave (`participant-connected`, `participant-disconnected`, `participants`) belong to `recipe-event-handling.md`. Below, a participant's record and container are created the first time one of its streams arrives, which is enough for a working call. When `recipe-event-handling.md` is applied, `connectionCreated` and `connectionDestroyed` create and remove the same records.

## Detection

| ID | Scanner matches | Also find by reading |
|---|---|---|
| `track-subscribed` | `.on('trackSubscribed' \| 'trackPublished' \| 'subscribed' \| 'trackSubscriptionFailed')` not on the local participant, `automaticSubscription` | Loops over tracks that already exist when a participant is found (`participant.tracks.forEach(...)`): Vonage delivers those as `streamCreated` events too. |
| `track-unsubscribed` | `.on('trackUnsubscribed' \| 'trackUnpublished' \| 'unsubscribed')`, except on the local participant (`local-track-published`) | The detach and cleanup code the handler calls. |
| `attach` | `.attach(`, `.detach(` | The `<audio>` / `<video>` elements the tracks are attached to, usually in an HTML template, and `el.srcObject = null` after detaching. |
| `participant-tracks` | `.tracks`, `.audioTracks`, `.videoTracks` (not as an option key) | `Array.from(participant.videoTracks.values())[0]` to get "the" video track, used for a main stage or thumbnail. |
| `publication` | `publication.track`, `.isSubscribed`, `.trackSid`, `{ track } = …` | Code that checks whether a publication is already subscribed before attaching. |
| `track-kind` | `track.kind`, `publication.kind` | Selectors and branches built from the kind (`` `div#${sid} > ${track.kind}` ``). |
| `track-started` | `.on('trackStarted' \| 'started')` | Code that waits for the first frame before showing a video. |

Nearby IDs ported elsewhere: `participant-connected`, `participant-disconnected`, `participants` are `recipe-event-handling.md`; `identity` and `participant-sid` are `direct`; `track-enabled-event` (remote mute) is `recipe-mute-unmute.md`; `bandwidth-profile` (`setPriority`, often used to pin a participant) is a `decide` row; `dominant-speaker` is a `decide` row ported with `recipe-dominant-speaker.md`.

## Before (Twilio)

`quickstart/src/joinroom.js`. Each participant gets a container with an `<audio>` and a `<video>`; each track is attached to the element of its kind, and the active participant's video is also attached to the main stage:

```js
function setupParticipantContainer(participant, room) {
  const { identity, sid } = participant;
  const $container = $(`<div class="participant" data-identity="${identity}" id="${sid}">
    <audio autoplay ${participant === room.localParticipant ? 'muted' : ''} style="opacity: 0"></audio>
    <video autoplay muted playsinline style="opacity: 0"></video>
  </div>`);
  // ...click handler that pins the participant to the main stage
  $participants.append($container);
}

function attachTrack(track, participant) {
  const $media = $(`div#${participant.sid} > ${track.kind}`, $participants);
  $media.css('opacity', '');
  track.attach($media.get(0));
  if (track.kind === 'video' && participant === activeParticipant) {
    track.attach($activeVideo.get(0));
    $activeVideo.css('opacity', '');
  }
}

function detachTrack(track, participant) {
  const $media = $(`div#${participant.sid} > ${track.kind}`, $participants);
  const mediaEl = $media.get(0);
  $media.css('opacity', '0');
  track.detach(mediaEl);
  mediaEl.srcObject = null;
  if (track.kind === 'video' && participant === activeParticipant) {
    const activeVideoEl = $activeVideo.get(0);
    track.detach(activeVideoEl);
    activeVideoEl.srcObject = null;
    $activeVideo.css('opacity', '0');
  }
}

function participantConnected(participant, room) {
  setupParticipantContainer(participant, room);
  participant.tracks.forEach(publication => {
    trackPublished(publication, participant);
  });
  participant.on('trackPublished', publication => {
    trackPublished(publication, participant);
  });
}

function trackPublished(publication, participant) {
  if (publication.track) {
    attachTrack(publication.track, participant);
  }
  publication.on('subscribed', track => {
    attachTrack(track, participant);
  });
  publication.on('unsubscribed', track => {
    detachTrack(track, participant);
  });
}

function setActiveParticipant(participant) {
  if (activeParticipant) {
    const { track: activeTrack } = Array.from(activeParticipant.videoTracks.values())[0] || {};
    if (activeTrack) {
      activeTrack.detach($activeVideo.get(0));
      $activeVideo.css('opacity', '0');
    }
  }
  activeParticipant = participant;
  const { track } = Array.from(participant.videoTracks.values())[0] || {};
  if (track) {
    track.attach($activeVideo.get(0));
    $activeVideo.css('opacity', '');
  }
  // ...
}
```

## After (Vonage)

One participant record per connection. The SDK creates one element per stream that plays both audio and video, so the container starts empty and the main stage shows the same `MediaStream` in its own (muted) element:

```js
// Remote participants by connectionId. The local participant is created in joinRoom
// (recipe-publish-unpublish.md).
const participants = new Map();

function participantFor(connection) {
  if (!participants.has(connection.connectionId)) {
    const participant = {
      sid: `p-${connection.connectionId}`,
      identity: connection.data,
      mediaStream: null
    };
    participants.set(connection.connectionId, participant);
    setupParticipantContainer(participant);
  }
  return participants.get(connection.connectionId);
}

function setupParticipantContainer(participant) {
  const { identity, sid } = participant;
  const $container = $(`<div class="participant" id="${sid}"></div>`).attr('data-identity', identity);
  // ...click handler that pins the participant to the main stage
  $participants.append($container);
}

// Show a participant's media on the main stage when it is the active participant.
function setMediaStream(participant, mediaStream) {
  participant.mediaStream = mediaStream;
  if (participant === activeParticipant) {
    $activeVideo.get(0).srcObject = mediaStream;
    $activeVideo.css('opacity', mediaStream ? '' : '0');
  }
}

function setActiveParticipant(participant) {
  activeParticipant = participant;
  $activeVideo.get(0).srcObject = participant.mediaStream;
  $activeVideo.css('opacity', participant.mediaStream ? '' : '0');
  // ...
}
```

Subscribe in the session handlers. They go in `sessionHandlers` in `joinRoom` (`recipe-connect-disconnect.md`), which adds them right after `OT.initSession()`, before `session.connect()`, and removes them when the call ends:

```js
const sessionHandlers = {
  streamCreated: ({ stream }) => {
    const participant = participantFor(stream.connection);
    // Keep subscribe synchronous: its promise form resolves only once subscribing completes,
    // which can be after videoElementCreated has fired.
    const subscriber = session.subscribe(stream, undefined, { insertDefaultUI: false }, error => {
      if (error) {
        console.warn(`Could not subscribe to ${participant.identity}:`, error.message);
      }
    });
    subscriber.on('videoElementCreated', ({ element }) => {
      $(`div#${participant.sid}`, $participants).append(element);
    });
    subscriber.on('mediaStreamAvailable', ({ mediaStream }) => {
      setMediaStream(participant, mediaStream);
    });
  },

  streamDestroyed: ({ stream }) => {
    // The SDK destroys the Subscriber and removes its element. Clear the main stage copy.
    const participant = participants.get(stream.connection.connectionId);
    if (participant) {
      setMediaStream(participant, null);
    }
  }
};
```

When the call ends, clear the records with the containers: add `participants.clear();` next to `$participants.empty();` in the `sessionDisconnected` handler (`recipe-connect-disconnect.md`) and in the failed-publish path (`recipe-publish-unpublish.md`). Otherwise, after leaving and rejoining the same room, a participant who stayed keeps their `connectionId`, `participantFor` returns the old record without creating a container, and their video has nowhere to go.

`trackPublished`, `attachTrack`, and `detachTrack` are deleted: `streamCreated` replaces the first, `videoElementCreated` the second, and the SDK's own cleanup the third. `participantConnected` keeps only its container setup, which `participantFor` now does.

General mapping for other apps:

| Twilio | Vonage |
|---|---|
| `participant.on('trackSubscribed', track => …)` / `publication.on('subscribed')` | `session.on('streamCreated', ({ stream }) => session.subscribe(stream, …))` |
| `participant.tracks.forEach(...)` for tracks already published | Nothing: `streamCreated` also fires for streams already in the session |
| `trackUnsubscribed` / `trackUnpublished` / `publication.on('unsubscribed')` | `session.on('streamDestroyed')` |
| `trackSubscriptionFailed` | The error passed to the `session.subscribe` callback |
| `automaticSubscription: false` and subscribing later | Don't call `session.subscribe` until needed; keep the `stream` from `streamCreated` |
| `track.attach(el)` | `session.subscribe(stream, el)` with the default UI, or `videoElementCreated` with `insertDefaultUI: false` (the rendering pattern in `mapping.md`) |
| `track.detach(el)` and `el.srcObject = null` | Nothing for the SDK element. For an extra element, set `srcObject = null` yourself. To stop receiving while the stream continues, `session.unsubscribe(subscriber)`. |
| `track.kind === 'audio'` / `'video'` | `stream.hasAudio` / `stream.hasVideo`; a screen share is a separate stream with `stream.videoType === 'screen'` |
| `publication.track`, `publication.isSubscribed` | `session.getSubscribersForStream(stream)` (empty when not subscribed) |
| `participant.videoTracks` / `audioTracks` | The app's map of streams or subscribers per `stream.connection.connectionId` |
| `track.on('started')` | Subscriber `videoElementCreated`, or `mediaStreamAvailable` |

## What behaves differently

- **No automatic subscription.** Twilio subscribes to every track by default. Vonage only receives a stream after `session.subscribe()`. Forgetting it gives a call where everyone is connected and nobody is seen or heard.
- **Streams, not tracks.** A Twilio participant publishes separate audio and video tracks, and handlers fire once per track. A Vonage Publisher sends one stream with both, and `streamCreated` fires once per stream. Handlers that branch on `track.kind` are restructured around the stream.
- **One element plays audio and video.** The Subscriber's `<video>` carries the audio. It must stay in the DOM and must not be muted. Extra copies of the stream (the main stage) must be muted, or the audio plays twice.
- **The SDK owns the element's lifetime.** It creates the element and removes it from wherever the app put it when the Subscriber is destroyed (stream ended, `unsubscribe`, or session disconnected). Twilio leaves the element alone on `detach()`.
- **Element and stream arrive separately.** `videoElementCreated` fires when the element is created; its `srcObject` may not be set yet. Use `mediaStreamAvailable` for the `MediaStream`.
- **Remote mute is not unpublish.** A Twilio participant turning off their camera may unpublish the track (`trackUnpublished`). A Vonage participant calls `publishVideo(false)`, and the stream stays: you get `streamPropertyChanged` (`changedProperty: 'hasVideo'`) and the Subscriber's `videoDisabled`. Hide the video in those handlers (`recipe-mute-unmute.md`).
- **Your own stream never arrives here.** Session `streamCreated` is only for other clients' streams.
- **Several streams per participant.** A participant who shares their screen has two streams on one connection. Keying media by connection, as above, shows whichever arrived last; key by `stream.streamId` once screen sharing is ported (`recipe-screen-share.md`).

## Pitfalls

- **Registering `streamCreated` after connect.** Streams already in the room can be missed. Register it right after `OT.initSession()`.
- **Registering `streamCreated` again on every join.** `OT.initSession()` returns the same Session for a room, with the last call's handlers still attached, so a second `session.on('streamCreated', …)` subscribes to every stream twice. Use `sessionHandlers`, which `recipe-connect-disconnect.md` removes when the call ends.
- **Keeping participant records across calls.** Clear `participants` with `$participants.empty()`, or a participant who stayed in the room gets no tile after you rejoin.
- **Reusing the app's muted `<video>`.** Copying the Subscriber's stream into the old `<video autoplay muted>` element plays no audio, and the SDK's own element is never shown. Append the SDK's element, and use `srcObject` copies only for extra, muted views.
- **Passing a target with `insertDefaultUI: false`.** Pass `undefined` as the target and place the element in `videoElementCreated`.
- **Raw IDs in selectors.** A `connectionId` can start with a digit, which breaks `div#${id}`. Prefix it (`p-${connectionId}`).
- **Trusting `stream.name`.** It is set by the publishing client. Use `connection.data`, which the server put in the token, for identity; use `stream.name` only as a label.
- **Interpolating identity into HTML.** Writing `data-identity="${identity}"` into a template string, as the example does, lets a name with quotes or markup break the page. Set it as an attribute instead (`.attr()` above, `setAttribute`, or a JSX prop).
- **Blocked audio.** If the browser blocks autoplay with sound, the Subscriber fires `audioBlocked`. With `insertDefaultUI: false` there is no built-in unblock button: show one that calls `OT.unblockAudio()`. Joining from a button click usually avoids this.
- **Destroying Subscribers yourself on `streamDestroyed`.** The SDK already does. Only call `event.preventDefault()` and clean up by hand if the app must keep the last frame or run an exit animation.

## Check it works

These steps use the buttons and names of the `quickstart` app in Twilio's [video-quickstart-js](https://github.com/twilio/video-quickstart-js). In your app, do the same checks with its own buttons and screens.

1. Open the app in two browsers (or a normal and a private window) and join the same room. Each sees the other's video in a thumbnail and hears their audio. Use headphones or mute one side to avoid feedback.
2. Join a room where someone is already publishing. Their video appears without them doing anything (existing streams arrive as `streamCreated`).
3. Click the other participant's thumbnail. Their video shows on the main stage, and their audio does not play twice.
4. Join from a third browser, then close it. Its video disappears from the other two, and if it was on the main stage, the main stage clears. (Its empty container stays until `recipe-event-handling.md` handles `connectionDestroyed`.)
5. In the first browser, leave and join the same room again while the second stays. The second browser's video appears once, in one thumbnail, and its audio plays once. Repeat: still one each time.
6. Neither browser logs a warning from the `subscribe` callback.
7. Re-run `detect.mjs`. No `track-subscribed`, `track-unsubscribed`, `attach`, `participant-tracks`, `publication`, `track-kind`, or `track-started` hits remain in the ported files.
