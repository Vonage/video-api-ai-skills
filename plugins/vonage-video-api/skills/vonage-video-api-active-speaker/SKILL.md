---
name: vonage-video-api-active-speaker
description: Covers active speaker detection in Vonage Video — deriving the current speaker from per-subscriber audio levels, smoothing and hold times that stop the layout flickering, and clearing speaker state when streams end or the session disconnects. Use when adding an active speaker layout, a speaker highlight, or speaker-first tile ordering to a Vonage Video application.
metadata:
  author: vonage
  version: "0.1.0"
  product: video
  docs: https://developer.vonage.com/en/video/guides/ui-customization/general-customization
---
# Vonage Video — Active Speaker

> Assumes the session, publisher and subscriber model from the `vonage-video-api` base skill.

## Conceptual Model

Vonage Video has no active speaker event. Each subscriber reports the **audio level** of the
stream it plays, many times per second (up to 60 on the web, depending on the platform). The
application turns those per-stream levels into one answer: who is speaking now.

Detection runs **on each client**, from the audio that client receives. Two participants can
briefly disagree about who is speaking. Anything that must be identical for everyone, such as
a recording layout or a moderator's view of the floor, needs a decision made in one place
(the server, or one client that signals it) and is a different feature.

Keep two features apart, because they need different tuning:

- **Active speaker**: one participant at a time, used to choose the main stage or move a tile
  to the front. It must be stable; a layout that flips on every cough is worse than none.
- **Talking indicator**: a per-tile highlight showing that this participant is making sound
  now. It must be quick to react, and several tiles may show it at once.

Build whichever the task asks for. An active speaker layout does not imply talking rings on
every tile, and the reverse.

## The Detection Pipeline

Each stage fixes a specific failure. Skipping one is what produces a flickering or stuck
speaker.

1. **Per-stream level.** Listen to the audio level event on every remote subscriber whose
   audio you receive. Key each level by the identity your UI shows: the participant's
   connection for a per-participant stage, the stream for a per-stream tile layout.
2. **Perceptual scale.** The reported level is linear from 0 to 1, and normal speech sits low
   in that range. Map it logarithmically onto 0 to 1 (the Vonage docs map −30 dB to 0 dB)
   before comparing against any threshold. A threshold on the raw value either misses quiet
   speakers or reacts to room noise.
3. **Envelope.** Let a level rise immediately and fall gradually, so the gaps between words do
   not count as silence. Decay by elapsed time, not by number of events: the event rate varies
   by browser and device, and can drop when the app is in the background.
4. **Loudest above a floor.** The candidate is the loudest participant above a minimum level.
   Below the floor, nobody is speaking.
5. **Hold before switching.** A new candidate must stay the loudest for a short time before it
   replaces the current speaker. When there is no current speaker, take the first candidate
   at once.
6. **Stay on silence.** When everyone goes quiet, keep the last speaker. The stage should not
   fall back to a default view during a pause in conversation.

Starting values that work in the Vonage Video reference web app: floor 0.2 on the log scale,
release around 600 ms, hold around 500 ms, recalculation at most every 500 ms. For a talking
indicator, react faster: switch on after about 100 ms above the threshold and off after about
800 ms below it. Tune these for the product rather than treating them as fixed.

## Who Takes Part

- **Remote participants only.** Do not feed the local publisher's level into active speaker
  detection: your own microphone is always the loudest to you, so your self-view would take
  the stage whenever you talk. The local level is fine for a mic meter or a "you are muted"
  warning, which are separate features.
- **Only streams you receive audio for.** A stream you have not subscribed to, or subscribed
  to with audio off, gives no usable level and can never become the speaker. If the
  application unsubscribes from off-screen participants to save bandwidth, keep their audio.
- **Exclude screen-share streams** unless the task says otherwise. Shared tab audio is louder
  than anyone talking and would hold the stage for the whole share.

## Lifecycle

Speaker state is per-session state, and the base skill's teardown rules apply to it:

- When a subscriber is removed, **drop its level**. If it was the current speaker, pick the
  next loudest participant, or clear the speaker if nobody qualifies. A departed participant
  left as the speaker points the main stage at a tile that no longer exists.
- On **terminal disconnect**, clear every level, the current speaker and any pending
  candidate, so the next call starts with no speaker.
- During a **transient** reconnection, change nothing. Levels fall to silence while media is
  interrupted, and the stay-on-silence rule keeps the current speaker. Do not reset speaker
  state on reconnecting.
- Remove the audio level listener with the subscriber. In component frameworks, register it
  in the same lifecycle scope as the subscriber and unregister it in that scope's cleanup.

## Workflow

1. For each new remote subscriber that carries microphone audio, start listening to its audio
   level events.
2. On each event, convert the level to the log scale and update that participant's envelope.
3. At a limited rate, pick the loudest participant above the floor and apply the hold time.
4. Notify the UI only when the speaker actually changes.
5. If the user can pin a participant, keep detecting while pinned and let the pin override
   only the layout, so unpinning shows the current speaker at once.
6. On subscriber removal and on terminal disconnect, clean up as described in Lifecycle.

## Scope

Detection and the one UI change the task names. Follow the base skill's *Scoping the
Implementation* rule: an active speaker layout does not also need talking indicators,
speaker history, a "most active participant" statistic, or a server-side speaker service
unless asked.

## Mistakes to Avoid

- **Updating UI state on every audio event**, re-rendering dozens of times per second per
  subscriber. Recalculate at a limited rate and publish only changes.
- **Thresholds on the raw linear level** instead of the log scale.
- **Switching on the first loud sample**, so coughs, laughs and keyboard noise take the stage
  from someone who is talking. Use the hold time.
- **Never removing levels for ended streams**, leaving a participant who left as the speaker.
- **Including the local publisher** in active speaker detection.
- **Clearing the speaker on silence or on a transient reconnection**, so the stage falls back
  to a default view whenever the conversation pauses.
- **Keeping speaker state across calls**, so a new call opens on someone from the last one.
- **Holding the detector's working data in UI state**, which re-renders on every sample. Keep
  levels in plain storage owned by the session logic; put only the speaker's identity in UI
  state.

## Gotchas

- The level reflects the audio this client plays, after the network. A participant with packet
  loss reads quieter than they are.
- A remote participant who mutes stops producing sound, but their stream remains. They keep
  the stage until someone else speaks, which is the intended behaviour.
- Thresholds that suit a quiet office fail in a noisy room. If the product targets noisy
  environments, expose the floor as configuration rather than hard-coding a guess.
- In a silent room, one loud noise can still become the speaker. The release keeps its level
  above the floor for longer than the hold time, and there is nobody talking to hold the
  stage against it.

## Related Skills

- `twilio-to-vonage-video-api-web` — its `recipe-dominant-speaker.md` ports Twilio's Dominant
  Speaker API to this approach, with code.
  `npx skills add Vonage/video-api-ai-skills --skill twilio-to-vonage-video-api-web`
