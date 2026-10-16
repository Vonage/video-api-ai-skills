# Twilio Video → Vonage Video concept, API, event, and gap mapping

Used by step 1 (scan and classify) and step 3 (port) in `SKILL.md`. Map every scanner hit with the tables below. Verified against the versions listed in `SKILL.md`; a Twilio API not listed here is unmapped (see the Rules in `SKILL.md`). When adding a row, verify it against both SDK references.

## Concepts

| Twilio Video | Vonage Video |
|---|---|
| Room, identified by a unique name and created on first connect | Session, identified by `sessionId` and created server-side with `createSession()`. The app must store the mapping from room name to `sessionId`. |
| Group room / Peer-to-peer room | `MediaMode.ROUTED` (default) / `MediaMode.RELAYED`, set at `createSession()` |
| Access Token + `VideoGrant` (Account SID, API key SID, API secret) | Client token from `generateClientToken(sessionId, { role, data, expireTime })`, signed with the Application ID and private key. Max TTL 24 h. |
| Participant, `identity`, `sid` | Connection, `connection.data` (string set in the token `data` option), `connectionId` |
| LocalParticipant | `session.connection` plus the app's Publisher |
| LocalAudioTrack + LocalVideoTrack | One Publisher. Audio and video travel in one Stream. |
| RemoteTrackPublication / RemoteTrack | Stream (`streamId`, `hasAudio`, `hasVideo`, `videoType`) and the Subscriber created from it |
| Automatic subscription | Explicit `session.subscribe(stream, ...)` in the `streamCreated` handler |
| `track.attach(el)` rendering | The SDK inserts a UI element into a target element, or with `insertDefaultUI: false` the app places the element from the `videoElementCreated` event |

## API

| Twilio (`twilio-video`) | Vonage (`@vonage/client-sdk-video`, global `OT`) |
|---|---|
| `require('twilio-video')` / `Twilio.Video` (CDN) | `require('@vonage/client-sdk-video')` / global `OT` from `https://video.standard.vonage.com/v2/js/opentok.min.js` |
| `isSupported` | `OT.checkSystemRequirements() === 1` |
| `Logger.getLogger('twilio-video').setLevel('debug')` | `OT.setLogLevel(OT.DEBUG)` |
| `connect(token, { name, audio, video })` | Server returns `{ applicationId, sessionId, token }`. Client: `OT.initSession(applicationId, sessionId)`, then `session.connect(token, cb)`, then `OT.initPublisher(...)` and `session.publish(publisher, cb)` |
| `createLocalTracks` / `createLocalAudioTrack` / `createLocalVideoTrack` used to join | `OT.initPublisher(target, { audioSource, videoSource, resolution, frameRate })` |
| `createLocalTracks` used only for a pre-join device preview | `navigator.mediaDevices.getUserMedia()` or `OT.getUserMedia()`. No session is needed. |
| Option `audio: { deviceId }` / `video: { deviceId }` | `audioSource: deviceId` / `videoSource: deviceId` (use `false` to disable a source) |
| Option `video: { width, height, frameRate }` | `resolution: '1280x720'` (one of `1920x1080`, `1280x960`, `1280x720`, `640x480`, `640x360`, `320x240`, `320x180`) and `frameRate` (one of `30`, `15`, `7`, `1`). Pick the nearest allowed value and note it in the report. |
| `new LocalVideoTrack(mediaStreamTrack)` | `videoSource: mediaStreamTrack` |
| Screen share via `getDisplayMedia` + `LocalVideoTrack` | `OT.initPublisher(target, { videoSource: 'screen' })` as a second publisher |
| `localParticipant.publishTrack(t)` / `unpublishTrack(t)` | `session.publish(publisher)` / `session.unpublish(publisher)`. To stop only the camera, use `publisher.publishVideo(false)` |
| `localTrack.enable()` / `disable()` | `publisher.publishAudio(bool)` / `publisher.publishVideo(bool)` |
| `localTrack.stop()` | `publisher.destroy()` (or `session.unpublish(publisher)`, which destroys it by default) |
| Local `track.mediaStreamTrack` | `publisher.getAudioSource()` (audio `MediaStreamTrack`) / `publisher.getVideoSource().track` |
| `room.participants` | Maintain a map from `connectionCreated` / `connectionDestroyed` |
| Remote `track.isEnabled` | `stream.hasAudio` / `stream.hasVideo` |
| `track.attach(el)` / `track.detach()` | `session.subscribe(stream, target, props)` / `session.unsubscribe(subscriber)` |
| `participant.identity` | `connection.data` (set via token `data`) or `stream.name` (set via publisher `name`) |
| `room.name` / `room.sid` | The app's room name / `session.sessionId` |
| `room.disconnect()` | `session.disconnect()` |

