# Twilio Video → Vonage Video mapping

Used to classify every scanner hit (Analyze) and to port it (Apply). Verified against the versions listed in `SKILL.md`. When adding a row, verify it against both SDK references.

Every row has:

- **ID**: a short name. The plan, the report, recipes, `MIGRATION-GAP(<id>)` comments and the evals all refer to the row by it. Never rename or reuse an ID.
- **Status**: what to do with a call site that matches the row.

| Status | Meaning | In the plan |
|---|---|---|
| `direct` | Straight swap to the Vonage call in the row | A row under Files to change |
| `recipe` | Vonage has an equivalent, but the code shape or behavior differs | A row under Files to change, ported with `recipe-<name>.md` |
| `decide` | Vonage has a nearby concept with different semantics | A row under Files to change and an entry under Open decisions. Not ported unless the user picks the Vonage option |
| `none` | No Vonage equivalent | A row under Files to change: remove the call and leave a `MIGRATION-GAP(<id>)` comment |

A Twilio API that matches no row is unmapped (see Rules in `SKILL.md`).

## Concepts

Background for reading the tables below. Not matched against scanner hits.

| Twilio Video | Vonage Video |
|---|---|
| Room, identified by a unique name and created on first connect | Session, identified by `sessionId` and created server-side with `createSession()`. The app must store the mapping from room name to `sessionId`. |
| Group room / Peer-to-peer room | `MediaMode.ROUTED` (default) / `MediaMode.RELAYED`, set at `createSession()` |
| Access Token + `VideoGrant` (Account SID, API key SID, API secret) | Client token from `generateClientToken(sessionId, { role, data, expireTime })`, signed with the Application ID and private key. Max TTL 24 h. |
| Participant, `identity`, `sid` | Connection, `connection.data` (string set in the token `data` option), `connectionId` |
| LocalParticipant | The app's Publisher (`OT.initPublisher`) for media: tracks, publish, unpublish, mute. `session.connection` only for `identity` / `sid`. |
| LocalAudioTrack + LocalVideoTrack | One Publisher. Audio and video travel in one Stream. |
| RemoteTrackPublication / RemoteTrack | Stream (`streamId`, `hasAudio`, `hasVideo`, `videoType`) and the Subscriber created from it |
| Automatic subscription | Explicit `session.subscribe(stream, ...)` in the `streamCreated` handler |
| `track.attach(el)` rendering | The SDK inserts a UI element into a target element, or with `insertDefaultUI: false` the app places the element from the `videoElementCreated` event |

## API

