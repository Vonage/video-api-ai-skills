---
name: vonage-video-api-media-processors
description: Covers the built-in media processors on a Vonage Video publisher — advanced noise suppression for the microphone, and background blur and background replacement for the camera. Explains where each runs, checking audio and video support separately and once, turning an effect on at publisher creation or during a call, keeping the toggle or background picker in step with what the publisher runs, the self-view and mirroring traps of video effects, and keeping the user's choice across mute, camera off, device switches, new publishers and rejoin. Use when adding noise cancellation, background blur, virtual or replaced backgrounds, or an audio or video effects setting to a Vonage Video or OpenTok app, or replacing another provider's noise cancellation or video processors.
metadata:
  author: vonage-devrel
  version: "1.0.0"
  product: video
  docs: https://developer.vonage.com/en/video/guides/media-processor/overview
---
# Vonage Video — Media Processors: Noise Suppression and Background Effects

> Assumes the session, publisher and subscriber model from the `vonage-video-api` base skill.

## Conceptual Model

A **media processor** changes a publisher's media on the device, after capture and before
encoding. Every subscriber receives the processed media, and so does an archive. Nothing runs on
the subscriber side or on Vonage's servers, and no session, token or server setting is involved, so
this works the same on Vonage Video and OpenTok projects, in relayed and routed sessions.

The SDKs have built-in effects of two kinds:

- **Audio: advanced noise suppression.** A machine-learning model removes background noise
  (keyboards, fans, traffic, other voices in the room) from the local microphone.
- **Video: background blur and background replacement.** A machine-learning model finds the person
  in the camera image and blurs the rest, or replaces it with an image.

What follows from that, for both kinds:

- **An effect belongs to one publisher.** A new publisher starts without it. That includes a pre-join
  preview replaced by the in-call publisher, a publisher recreated to change capture settings, and
  the publisher of a rejoin after a terminal disconnect. Each one has to be given the effect again.
- **It cannot change someone else's media.** A participant who hears another's noise, or sees
  another's untidy room, cannot remove it on their side. The participant who publishes it has to
  turn the effect on.
- **The user's choice is a setting, not publish state.** The base skill resets mute and camera
  flags at call end. An effect choice (noise suppression on, blur strength, the chosen background
  image) is a preference like the chosen microphone or camera. Keep it in app state, persist it if
  the app persists device choices, and apply it to every new publisher. Whether a given publisher is
  running it is separate, and ends with that publisher.
- **One audio processor and one video processor per publisher.** Audio and video effects are
  independent: noise suppression and a background effect can run together. Within one kind, the
  built-in effect and a custom processor cannot both be set on one publisher, and setting one while
  the other is active fails. Only one video effect runs at a time: setting blur while a replaced
  background is running replaces it. On iOS and Android, effects are a list that is replaced as a
  whole. Add or remove one effect without dropping the others in the list.
- **Never on a screen-share publisher.** Shared system audio would be suppressed as noise, and the
  video effects need a camera source and fail on a screen.

## Where They Run

Audio and video effects do not run in the same places. Treat them as two features.

| Platform | Noise suppression | Background blur and replacement | What the app needs |
|---|---|---|---|
| Web | Chromium-based browsers only: Chrome, Edge, Opera, Electron, Samsung Internet, Android WebView. Not Firefox, not Safari, and not any browser on iOS, because every iOS browser uses WebKit | Offer them in Chromium-based browsers. Vonage's guides also list Firefox and Safari 26+, but the API reference lists Chromium only, and in Safari switching between effects has been seen never to settle. Do not offer them in Safari or any iOS browser. Firefox is a product decision: test it first | Nothing to install. On first use the SDK loads its models and WebAssembly from Vonage's static asset host (through the IP proxy when one is set) |
| iOS, Android | Supported as an audio effect (an "audio transformer") | Supported as video effects ("video transformers") on recent devices only. Vonage lists the supported chipsets and models. Android documents blur, and marks it beta; check the Android guide before promising a replaced background there | Vonage's separate video transformers library, at the version that matches the Video SDK. On iOS it is a dynamic framework that must be embedded in the app, or the app crashes at launch. Without the library, creating an effect fails with a "library not loaded" error |
| Other SDKs | Check that SDK's media processor guide. Do not assume support | Same | |

