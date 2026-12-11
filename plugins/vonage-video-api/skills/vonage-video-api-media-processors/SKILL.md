---
name: vonage-video-api-media-processors
description: Covers media processors on a Vonage Video publisher, starting with advanced noise suppression — the machine-learning effect that removes background noise from the local microphone. Explains how it differs from built-in noise suppression and echo cancellation, where it runs, checking support once, turning it on at publisher creation or during a call, keeping the toggle in step with what the publisher runs, and keeping the user's choice across mute, device switches, new publishers and rejoin. Use when adding noise cancellation, noise suppression or an audio-effects setting to a Vonage Video or OpenTok app, or replacing another provider's noise cancellation.
metadata:
  author: vonage-devrel
  version: "1.0.0"
  product: video
  docs: https://developer.vonage.com/en/video/guides/media-processor/overview
---
# Vonage Video — Media Processors: Noise Suppression

> Assumes the session, publisher and subscriber model from the `vonage-video-api` base skill.

## Conceptual Model

A **media processor** changes a publisher's media on the device, after capture and before
encoding. Every subscriber receives the processed media. Nothing runs on the subscriber side or
on Vonage's servers, and no session, token or server setting is involved, so this works the same
on Vonage Video and OpenTok projects, in relayed and routed sessions.

**Advanced noise suppression** is the built-in audio processor. A machine-learning model removes
background noise (keyboards, fans, traffic, other voices in the room) from the local microphone.

What follows from that:

- **It belongs to one publisher.** A new publisher starts without it. That includes a pre-join
  preview replaced by the in-call publisher, a publisher recreated to change capture settings, and
  the publisher of a rejoin after a terminal disconnect. Each one has to be given the effect again.
- **It cannot clean someone else's audio.** A listener who hears noise from another participant
  cannot remove it on their side. The participant who makes the noise has to turn it on.
- **The user's choice is a setting, not publish state.** The base skill resets mute and camera
  flags at call end. A noise-suppression choice is a preference like the chosen microphone. Keep
  it in app state, persist it if the app persists device choices, and apply it to every new
  publisher. Whether a given publisher is running it is separate, and ends with that publisher.
- **One audio processor at a time.** The built-in effect and a custom audio processor cannot both
  be set on one publisher. Setting one while the other is active fails. On iOS and Android, audio
  effects are a list that is replaced as a whole. Add or remove noise suppression without dropping
  other audio effects in the list.

## Not the Same as Built-in Audio Processing

The browser or operating system already applies **basic** noise suppression, echo cancellation and
automatic gain control when the microphone is captured. These are capture options:

| | Built-in capture processing | Advanced noise suppression |
|---|---|---|
| What it is | Signal processing from the browser or OS | A Vonage machine-learning model run by the SDK |
| Default | On | Off |
| Changed on a live publisher | No. It needs a new publisher | Yes, it can be turned on and off during the call |
| Where it runs | Everywhere | See *Where It Runs* |

- Keep the built-in options on, echo cancellation above all. Advanced noise suppression does not
  remove echo. Echo comes from a participant's speakers reaching their microphone, so headphones
  fix it, and turning noise suppression on does not.
- Do not turn it on for sessions that publish music or instruments. The model is built to keep
  speech, and it can suppress the rest. Those apps turn built-in processing off for high-fidelity
  audio, and that is a different feature.
- Never put it on a **screen-share publisher** that carries system audio. Shared video or music
  would be suppressed as noise.

## Where It Runs

| Platform | Support | What the app needs |
|---|---|---|
| Web | Chromium-based browsers only: Chrome, Edge, Opera, Electron, Samsung Internet, Android WebView. Not Firefox, not Safari, and not any browser on iOS, because every iOS browser uses WebKit | Nothing to install. On first use the SDK downloads its model and WebAssembly from Vonage's static asset host (through the IP proxy when one is set), then runs them in a worker |
| iOS, Android | Supported as an audio effect (an "audio transformer") on the publisher | Vonage's separate video transformers library, at the version that matches the Video SDK. On iOS it is a dynamic framework that must be embedded in the app, or the app crashes at launch |
| Other SDKs | Check that SDK's media processor guide. Do not assume support | |

Rules that follow:

- **Check support once, at startup, and keep the result.** Use the SDK's support check for
  **audio**. Audio and video processors have separate answers: Safari 26+ reports video effects but
  not audio. A single "processors supported" flag for both is wrong. Do not run the check in render
  code or on every toggle. On the web SDK the synchronous form is deprecated and logs a warning on
  every call, so use its awaitable form.
- **Hide or disable the control where it is unsupported.** Unsupported is a normal outcome, not an
  error. The call carries on with built-in processing. Never block or delay joining because of it.
- **It costs CPU on the publisher's device.** Vonage recommends at least a mid-range laptop. On
  weak devices, or with other heavy processing running, it can cause audio glitches. Keep the off
  switch reachable during the call, even where the effect is on by default.
- **Web pages with a strict Content Security Policy** must allow the asset host for scripts and
  fetches, `blob:` workers and WebAssembly compilation (`'wasm-unsafe-eval'`). If they do not,
  applying the effect fails. Restrictive networks must allow the same host
  (`vonage-video-api-enterprise-network`).

## Turning It On

There are two moments to turn it on.

1. **When the publisher is created.** If the user's choice is on and support was confirmed, ask for
   the effect in the publisher options. Use this when the effect is on by default: it needs no
   extra step and has no unprocessed first seconds.