| ID | Twilio (`twilio-video`) | Vonage (`@vonage/client-sdk-video`, global `OT`) | Status | Recipe |
|---|---|---|---|---|
| `import` | `"twilio-video"` in `package.json`, `require('twilio-video')` / `Twilio.Video` (CDN) | `"@vonage/client-sdk-video"` pinned, `require('@vonage/client-sdk-video')` / global `OT` from `https://video.standard.vonage.com/v2/js/opentok.min.js` | `direct` | |
| `is-supported` | `isSupported` | `OT.checkSystemRequirements() === 1` | `direct` | |
| `logger` | `Logger.getLogger('twilio-video').setLevel('debug')` | `OT.setLogLevel(OT.DEBUG)` | `direct` | |
| `connect` | `connect(token, { name, audio, video })` | Server returns `{ applicationId, sessionId, token }`. Client: `OT.initSession(applicationId, sessionId)`, then `session.connect(token, cb)`, then `OT.initPublisher(...)` and `session.publish(publisher, cb)` | `recipe` | `connect-disconnect` |
| `disconnect` | `room.disconnect()` | `session.disconnect()` | `recipe` | `connect-disconnect` |
| `room-state` | `room.state` (`'connected'`, `'reconnecting'`, `'disconnected'`) | No state property. Track it from `sessionConnected`, `sessionReconnecting`, `sessionReconnected`, `sessionDisconnected` | `recipe` | `connect-disconnect` |
| `local-participant` | `room.localParticipant` | The app's Publisher for tracks and publishing; `session.connection` for `identity` / `sid` (`connection.data` / `connectionId`) | `recipe` | `publish-unpublish` |
| `participant-sid` | `participant.sid` | `connection.connectionId` | `direct` | |
| `participant-tracks` | `participant.tracks` / `audioTracks` / `videoTracks` | Remote: the app's map of streams per connection, built from `streamCreated` / `streamDestroyed` (`stream.connection`). Local: the app's Publisher. | `recipe` | `subscribe` |
| `participant-state` | `participant.state` (`'connected'`, `'reconnecting'`, `'disconnected'`) | No state property. Remote: Subscriber `disconnected` / `connected`. Local: the session reconnection events. | `recipe` | `reconnection` |
| `publication` | `publication.track` / `isSubscribed` / `trackSid` | Remote: the Subscriber for the stream (`session.getSubscribersForStream(stream)`). Local: the Publisher. | `recipe` | `subscribe` |
| `track-kind` | `track.kind` / `publication.kind` (`'audio'`, `'video'`, `'data'`) | One Stream carries audio and video: `stream.hasAudio`, `stream.hasVideo`, `stream.videoType`. Data has no stream; see `data-track`. | `recipe` | `subscribe` |
| `track-name` | `track.name` / `publication.trackName` | `stream.name` (set with the publisher `name` option) | `direct` | |
| `video-dimensions` | `track.dimensions` | `publisher.videoWidth()` / `videoHeight()` (same on Subscriber) | `direct` | |
| `track-restart` | `localTrack.restart(constraints)` | `publisher.setVideoSource(deviceId)` / `publisher.setAudioSource(deviceId)` | `recipe` | `device-switching` |
| `local-tracks` | `createLocalTracks` / `createLocalAudioTrack` / `createLocalVideoTrack` used to join | `OT.initPublisher(target, { audioSource, videoSource, resolution, frameRate })` | `recipe` | `publish-unpublish` |
| `preview-tracks` | `createLocalTracks` used only for a pre-join device preview | `OT.initPublisher(target, { audioSource, videoSource })` without publishing, then `session.publish(publisher)` after connect, so the camera opens once. For a throwaway preview (for example a device picker), `OT.getUserMedia()` and stop its tracks when done. No session is needed. | `recipe` | `publish-unpublish` |
| `device-options` | Option `audio: { deviceId }` / `video: { deviceId }` | `audioSource: deviceId` / `videoSource: deviceId` (use `false` to disable a source) | `recipe` | `device-switching` |
| `capture-options` | Option `video: { width, height, frameRate }` | `resolution: '1280x720'` (one of `1920x1080`, `1280x960`, `1280x720`, `640x480`, `640x360`, `320x240`, `320x180`) and `frameRate` (one of `30`, `15`, `7`, `1`). Pick the nearest listed value and note it in the plan. If the client cannot capture it, the SDK uses the next largest supported setting. Both are ignored when `videoSource` is a `MediaStreamTrack`. | `direct` | |
| `track-from-media` | `new LocalVideoTrack(mediaStreamTrack)` | `videoSource: mediaStreamTrack` | `direct` | |
| `screen-share` | Screen share via `getDisplayMedia` + `LocalVideoTrack` | `OT.initPublisher(target, { videoSource: 'screen' })` as a second publisher | `recipe` | `screen-share` |
| `publish-track` | `localParticipant.publishTrack(t)` / `unpublishTrack(t)` | `session.publish(publisher)` / `session.unpublish(publisher)`. To stop only the camera, use `publisher.publishVideo(false)` | `recipe` | `publish-unpublish` |
| `track-enable` | `localTrack.enable()` / `disable()` | `publisher.publishAudio(bool)` / `publisher.publishVideo(bool)` | `recipe` | `mute-unmute` |
| `track-stop` | `localTrack.stop()` | Stopping one track while staying in the call: `publisher.publishVideo(false)` / `publisher.publishAudio(false)`. For a camera source, `publishVideo(false)` releases the camera and `publishVideo(true)` reopens it, which can fail; `publishAudio(false)` keeps the microphone open. Stopping all local media: `publisher.destroy()` (or `session.unpublish(publisher)`, which destroys it by default). | `recipe` | `mute-unmute` |
| `media-stream-track` | Local `track.mediaStreamTrack` | `publisher.getAudioSource()` (audio `MediaStreamTrack`) / `publisher.getVideoSource().track` | `direct` | |
| `participants` | `room.participants` | Maintain a map from `connectionCreated` / `connectionDestroyed` | `recipe` | `event-handling` |
| `remote-enabled` | Remote `track.isEnabled` | `stream.hasAudio` / `stream.hasVideo` | `direct` | |
| `attach` | `track.attach(el)` / `track.detach()` | Remote: `session.subscribe(stream, target, props)`. Local: the Publisher's element (`OT.initPublisher(target)` or its `videoElementCreated`). `detach()` only removes the element, so move or remove the element instead; call `session.unsubscribe(subscriber)` only where the app stops receiving the stream. See the rendering pattern below. | `recipe` | `subscribe` |
| `identity` | `participant.identity` | `connection.data`, set by the server in the token `data` option. `stream.name` (publisher `name` option) is set by the client, so use it only as a display label, never for permissions. | `direct` | |
| `room-name` | `room.name` / `room.sid` | The app's room name / `session.sessionId` | `direct` | |
| `token` | Server: `"twilio"` package, `AccessToken` + `VideoGrant` + `toJwt()`, `TWILIO_*` env vars. Client: the request to the token route. | `generateClientToken()` from `@vonage/video`, starting from `assets/token-endpoint.js`; `VONAGE_APPLICATION_ID`, `VONAGE_PRIVATE_KEY`. The client sends the room name and reads `{ applicationId, sessionId, token }`. | `recipe` | `token-server` |