Rules that follow:

- **Check support once, at startup, and keep the result.** Use the SDK's support check, and ask
  about **audio** and **video** separately: the answers differ (Safari 26+ reports video but not
  audio). A single "processors supported" flag for both is wrong. Do not run the check in render code
  or on every toggle. On the web SDK the synchronous form is deprecated and logs a warning on every
  call, so use its awaitable form.
- **The support check is not enough on the web for video.** It reports support in browsers where the
  background effects are not reliable. Also exclude Safari and iOS browsers by browser.
- **Hide or disable the control where it is unsupported.** Unsupported is a normal outcome, not an
  error. The call carries on without the effect. Never block or delay joining because of it.
- **Effects cost CPU, and video effects cost a lot.** For noise suppression Vonage recommends at
  least a mid-range laptop. For background effects it recommends a 4-core Core i5 or Apple Silicon,
  8 GB of memory and a dedicated GPU, and warns that low-power mode and busy background processes make
  them unstable. Running both effects adds up. On weak devices they cause choppy video or audio
  glitches. Keep the off switch reachable during the call, even where an effect is on by default.
- **Web pages with a strict Content Security Policy** must allow the asset host for scripts and
  fetches, `blob:` workers and WebAssembly compilation (`'wasm-unsafe-eval'`). If they do not,
  applying an effect fails. Restrictive networks must allow the same host
  (`vonage-video-api-enterprise-network`).

## Turning an Effect On

There are two moments to turn an effect on.

1. **When the publisher is created.** If the user's choice is on and support was confirmed, ask for
   the effect in the publisher options. Use this when the effect is on by default, and always for a
   background effect the user chose for privacy: the effect needs no extra step and starts with
   the publisher, not after it is already publishing.
2. **On a running publisher.** Apply or clear the effect. Both are asynchronous. The first apply in
   a page also downloads the model, so expect a noticeable delay. Until it settles, subscribers get
   the unprocessed media.

When the publisher is created:

- **A failure does not fail the publisher.** On the web, if an effect cannot start at creation, the
  publisher is still created and publishes without it. Only a log line says so. Once the publisher is
  ready, read the publisher's current effect state and set the controls from it, not from the
  options you passed. When the effect was asked for privacy, tell the user it is not running.
- **A publisher that starts with audio off** (joining muted, or a muted pre-join preview) must not
  ask for noise suppression at creation. Apply it right after audio is first turned on. See *Audio State
  Rules* for why.

## Keeping the Controls Honest

The controls show what the publisher is running, not what was last requested. These rules apply to
both kinds of effect.

- **One change at a time.** Disable the control while an apply or clear is in progress. Applying
  restarts the effect, and overlapping calls race. Picking a second background while the first is
  still loading counts as overlapping.
- **Set the state from the result.** On success, set the control from the publisher's current
  effect state. On failure, keep or restore the previous state and tell the user that the effect is
  not available right now. A failed apply leaves the publisher publishing without the new effect,
  and that is the correct fallback. Never tear down or republish because of it.
- **Read the state back after a clear.** On the web a failed clear can still report success, and the
  effect keeps running.
- **Every new publisher starts from the user's choice**, never from a default. Recreating a
  publisher to change a setting (bitrate, capture options) must not turn an effect back on after
  the user turned it off, and must not lose it when the user turned it on.
- A transient reconnection keeps the same publisher and its effects. A rejoin after a terminal
  disconnect creates a new publisher, which needs them again.
- Destroying the publisher stops its effects. There is nothing else to clean up.

## Noise Suppression

### Not the Same as Built-in Audio Processing

The browser or operating system already applies **basic** noise suppression, echo cancellation and
automatic gain control when the microphone is captured. These are capture options:

| | Built-in capture processing | Advanced noise suppression |
|---|---|---|
| What it is | Signal processing from the browser or OS | A Vonage machine-learning model run by the SDK |
| Default | On | Off |
| Changed on a live publisher | No. It needs a new publisher | Yes, it can be turned on and off during the call |
| Where it runs | Everywhere | See *Where They Run* |

