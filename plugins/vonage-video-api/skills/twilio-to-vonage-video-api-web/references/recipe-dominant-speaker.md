# Recipe: dominant-speaker

Mapping IDs: `dominant-speaker`
Depends on: `recipe-subscribe.md` (the `participants` map, the `streamCreated` / `streamDestroyed` handlers, `setActiveParticipant`), `recipe-publish-unpublish.md` (the local participant record)
Source: [twilio/video-quickstart-js](https://github.com/twilio/video-quickstart-js) at `a6bb119`: `quickstart/src/index.js`, `quickstart/src/joinroom.js`. The Vonage detection logic and its thresholds come from [Vonage/vonage-video-react-app](https://github.com/Vonage/vonage-video-react-app) at `3d5e00ad` (`develop`): `frontend/src/utils/ActiveSpeakerTracker/activeSpeakerTracker.ts`, `frontend/src/utils/movingAverageAudioLevelTracker.ts`.

`dominant-speaker` is a `decide` row whose default is to port it (`mapping.md`). Apply this recipe when the user answered "Port", or took the default, for it under Open decisions. Otherwise remove the Twilio code, leave `// MIGRATION-GAP(dominant-speaker)`, and show the local participant on the main stage.

Twilio's media server picks the dominant speaker and sends it to every client. Vonage has no such event. Each Subscriber reports its audio level, and the app picks the speaker. This recipe adds a small detector that does that, then connects it to the main stage the way `dominantSpeakerChanged` was.

## Detection

| ID | Scanner matches | Also find by reading |
|---|---|---|
| `dominant-speaker` | `dominantSpeaker: true` in connect options, `room.dominantSpeaker`, `{ dominantSpeaker } = room`, `.on('dominantSpeakerChanged')` | The UI the speaker drives (main stage, highlight, tile order). Pinning code that suppresses it (`isActiveParticipantPinned`). Fallbacks such as `dominantSpeaker \|\| localParticipant` (that line is also a `local-participant` hit). |

Nearby IDs ported elsewhere: `bandwidthProfile.video.dominantSpeakerPriority` is `bandwidth-profile`, a separate `decide` row; `participant-disconnected` is `recipe-event-handling.md`; `local-participant` is `recipe-publish-unpublish.md`.

## Before (Twilio)

Connect options, `quickstart/src/index.js`:

```js
const connectOptions = {
  bandwidthProfile: { /* ...dominantSpeakerPriority: `bandwidth-profile` row */ },
  dominantSpeaker: true,
  // ...
};
```

`quickstart/src/joinroom.js`. The main stage shows the dominant speaker, or the local participant when there is none, unless the user pinned someone:

```js
function setCurrentActiveParticipant(room) {
  const { dominantSpeaker, localParticipant } = room;
  setActiveParticipant(dominantSpeaker || localParticipant);
}

function setupParticipantContainer(participant, room) {
  // ...
  $container.on('click', () => {
    if (activeParticipant === participant && isActiveParticipantPinned) {
      setVideoPriority(participant, null);
      isActiveParticipantPinned = false;
      setCurrentActiveParticipant(room);
    } else {
      // ...pin the participant
    }
  });
}

function participantDisconnected(participant, room) {
  if (activeParticipant === participant && isActiveParticipantPinned) {
    isActiveParticipantPinned = false;
    setCurrentActiveParticipant(room);
  }
  $(`div#${participant.sid}`, $participants).remove();
}

async function joinRoom(token, connectOptions) {
  const room = await connect(token, connectOptions);
  // ...participants
  setCurrentActiveParticipant(room);

  room.on('dominantSpeakerChanged', () => {
    if (!isActiveParticipantPinned) {
      setCurrentActiveParticipant(room);
    }
  });
  // ...
}
```

## After (Vonage)

Remove `dominantSpeaker: true` from the connect options. There is nothing to turn on.

Add `quickstart/src/activespeaker.js`. It takes each remote participant's audio level and calls `onChange` when the loudest participant changes:

```js
'use strict';

// Values from the Vonage Video React app.
const MIN_LEVEL = 0.2;  // on the 0–1 scale from toLogLevel; quieter audio never takes over
const RELEASE_MS = 600; // how fast a level falls after the participant stops talking
const HOLD_MS = 500;    // how long a new speaker must stay the loudest before taking over
const CHECK_MS = 500;   // how often the speaker is recalculated

// The SDK's linear 0–1 level, mapped from -30 dB..0 dB onto 0..1.
function toLogLevel(audioLevel) {
  const level = Math.log(audioLevel) / Math.LN10 / 1.5 + 1;
  return Math.min(Math.max(level, 0), 1);
}