## Events

| ID | Twilio | Vonage | Status | Recipe |
|---|---|---|---|---|
| `participant-connected` | `room.on('participantConnected')` | `session.on('connectionCreated')`. It also fires for existing connections and for your own connection on connect, so skip `event.connection.connectionId === session.connection.connectionId`. | `recipe` | `event-handling` |
| `participant-disconnected` | `room.on('participantDisconnected')` | `session.on('connectionDestroyed')` | `recipe` | `event-handling` |
| `track-subscribed` | `trackPublished` / `trackSubscribed` / publication `subscribed` / `trackSubscriptionFailed`; option `automaticSubscription` | `session.on('streamCreated')`, then `session.subscribe(event.stream, ...)`; failures arrive in the `subscribe` callback. Vonage never subscribes automatically. `streamCreated` fires once per stream (audio and video together), not once per track, so handlers that branch on `track.kind` must be restructured. | `recipe` | `subscribe` |
| `track-unsubscribed` | `trackUnpublished` / `trackUnsubscribed` on a remote participant or the room, publication `unsubscribed` | `session.on('streamDestroyed')` | `recipe` | `subscribe` |
| `track-enabled-event` | Remote `trackEnabled` / `trackDisabled` | `session.on('streamPropertyChanged')` with `changedProperty` `hasAudio` or `hasVideo` | `recipe` | `mute-unmute` |
| `track-started` | `trackStarted` / track `started` | Publisher or Subscriber `videoElementCreated` (or `mediaStreamAvailable`) | `recipe` | `subscribe` |
| `track-stopped` | `trackStopped` / track `stopped` (for example the user ends a screen share from the browser) | Publisher `mediaStopped` | `direct` | |
| `track-dimensions` | `trackDimensionsChanged` | Publisher or Subscriber `videoDimensionsChanged` | `direct` | |
| `local-track-published` | `localParticipant.on('trackPublished' \| 'trackUnpublished')` / `trackPublicationFailed` | The `session.publish(publisher, cb)` callback, or Publisher `streamCreated` / `streamDestroyed` | `recipe` | `publish-unpublish` |
| `room-reconnecting` | `room.on('reconnecting')` / `room.on('reconnected')` | `session.on('sessionReconnecting')` / `session.on('sessionReconnected')` | `recipe` | `connect-disconnect` |
| `room-disconnected` | `room.on('disconnected', (room, error))` | `session.on('sessionDisconnected', e)`. Treat `e.reason === 'clientDisconnected'` as a normal leave. Other reasons are `networkDisconnected`, `forceDisconnected`, `mediaIdle`, `serverRotation`. | `recipe` | `connect-disconnect` |

Rendering pattern for apps that own their `<video>` elements (the usual Twilio `attach` style):