- Keep the built-in options on, echo cancellation above all. Advanced noise suppression does not
  remove echo. Echo comes from a participant's speakers reaching their microphone, so headphones
  fix it, and turning noise suppression on does not.
- Do not turn it on for sessions that publish music or instruments. The model is built to keep
  speech, and it can suppress the rest. Those apps turn built-in processing off for high-fidelity
  audio, and that is a different feature.

### Audio State Rules

- **Change it only while the publisher has media and audio is on.** On the web SDK (2.36):
  - Before the publisher has its microphone, an apply is ignored. The call succeeds and nothing
    runs.
  - While audio is muted, an apply only records the choice, and nothing processes audio after
    unmuting. A clear only forgets the choice, and the effect keeps running.

  Enable the control with the same gate as the mute controls (publisher media available), and
  disable it while audio is muted. If the user changed the choice while muted, apply or clear it
  right after unmuting.
- **Do not re-apply after a microphone switch.** On the web the SDK moves the running effect to the
  new microphone. Re-applying it only restarts the model. Check this on device for iOS and Android.

## Background Blur and Replacement

### The Effects

- **Blur** keeps the person sharp and blurs the rest. The web SDK offers two strengths, low and
  high. iOS also accepts a custom radius. Offer the strengths the product needs, not every value.
- **Replacement** puts an image behind the person. The SDK stretches the image to the video's size,
  so use images with the same aspect ratio as the camera capture (usually 16:9). The web SDK takes
  an image address or the image data itself, in BMP, PNG, JPEG or GIF. iOS takes the path of a local
  PNG or JPEG file.
- Neither is a privacy guarantee. Poor light, a busy background, or movement leave artifacts: an
  edge of the room shows, or a hand or hat is blurred. Vonage recommends good lighting and a plain
  background. Do not describe the effect to users as hiding their surroundings completely.

### Video State Rules

- **It needs a camera.** An apply fails on a screen-share publisher, on a publisher created without
  video, when no camera is available, or when the camera cannot be opened. If the app draws its own
  effects on a canvas and publishes that track, that is a custom processor, and the built-in effects
  are not meant to go on top.
- **Wait for media, then read the state back.** On the web SDK (2.36), an apply before the
  publisher has its camera is ignored: the call succeeds and nothing runs, and the publisher's effect
  state stays empty. Apply only once the publisher has media, and set the control from the state.
- **Camera off is handled for you on the web.** Unlike noise suppression, on the web SDK (2.36) an
  apply while video is off is kept and starts when the camera is turned back on, and a clear while
  video is off forgets it. Turning the camera off and on keeps a running effect. The control can stay
  enabled while the camera is off. Check this on device for iOS and Android.
- **Do not re-apply after a camera switch.** On the web the SDK moves the running effect to the new
  camera. Re-applying only restarts the model.
- **Changing the strength or the image is cheaper than changing the type.** Moving from one blur
  strength to another, or from one image to another, updates the running effect. Moving between
  blur and a replaced background stops one effect and starts the other, and if the start fails, the
  publisher is left with neither. Read the state back after every change.
- **The self-view can lie.** Applying or clearing an effect replaces the publisher's video track, as
  a camera switch does. The SDK's own publisher view follows it. A self-view the app built from a
  copy of the track keeps showing the unprocessed camera while everyone else sees the effect, which
  is the worst way round for a privacy feature. Read the track again after every apply and clear,
  exactly as after a camera switch, or use the SDK's publisher view.
- **Mirroring flips the background.** The self-view is usually mirrored, so text or a logo in a
  replaced background reads backwards to the user, while subscribers see it the right way. Do not
  "fix" it by flipping the image, which reverses it for everyone else. Turn off self-view mirroring
  while a replaced background with text is in use (the web docs recommend it), or choose images
  without text.
- **Background images must be reachable from the device.** On the web, serve them from the app's
  own origin or a host that allows cross-origin use, and let the page's CSP load from it. A failed
  image load is a failed apply. On iOS, the file must exist at the path when the effect is applied:
  copy bundled or downloaded images to a local file first. Keep the chosen image as part of the
  user's choice, so a new publisher gets the same background.