## Events

| Twilio | Vonage |
|---|---|
| `room.on('participantConnected')` | `session.on('connectionCreated')`. It also fires for existing connections and for your own connection on connect, so skip `event.connection.connectionId === session.connection.connectionId`. |
| `room.on('participantDisconnected')` | `session.on('connectionDestroyed')` |
| `trackPublished` / `trackSubscribed` / publication `subscribed` | `session.on('streamCreated')`, then `session.subscribe(event.stream, ...)` |
| `trackUnpublished` / `trackUnsubscribed` / publication `unsubscribed` | `session.on('streamDestroyed')` |
| Remote `trackEnabled` / `trackDisabled` | `session.on('streamPropertyChanged')` with `changedProperty` `hasAudio` or `hasVideo` |
| `trackStarted` / track `started` | Publisher or Subscriber `videoElementCreated` (or `mediaStreamAvailable`) |
| `trackDimensionsChanged` | Publisher or Subscriber `videoDimensionsChanged` |
| `room.on('reconnecting')` / `room.on('reconnected')` | `session.on('sessionReconnecting')` / `session.on('sessionReconnected')` |
| `room.on('disconnected', (room, error))` | `session.on('sessionDisconnected', e)`. Treat `e.reason === 'clientDisconnected'` as a normal leave. Other reasons are `networkDisconnected`, `forceDisconnected`, `mediaIdle`, `serverRotation`. |

Rendering pattern for apps that own their `<video>` elements (the usual Twilio `attach` style):

```js
const subscriber = session.subscribe(event.stream, undefined, { insertDefaultUI: false });
subscriber.on('videoElementCreated', ({ element }) => container.appendChild(element));
```

With `insertDefaultUI: false`, do not pass a target element. To show the same video in a second element (for example a main stage), set `secondVideo.srcObject = element.srcObject` and keep the second element `muted`.

## Gaps (flag only, never port)

| ID | Twilio feature | Scanner trigger | Nearest Vonage concept, for the user's decision |
|---|---|---|---|
| G1 | Dominant Speaker | `dominantSpeaker*` | Subscriber `audioLevelUpdated`. The app computes the active speaker. |
| G2 | Network Quality API | `networkQuality*` | Subscriber `qualityScoreChanged`, `networkConditionChanged`, `getStats()`, and a pre-call network test |
| G3 | DataTrack | `LocalDataTrack`, `dataTrack.send`, `on('message')` | `session.signal()` and the `signal` event. Messages go through the server, are size-limited, and are not a media track. |
| G4 | Bandwidth Profile, track priority, switch-off, render hints | `bandwidthProfile`, `setPriority`, `switchOff`, `renderHint`, `contentPreferencesMode`, `clientTrackSwitchOffControl` | Subscriber `subscribeToVideo(false)`, `setPreferredResolution`, `setPreferredFrameRate`, `restrictFrameRate`; publisher `scalableVideo`, `setMaxVideoBitrate`, `setVideoBitratePreset` |
| G5 | Codec preferences and simulcast settings | `preferredVideoCodecs`, `preferredAudioCodecs` | Publisher `preferredVideoCodecs` (`vp8`, `vp9`, `h264`) and `scalableVideo`. There is no audio codec preference. |
| G6 | Video processors | `addProcessor`, `VideoProcessor` | Publisher `applyVideoFilter` (blur or background replacement) or `setVideoMediaProcessorConnector` |
| G7 | Participant-level reconnection | `participantReconnecting`, `localParticipant.on('reconnecting')` | Subscriber `disconnected` / `connected`; session `sessionReconnecting` covers the local client only |
| G8 | Stats | `getStats(` | `publisher.getStats()`, `getRtcStatsReport()`, `subscriber.getStats()`. The shape is different. |
| G9 | Twilio REST: Rooms, Recordings, Recording Rules, Compositions, status callbacks | `.video.v1.*`, `recordingRules`, `compositions`, `statusCallback` | Archiving, Experience Composer, Live Streaming, and application callbacks (server-side work) |
| G10 | Bitrate caps in connect options | `maxAudioBitrate`, `maxVideoBitrate` | Publisher `audioBitrate`, `setMaxVideoBitrate` |
| G11 | Noise cancellation | `noiseCancellation*` | Publisher `audioFilter: { type: 'advancedNoiseSuppression' }` |
| G12 | Twilio SDK internals | `._signaling` | None. Remove the test-only code. |
| G13 | Twilio error codes | `TwilioError`, numeric `5xxxx` codes | Vonage errors have different names and codes. Rewrite error handling against the Vonage reference. |