/**
 * Track the loudest remote participant.
 * @param onChange - called with the new speaker's key, or null when the speaker leaves
 */
function createActiveSpeakerDetector(onChange) {
  const levels = new Map(); // key -> { level, at }
  let speaker = null;
  let candidate = null; // { key, since }: the loudest participant, waiting out HOLD_MS
  let checkedAt = 0;

  // Levels rise at once and fall smoothly, so pauses between words don't drop a speaker.
  function levelAt(entry, now) {
    return entry ? entry.level * Math.exp(-(now - entry.at) / RELEASE_MS) : 0;
  }

  function check(now) {
    checkedAt = now;
    let loudest = null;
    let loudestLevel = MIN_LEVEL;
    levels.forEach((entry, key) => {
      const level = levelAt(entry, now);
      if (level > loudestLevel) {
        loudest = key;
        loudestLevel = level;
      }
    });

    // Nobody is loud enough, or the speaker is still the loudest: keep the speaker.
    if (loudest === null || loudest === speaker) {
      candidate = null;
      return;
    }
    if (!candidate || candidate.key !== loudest) {
      candidate = { key: loudest, since: now };
    }
    if (speaker !== null && now - candidate.since < HOLD_MS) {
      return;
    }
    candidate = null;
    speaker = loudest;
    onChange(speaker);
  }

  return {
    update(key, audioLevel) {
      const now = Date.now();
      const level = Math.max(toLogLevel(audioLevel), levelAt(levels.get(key), now));
      levels.set(key, { level, at: now });
      if (now - checkedAt >= CHECK_MS) {
        check(now);
      }
    },
    remove(key) {
      levels.delete(key);
      if (candidate && candidate.key === key) {
        candidate = null;
      }
      if (speaker !== key) {
        return;
      }
      speaker = null;
      check(Date.now());
      if (speaker === null) {
        onChange(null);
      }
    },
    reset() {
      levels.clear();
      speaker = null;
      candidate = null;
      checkedAt = 0;
    }
  };
}

module.exports = createActiveSpeakerDetector;
```

`quickstart/src/joinroom.js`. The Room no longer exists, so the speaker and the local participant become module variables:

```js
const createActiveSpeakerDetector = require('./activespeaker');

// The loudest remote participant, or null. Replaces room.dominantSpeaker.
let dominantSpeaker = null;

// Replaces room.localParticipant. joinRoom assigns it instead of declaring a const
// (recipe-publish-unpublish.md).
let localParticipant = null;

function setCurrentActiveParticipant() {
  const participant = dominantSpeaker || localParticipant;
  if (participant) {
    setActiveParticipant(participant);
  }
}
```

The click handler in `setupParticipantContainer` and `participantDisconnected` keep their logic and call `setCurrentActiveParticipant()` without `room`.

In `joinRoom`, create the detector after `OT.initSession()` and feed it from the session handlers of `recipe-subscribe.md`:

```js
  const session = OT.initSession(applicationId, sessionId);

  dominantSpeaker = null;
  const activeSpeaker = createActiveSpeakerDetector(connectionId => {
    dominantSpeaker = participants.get(connectionId) || null;
    if (!isActiveParticipantPinned) {
      setCurrentActiveParticipant();
    }
  });

  session.on('streamCreated', ({ stream }) => {
    // ...participantFor, session.subscribe, videoElementCreated, mediaStreamAvailable: recipe-subscribe.md

    // Camera and microphone streams only, so a shared tab playing audio doesn't take the main stage.
    if (stream.videoType !== 'screen') {
      subscriber.on('audioLevelUpdated', ({ audioLevel }) => {
        activeSpeaker.update(stream.connection.connectionId, audioLevel);
      });
    }
  });

  session.on('streamDestroyed', ({ stream }) => {
    // ...clear the main stage copy: recipe-subscribe.md
    if (stream.videoType !== 'screen') {
      activeSpeaker.remove(stream.connection.connectionId);
    }
  });

  // ...session.connect, then publish and assign localParticipant: recipe-publish-unpublish.md

  setCurrentActiveParticipant();
```

In the `sessionDisconnected` handler of `recipe-connect-disconnect.md`, before clearing the UI:

```js
    session.once('sessionDisconnected', event => {
      activeSpeaker.reset();
      dominantSpeaker = null;
      localParticipant = null;
      // ...
    });