- **Uploaded images are personal.** A user's own photo stays on the device when passed as image
  data or a local file. Do not upload it to the app's server unless the product needs it to follow
  the user to other devices, and say so if it does.

## Workflow

1. Find every place a publisher is created (pre-join preview, in-call camera, recreation after a
   settings change, rejoin) and where audio and video settings live.
2. Run the audio and video support checks once each, store the results, and decide which controls
   are shown. On the web, also exclude Safari and iOS browsers for background effects.
3. Keep the user's choices in app state (noise suppression on or off, background none, blur and its
   strength, or an image), with defaults the product chooses. When replacing another provider, keep
   that provider's defaults.
4. At publisher creation, ask for each chosen effect when it is supported (noise suppression only
   when the publisher starts with audio on). Then set the controls from the publisher's actual
   state.
5. Wire the controls: gate each on the publisher having media (and noise suppression on audio being
   on), allow one change at a time per kind, and set the state from the result.
6. After the first unmute of a publisher that started muted, apply noise suppression if it is
   chosen.
7. For video effects, make the self-view follow the processed track, and decide on mirroring if
   replaced backgrounds can contain text.
8. Apply the same rules to every new publisher. Never put an effect on a screen-share publisher.
9. Test in a supported browser or device while a second participant watches and listens: toggle
   noise suppression against a noise source, switch between none, blur and two backgrounds during the
   call, and switch cameras. In an unsupported browser, the controls must be absent and joining must
   still work.

## Custom Processors

The SDKs also accept a **custom media processor**: your own transform on the publisher's audio or
video track, built with Vonage's media processor library. Use one only when the user asks for an
effect the built-in ones do not provide. It replaces the built-in effect of that kind rather than
adding to it, it runs on the same CPU budget, and supporting browsers and devices is then your own
work.

## Scope

Turning the built-in effects on and off for the local publisher, and keeping their state right.
Follow the base skill's *Scoping the Implementation* rule: a noise-suppression toggle or a blur
button does not imply a settings page, per-device presets, audio level meters, a background gallery,
image uploads or custom processors unless asked.

## Mistakes to Avoid

- **Showing a control without a support check**, so that unsupported browsers get a control that
  fails, or checking one kind of support and assuming the other.
- **Offering background effects in Safari or iOS browsers** because the video support check said
  yes.
- **Running the support check in render code**, which floods the console with deprecation warnings
  on the web.
- **Setting the controls from the request rather than the result**: flipping state before the apply
  resolves, or assuming that an effect asked for at creation is running.
- **Changing noise suppression while muted, or any effect before the publisher has media**, and
  then trusting a success that did nothing.
- **Re-applying an effect after a device switch**, which only restarts the model.
- **Letting a recreated publisher reset the choice**, so turning an effect off does not stick after a
  settings change, or the effect or chosen background is lost on rejoin.
- **Overlapping apply and clear calls** from fast clicks or fast background picking.
- **Treating a failed apply as a publishing failure**, and tearing down or republishing instead of
  carrying on without the effect.
- **A self-view built from a copied track** that still shows the unblurred camera.
- **Flipping a background image** to undo self-view mirroring.
- **Turning on a privacy background only after joining**, so the first seconds go out unprocessed.
- **Turning off echo cancellation** or other built-in processing as part of turning on advanced
  noise suppression.
- **Putting an effect on a screen-share publisher**, or noise suppression on sessions that publish
  music.
- **Building a custom processor**, or drawing on a canvas, when the built-in effects cover the
  request.
- **Trying to clean a remote participant's media** on the subscriber side.

## Gotchas

- The first apply in a page downloads the model, so it is slower than later ones. Show the control
  as busy until it settles.
- Log lines about a model initialising are normal, not errors.
- A strict CSP or firewall shows up only when an effect is applied, not at join. Test with the
  production CSP.
- Other providers' effects can work in browsers where Vonage's do not (Firefox, Safari, iOS). After a
  migration, users of those browsers lose them, so say so in the plan.
- The archive records what was published. If an effect was on, the recording has the processed
  media.
- On low-end devices a background effect can cut the frame rate enough that subscribers see choppy
  video. If users report it, check the effect before the network.