```js
const subscriber = session.subscribe(event.stream, undefined, { insertDefaultUI: false });
subscriber.on('videoElementCreated', ({ element }) => container.appendChild(element));
```

With `insertDefaultUI: false`, do not pass a target element. To show the same video in a second element (for example a main stage), set `secondVideo.srcObject = element.srcObject` and keep the second element `muted`. For the local Publisher, set it again after anything that replaces its video track: a device switch, `publishVideo(true)`, and `applyVideoFilter` / `clearVideoFilter` (`recipe-device-switching.md`, "Rendering the old track").

## Twilio-only features

Features whose Vonage counterpart works differently enough that the user decides, or that have no counterpart. For `decide` rows the plan offers two options: port to the Vonage concept in the row (with its recipe, if the row names one), or don't port. The default is don't port, unless the row's Vonage column starts with **Default: port**: then the default is to port it.

| ID | Twilio feature | Scanner trigger | Vonage | Status | Recipe |
|---|---|---|---|---|---|
| `data-track` | DataTrack | `LocalDataTrack`, `dataTrack.send`, `on('message')` | `session.signal()` and the `signal` event. Messages go through the server, are size-limited, and are not a media track. | `recipe` | `data-messages` |
| `participant-reconnecting` | Participant-level reconnection | `participantReconnecting`, `localParticipant.on('reconnecting')` | Subscriber `disconnected` / `connected`; session `sessionReconnecting` covers the local client only | `recipe` | `reconnection` |
| `error-codes` | Twilio error codes | `TwilioError`, numeric `5xxxx` codes | Vonage errors have different names and codes. Rewrite error handling against the Vonage reference. | `recipe` | `event-handling` |
| `dominant-speaker` | Dominant Speaker | `dominantSpeaker*` | **Default: port** with the recipe, because users notice at once when the main stage stops following the speaker. Subscriber `audioLevelUpdated`. The app computes the active speaker on each client. | `decide` | `dominant-speaker` |
| `network-quality` | Network Quality API | `networkQuality*` | Remote: Subscriber `qualityScoreChanged`; the level is `event.qualityScore.audioQualityScore` / `videoQualityScore` (1–5, either may be missing). Local: Publisher `networkConditionChanged` only says the condition changed. Its `reason` is always the string `'networkConditionChanged'` and carries no level. On the event, call `publisher.getStats()` and read `stats.mediaLink.transport.networkCondition` from each entry (`unknown`, `critical`, `warning`, `fair`, `good`, `excellent`; take the worst entry, show no bars for `unknown`). `transportStats` is the deprecated copy of the same field. Also a pre-call network test. | `decide` | |
| `bandwidth-profile` | Bandwidth Profile, track priority, switch-off, render hints | `bandwidthProfile`, `setPriority`, `switchOff`, `renderHint`, `contentPreferencesMode`, `clientTrackSwitchOffControl` | Subscriber `subscribeToVideo(false)`, `setPreferredResolution`, `setPreferredFrameRate`, `restrictFrameRate`; publisher `scalableVideo`, `setMaxVideoBitrate`, `setVideoBitratePreset` | `decide` | |
| `codec-preferences` | Codec preferences and simulcast settings | `preferredVideoCodecs`, `preferredAudioCodecs` | Publisher `preferredVideoCodecs` (`vp8`, `vp9`, `h264`) and `scalableVideo`. There is no audio codec preference. | `decide` | |
| `video-processors` | Video processors | `addProcessor`, `VideoProcessor` | Publisher `applyVideoFilter` (`backgroundBlur`, `backgroundReplacement`) and `clearVideoFilter`, or `setVideoMediaProcessorConnector` (not both on one Publisher). **Browsers:** Vonage documents video filters for recent Chrome, Edge, Opera, Electron, Samsung Internet, Firefox and Safari 26+, and recommends Chrome. Background effects are not supported in Safari yet, whatever the docs list (with 2.36.0 on Safari 26, switching from one filter to another never settled). Offer filters in Chromium-based browsers only, never in Safari or any iOS browser (every iOS browser is WebKit). Do not rely on the support check alone to hide them there: exclude Safari by browser too. List Firefox as a separate choice under Risks if the user wants it. Check `OT.hasMediaProcessorSupport('video')` once and keep the result: in 2.36.0 each call logs a deprecation warning, so do not call it in render code (use `OT.hasMediaProcessorSupport.promise('video')` where the installed typings have it). **Self-view:** applying or clearing a filter replaces the Publisher's video track, like a device switch. A self-view built from a copied track keeps showing the unfiltered camera while other participants see the filter, so follow "Rendering the old track" in `recipe-device-switching.md`. **Changes:** wait for one `applyVideoFilter` / `clearVideoFilter` to settle before starting the next. | `decide` | |
| `stats` | Stats | `getStats(` | `publisher.getStats()`, `getRtcStatsReport()`, `subscriber.getStats()`. The shape is different. | `decide` | |
| `rest-api` | Twilio REST: Rooms, status callbacks, and other server calls | `require('twilio')(`, `new Twilio(`, `.video.v1.rooms`, `statusCallback` | Server-side work with the Vonage Video API Server SDK: `createSession()` where the app created Rooms (`recipe-token-server.md`, Variants), and callback URLs set on the Vonage application where it used `statusCallback`. Recording, Recording Rules and Compositions are the `recording` row. Experience Composer and Live Streaming are billed while they run, so each starts only from a control in the call UI through its own endpoint behind the app's auth (see Rules in `SKILL.md`). | `decide` | |
| `recording` | Recording: Recording Rules, Recordings, Compositions and Composition Hooks, `recordParticipantsOnConnect`, Room `isRecording` and `recordingStarted` / `recordingStopped` | `recordingRules`, `recordParticipantsOnConnect`, `.video.v1.recordings`, `compositions`, `.isRecording`, `on('recordingStarted')` | Vonage archiving, ported with the recipe. Archives are billed while they run. A Twilio app's Start/Stop Recording control (often recording rules from a menu item) stays the only trigger and calls server endpoints that run `startArchive(sessionId)` and `stopArchive(archiveId)`; every client shows the recording state from the session's `archiveStarted` / `archiveStopped` events, not from the button's own state. Use `archiveMode: ArchiveMode.ALWAYS` only when the Twilio app recorded every room without anyone asking (`recordParticipantsOnConnect: true`), and note under Risks that it records and bills every session. A Composition becomes a composed archive, which is playable as delivered, so the composition step is removed; an app that reads per-track Recordings uses an individual-stream archive. Archives need a routed session and a connected client, allow one running archive per session unless each has its own `multiArchiveTag`, stop by themselves 60 s after the last client leaves, and stop on session migration and server rotation (automatic archives restart; manual ones must be started again). The file is ready only when the archive status callback reports `available` or `uploaded`, not when stop returns, and stays in Vonage storage for 72 hours unless the account has a storage target: list the callback URL and the storage target as the user's steps. Rules by `kind` map to `hasAudio` / `hasVideo`; rules by publisher or track need `streamMode: manual` and are a decision of their own, otherwise list them under Risks. https://developer.vonage.com/en/video/guides/archiving/overview | `decide` | `recording` |
| `post-call-transcription` | A transcript made after the call from a Recording or Composition, with Twilio Conversational Intelligence (`intelligence.v2.transcripts`) or another speech-to-text service | `.intelligence.v2.transcripts`, `.intelligence.v2.services` | Vonage post-call transcription: an option on an archive, asked for when the archive starts (`hasTranscription: true`, `transcriptionProperties: { primaryLanguageCode, hasSummary }`), never afterwards. It needs an individual-stream archive with audio, so an app that also gives users a watchable recording runs two archives, each with its own `multiArchiveTag`. The transcript has its own status inside the archive and arrives on the archive status callback after the recording is ready; the result is a ZIP with one JSON document, with speakers as channels that the app maps to users through stream IDs it recorded during the call. One language per archive, at most 120 minutes, billed per minute on top of the archive. Depends on the `recording` decision. Not live captions: text during the call is `transcriptions`. https://developer.vonage.com/en/video/guides/transcription | `decide` | `post-call-transcription` |
| `bitrate-caps` | Bitrate caps in connect options | `maxAudioBitrate`, `maxVideoBitrate` | Publisher `audioBitrate`, `setMaxVideoBitrate` | `decide` | |
| `noise-cancellation` | Noise cancellation | `noiseCancellation*` | Publisher `audioFilter: { type: 'advancedNoiseSuppression' }` in `initPublisher`, and `applyAudioFilter` / `clearAudioFilter` for a toggle. Chromium-based browsers only (not Firefox, Safari or any iOS browser; sound effects are not supported in Safari yet): check `OT.hasMediaProcessorSupport('audio')` once, and hide the toggle where it is false. | `decide` | |
| `transcriptions` | Real-Time Transcriptions (`receiveTranscriptions` connect option, Room `transcription` event) | `receiveTranscriptions`, `on('transcription')` | Vonage Live Captions. Server: `enableCaptions(sessionId, token, { languageCode, maxDuration, partialCaptions })` returns a `captionsId`; `disableCaptions(captionsId)` stops it. The token is generated on the server for that session and never sent to the client. Captions are billed per audio stream for as long as they run, whether anyone reads them, so they start only from a captions button in the call controls. Twilio apps usually receive transcriptions from connect (`receiveTranscriptions: true`) and their captions button only shows or hides the overlay: turn that button into the trigger, or add one if the app has none. Never enable captions on join or from the token route. Turning captions on calls the app's captions endpoint, which enables them for the session if they are not running yet (an "already enabled" error means they are) and then shows them. Turning them off hides them, and the endpoint calls `disableCaptions` when no participant has them on (track who has them on by `connectionId`). Set `maxDuration` to the expected call length, not the 4 h default, so captions left on by someone who closed the tab stop by themselves. If enabling fails, show captions as unavailable on the button; joining never waits for it. Client: Publisher `publishCaptions(true)`, Subscriber `subscribeToCaptions(true)` and its `captionReceived` event (`{ streamId, caption, isFinal }`; no Twilio stable/unstable text). Routed sessions only. Captions stop on session migration and server rotation and must be enabled again. https://developer.vonage.com/en/video/guides/live-caption | `decide` | |
| `connect-region` | Signaling region (`region` connect option) | `region:` | `createSession({ location })` takes an IP address hint for where the session is hosted | `decide` | |
| `preflight` | Preflight test (`runPreflight(token, options)`, `PreflightTest` events and report) | `runPreflight`, `PreflightTest` | The network test library `@vonage/video-client-network-test` 5.x: `testConnectivity()` and `testQuality()`, run with its own routed test session and a publisher token, never the call's session. Or link users to the hosted pre-call test. Results have a different shape. | `decide` | |
| `ice-config` | Custom ICE servers or relay-only (`iceServers`, `iceTransportPolicy`, `rtcConfiguration` connect options) | `iceServers:`, `iceTransportPolicy:`, `rtcConfiguration:` | `OT.initSession(applicationId, sessionId, { iceConfig: { transportPolicy, includeServers, customServers } })`. `transportPolicy: 'relay'` forces TURN. `customServers` needs the configurable TURN add-on on the Vonage project. See the `vonage-video-api-enterprise-network` skill. | `decide` | |
| `rtc-peer-connection` | Custom `RTCPeerConnection` constructor passed in connect options (used to observe or instrument peer connections) | `RTCPeerConnection:` | None: the Vonage Video API Web SDK does not accept or expose peer connection objects. For diagnostics, use `getRtcStatsReport()` on publishers and subscribers and browser WebRTC tools; see the `vonage-video-api-diagnostics` skill. List the lost tooling under Risks. | `none` | |
| `sdk-internals` | Twilio SDK internals | `._signaling` | None. Remove the test-only code. | `none` | |

## Other Twilio references

| ID | Twilio | Vonage | Status | Recipe |
|---|---|---|---|---|
| `other-package` | Other Twilio packages (`@twilio/conversations`, `@twilio/video-room-monitor`, `@twilio-labs/plugin-rtc`, …) | Depends on the package, for example chat → `session.signal()`, room monitor → Vonage Video Inspector. Keep packages used for non-Video products. | `decide` | |
| `twilio-url` | Twilio URLs in code or HTML (docs, console, branding) | The matching developer.vonage.com page, or remove the link. Twilio names and logos around the link follow Apply step 11 in `SKILL.md`. | `direct` | |