2. **On a running publisher.** Apply or clear the effect. Both are asynchronous. The first apply in
   a page also downloads the model, so expect a noticeable delay.

When the publisher is created:

- **A failure does not fail the publisher.** On the web, if the effect cannot start at creation,
  the publisher is still created and publishes without it. Only a log line says so. Once the
  publisher is ready, read the publisher's current audio-effect state and set the toggle from it,
  not from the options you passed.
- **A publisher that starts with audio off** (joining muted, or a muted pre-join preview) must not
  ask for the effect at creation. Apply it right after audio is first turned on. See the next
  section for why.

## Keeping the Toggle Honest

The control shows what the publisher is running, not what was last requested.

- **Change it only while the publisher has media and audio is on.** On the web SDK (2.36):
  - Before the publisher has its microphone, an apply is ignored. The call succeeds and nothing
    runs.
  - While audio is muted, an apply only records the choice, and nothing processes audio after
    unmuting. A clear only forgets the choice, and the effect keeps running.

  Enable the control with the same gate as the mute controls (publisher media available), and
  disable it while audio is muted. If the user changed the choice while muted, apply or clear it
  right after unmuting.
- **One change at a time.** Disable the control while an apply or clear is in progress. Applying
  restarts the effect, and overlapping calls race.
- **Set the state from the result.** On success, set the toggle from the publisher's current
  audio-effect state. On failure, keep or restore the previous state and tell the user that noise
  suppression is not available right now. A failed apply leaves the publisher publishing
  unprocessed audio, and that is the correct fallback. Never tear down or republish because of it.
- **Read the state back after a clear.** On the web a failed clear still reports success, and the
  effect keeps running.
- **Do not re-apply after a microphone switch.** On the web the SDK moves the running effect to the
  new microphone. Re-applying it only restarts the model. Check this on device for iOS and Android.
- **Every new publisher starts from the user's choice**, never from a default. Recreating a
  publisher to change a setting (bitrate, capture options) must not turn the effect back on after
  the user turned it off, and must not lose it when the user turned it on.
- A transient reconnection keeps the same publisher and its effect. A rejoin after a terminal
  disconnect creates a new publisher, which needs the effect again.
- Destroying the publisher stops the effect. There is nothing else to clean up.

## Workflow

1. Find every place a publisher is created (pre-join preview, in-call camera, recreation after a
   settings change, rejoin) and where audio settings live.
2. Run the audio support check once, store the result, and decide whether the control is shown.
3. Keep the user's choice in app state, with a default the product chooses. When replacing another
   provider, keep that provider's default.
4. At publisher creation, ask for the effect when it is supported, the choice is on, and the
   publisher starts with audio on. Then set the toggle from the publisher's actual state.
5. Wire the toggle: gate it on media and audio being on, allow one change at a time, and set the
   state from the result.
6. After the first unmute of a publisher that started muted, apply the effect if the choice is on.
7. Apply the same rules to every new publisher. Never put the effect on a screen-share publisher.
8. Test in a supported browser or device with a noise source (typing, a fan) while a second
   participant listens, and toggle it during the call. In an unsupported browser, the control must
   be absent and joining must still work.

## Custom Processors

The SDKs also accept a **custom media processor**: your own transform on the publisher's audio or
video track, built with Vonage's media processor library. Use one only when the user asks for an
effect the built-in ones do not provide. It replaces the built-in audio effect rather than adding
to it, it runs on the same CPU budget, and supporting browsers and devices is then your own work.

## Scope

Turning noise suppression on and off for the local publisher, and keeping its state right. Follow
the base skill's *Scoping the Implementation* rule: a noise-suppression toggle does not imply a
settings page, per-device presets, audio level meters or custom processors unless asked.

## Mistakes to Avoid

- **Showing the toggle without a support check**, so that Firefox, Safari and iOS users get a
  control that fails, or checking video support and assuming audio.
- **Running the support check in render code**, which floods the console with deprecation warnings
  on the web.
- **Setting the toggle from the request rather than the result**: flipping state before the apply
  resolves, or assuming that the effect asked for at creation is running.
- **Changing the effect while muted or before the publisher has media**, and then trusting a
  success that did nothing.
- **Letting a recreated publisher reset the choice**, so turning it off does not stick after a
  settings change, or the effect is lost on rejoin.
- **Overlapping apply and clear calls** from fast clicks.
- **Treating a failed apply as a publishing failure**, and tearing down or republishing instead of
  carrying on with unprocessed audio.
- **Turning off echo cancellation** or other built-in processing as part of turning on advanced
  noise suppression.
- **Putting it on a screen-share publisher**, or on sessions that publish music.
- **Building a custom processor** when the built-in effect covers the request.
- **Trying to suppress a remote participant's noise** on the subscriber side.

## Gotchas

- The first apply in a page downloads the model, so it is slower than later ones. Show the control
  as busy until it settles.
- Log lines about the noise suppression model initialising are normal, not errors.
- A strict CSP or firewall shows up only when the effect is applied, not at join. Test with the
  production CSP.
- Other providers' noise cancellation can work in browsers where Vonage's does not (Firefox,
  Safari, iOS). After a migration, users of those browsers lose it, so say so in the plan.
- The archive records what was published. If noise suppression was on, the recording has the
  processed audio.