```

General mapping for other apps:

| Twilio | Vonage |
|---|---|
| `connect(token, { dominantSpeaker: true })` | Nothing to enable. Listen to `audioLevelUpdated` on each Subscriber. |
| `room.dominantSpeaker` | The app's own variable, set from the detector's `onChange` |
| `room.on('dominantSpeakerChanged', participant => …)` | The detector's `onChange(key)`. Look the participant up by the key. |
| `dominantSpeakerChanged` with `null` (the speaker left) | `onChange(null)` after `remove(key)` in `streamDestroyed` |
| `participant` passed to the handler | The app's participant record for `stream.connection.connectionId` |
| `bandwidthProfile.video.dominantSpeakerPriority` | The `bandwidth-profile` row. Not part of this recipe. |

Frameworks: keep the detector outside render state (a module, a class field, a React ref) and put only the speaker's key in state. In React, an effect that registers `audioLevelUpdated` must remove it with `subscriber.off` in its cleanup.

## What behaves differently

- **Each client picks its own speaker.** Twilio decides on the server, so every participant sees the same speaker at the same time. Here each browser decides from the audio it receives, so two participants can disagree for up to about a second. Anything that must be the same for everyone, such as a recording layout, needs its own server-side or signaled decision. That is outside this recipe.
- **No room type or option.** Twilio offers the dominant speaker only in Group Rooms, with `dominantSpeaker: true`. Audio levels work in every Vonage session, routed or relayed.
- **Only streams you receive audio for.** A stream you have not subscribed to, or one subscribed with `subscribeToAudio: false`, gives no usable level, so that participant can never become the speaker. Apps that port `bandwidth-profile` by unsubscribing from off-screen participants must keep their audio.
- **Remote participants only.** As with Twilio, the local participant is never the speaker. Don't add the Publisher's `audioLevelUpdated` to the detector: your own microphone is always the loudest to you.
- **The speaker stays after silence.** As with Twilio, the last speaker keeps the main stage until someone else talks above `MIN_LEVEL`. It is cleared only when that participant's stream ends.
- **Event rate depends on the browser.** `audioLevelUpdated` fires up to 60 times per second. The detector works from elapsed time, not event counts, so a slower rate changes nothing but responsiveness.
- **Tuning is yours.** Twilio's thresholds are fixed and undocumented. Raise `MIN_LEVEL` for rooms with background noise; raise `HOLD_MS` if the stage switches too often. With the values above, a single loud noise in an otherwise silent room still takes the stage after about a second, because the release keeps its level above `MIN_LEVEL` for longer than `HOLD_MS`. The React app behaves the same way.

## Pitfalls

- **Updating the UI on every audio event.** `audioLevelUpdated` fires up to 60 times per second per Subscriber. Recalculate at most every `CHECK_MS`, and touch the DOM only when the speaker changes.
- **Thresholds on the raw level.** `audioLevel` is linear, and normal speech often stays under 0.1. A threshold on the raw value misses quiet speakers or reacts to noise. Use the log scale.
- **Switching on the first loud sample.** A cough or a laugh flips the main stage. The hold time stops a short noise from taking the stage from someone who is talking.
- **Keeping levels for streams that ended.** Without `remove()` in `streamDestroyed`, a participant who left stays the speaker and the main stage shows an empty video.
- **Ignoring the pin.** The quickstart lets the user pin a participant. Keep updating `dominantSpeaker` while pinned, and only skip `setCurrentActiveParticipant()`, so unpinning shows the current speaker at once.
- **Keying by `streamId` when the UI is per participant.** The main stage takes a participant record. Key by `stream.connection.connectionId`, as Twilio's participant was. Key by `streamId` only if the app shows one tile per stream.
- **Counting screen-share audio.** A shared tab playing a video is louder than anyone talking. Skip streams with `videoType === 'screen'`.
- **Not resetting on disconnect.** The quickstart calls `joinRoom()` again for the next call. A speaker left over from the last call points at a record that no longer exists.
- **`setActiveParticipant(null)`.** Twilio always had a local participant to fall back to. Here `onChange(null)` can arrive while connecting, before the local participant exists. Guard it, as `setCurrentActiveParticipant()` does above.

## Check it works

Use three browsers or profiles (A, B, C) in the same room, with headphones.

1. When all three have joined and nobody has spoken, each main stage shows its own local participant.
2. B talks. Within about half a second, the main stage in A and C switches to B. B's own stage stays on its local participant.
3. C talks over B for a few seconds. A and B switch to C within about a second; C's own stage stays on B. While C keeps talking, a short cough from B does not switch A back.
4. Everyone goes quiet. The main stage stays on the last speaker.
5. In A, click B's thumbnail to pin B, then have C talk. A stays on B. Click B again to unpin: A shows C at once.
6. Close the tab of whoever is on A's main stage. A falls back to its local participant, or to whoever is talking.
7. If screen sharing is ported, share a tab with audio from B while C talks. The main stage stays on C.
8. Leave and join again in A. The main stage starts on A's local participant.
9. Re-run `detect.mjs`. No `dominant-speaker` hits remain in the ported files.
