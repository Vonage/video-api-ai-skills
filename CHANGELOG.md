# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html). See [Versioning](README.md#versioning)
for what counts as a major, minor or patch change.

## [Unreleased]

## [1.0.1]

### Added

- `vonage-video-api-account-setup`: `scripts/vonage-credentials-validator.sh` checks from the terminal
  that an Application ID, private key and client token belong together. It parses the key locally,
  creates a test session through the REST API, and checks a client token locally: signature,
  Application ID, `sub`, `scope`, expiry and ACL. It tells a `401 Quota Exceeded` balance problem
  apart from rejected credentials. A new "Checking the Credentials" section explains how to run it
  and how to read each result.
- `vonage-video-api-media-processors`: SDK task skill for the built-in media processors on the
  publisher: advanced noise suppression, background blur and background replacement. It covers how
  noise suppression differs from built-in capture processing, where each effect runs (Chromium-based
  browsers; iOS and Android with the transformers library), checking audio and video support
  separately and once, turning an effect on at publisher creation or during a call, setting the
  controls from what the publisher runs, keeping the self-view on the processed track, mirroring of
  replaced backgrounds, and keeping the user's choice across mute, camera off, device switches,
  recreated publishers and rejoin.
- Codex plugin: `plugins/vonage-video-api/.codex-plugin/plugin.json` and a repo marketplace at
  `.agents/plugins/marketplace.json`, so Codex can install the plugin with
  `codex plugin marketplace add Vonage/video-api-ai-skills`. `scripts/set-version.sh` updates both
  manifests, and CI checks that their name and version match and that the Codex marketplace entries
  point at a valid plugin.
- `vonage-video-api-archiving`: new skill for recording a session. It covers the routed-media
  prerequisite, composed and individual-stream output, automatic and server-started archives, layout
  selection, the archive lifecycle states, and completion by status webhook.
- `vonage-video-api-post-call-transcription`: new skill for a transcript and optional AI summary made
  from an individual-stream archive after the call: its own status, the result format, matching
  channels to participants, and running it next to a watchable recording as a separate feature or as
  part of one recording.
- `twilio-to-vonage-video-api-web`: `recording` mapping row with `recipe-recording.md`. Twilio
  Recordings, Recording Rules and Compositions port to Vonage archiving: start and stop endpoints behind
  the app's auth, recording state from `archiveStarted` / `archiveStopped`, and the archive status
  callback where the app handled recording callbacks. The recipe comes from a migration of Twilio's
  React sample app: it tells a refused start apart (nobody connected, relayed session, already
  recording), stops the archive from any server instance, and lists the callback URL and the storage
  target as the user's steps. Recording hits move from `rest-api` to `recording`, and the scanner now
  also finds `recordParticipantsOnConnect`, `room.isRecording` and the `recordingStarted` /
  `recordingStopped` events.
- `twilio-to-vonage-video-api-web`: `post-call-transcription` mapping row, scanner rule and
  `recipe-post-call-transcription.md`, for apps that transcribe a recording after the call (Twilio
  Conversational Intelligence or another speech-to-text service). The transcript is asked for when the
  archive starts, on an individual-stream archive, next to a composed one when users also watch the
  recording. Both start from the app's one record control, recording first, and a transcription that
  cannot start leaves the recording running and tells the user. The Open decision also offers
  transcription as its own control: archives named by kind, a start and stop route for each, and
  client state and indicator per kind.
- `twilio-to-vonage-video-api-web`: a rule that a ported recording is reported as unverified until a
  real archive has reached `available` or `uploaded`, and Before production lines for recording and
  post-call transcription in the report template.
- `twilio-to-vonage-video-api-web`: `transcriptions` mapping row and scanner rule for Twilio
  Real-Time Transcriptions (`receiveTranscriptions`, the `transcription` event), mapped to Vonage
  Live Captions. A captions button in the call controls starts them: the app's existing show/hide
  button becomes the trigger, or one is added. They stop when no participant has them on, and
  `maxDuration` is set to the expected call length.

### Changed

- `opentok-credentials`: the validator is now the newer version from the removed
  `credentials-validator` skill. It verifies the token signature against the API secret for both JWT
  and `T1==` tokens, where the old one only read the claims. It accepts `OPENTOK_API_KEY` and
  `OPENTOK_API_SECRET` (with `API_KEY`, `PROJECT_ID` and `API_SECRET` as aliases), compares the token's
  session with the `SESSION_ID` the user gave rather than the test session, and never prints
  secrets, REST JWTs or tokens. The `--debug` option, which printed the REST JWT, is gone. A UUID API
  key now points to `vonage-credentials-validator.sh`.
- `opentok-credentials`, `vonage-video-api-account-setup`: guidance from the removed
  `credentials-validator` skill is back. Both skills name their validator as the replacement for the
  Credential Validator web tool, and a "Running the Check" section lets the agent run it:
  pick the credential type (asking the user when both are set), check the setup without printing
  values, ask before the live request, then report the result as valid for the checks run, invalid
  or inconclusive. Before, the user always ran it. `opentok-credentials` also lists the other names
  the OpenTok API key, secret, REST JWT and token go by, and links the Credential Validator guide;
  `vonage-video-api-account-setup` links the Vonage Video authentication guide.
- `twilio-to-vonage-video-api-web`: the migration report now has Converted, Remaining work,
  Architectural differences, Unsupported features and Effort estimate sections. Every full run ends
  with the report, even if verification fails. Apply notes the diff base before its first change, and
  the report is written from that diff and lists the commands to check it against.
- `twilio-to-vonage-video-api-web`: verification now includes a join smoke test. With the SDK mocked,
  it renders the app's top-level component through a join, with events in the SDK's real order, and
  then a leave and rejoin. It needs no Vonage credentials. The plan and report templates have a line
  for it, and the approval message tells the user it will run.
- `twilio-to-vonage-video-api-web`, `opentok-to-vonage-video-api-web`: Open decisions are shown in chat
  as a narrow table with a Default column that names the option in words, instead of a "(default)"
  tag inside the options. The advised option is marked "(recommended)", and the plan file records the
  default, the recommendation and its reason for every decision.
- `twilio-to-vonage-video-api-web`: `dominant-speaker` now defaults to porting with its recipe, so
  "defaults for the rest" keeps the main stage following the speaker. A mapping row marks this with
  **Default: port**; every other `decide` row and all unmapped hits still default to not porting.
- `twilio-to-vonage-video-api-web`: the room name → `sessionId` map must live in a shared store with
  an atomic create-if-missing. In-memory is offered only as "local development only", logs a warning
  in production, and is reported as a production blocker. The plan checks the app's existing store
  and its deploy config.
- `twilio-to-vonage-video-api-web`: live captions, archives and broadcasts start only from a user
  action through their own endpoint, never from the token route, and joining never waits for them.
- `twilio-to-vonage-video-api-web`: the `rest-api` row now covers recording. The app's Start/Stop
  Recording control stays the only trigger for `startArchive` / `stopArchive`, and every client shows
  the state from `archiveStarted` / `archiveStopped`. `archiveMode: ALWAYS` is used only when the
  Twilio app recorded every room (`recordParticipantsOnConnect`), and the plan notes that it bills
  every session. Recording rules started from the app no longer map to `ALWAYS`.

### Removed

- `plugins/vonage-video/`: leftover copy of the `credentials-validator` skill from before the plugin
  was renamed. No marketplace pointed at it. Its Vonage Video validator moved to
  `vonage-video-api-account-setup`, and its OpenTok validator replaced the older one in
  `opentok-credentials`.
- `metadata.version` in every skill's frontmatter. The version now lives only in the two plugin
  manifests, which are what Claude Code and Codex read to deliver updates. `scripts/set-version.sh`
  and CI no longer touch or check skill files.

### Fixed

- `twilio-to-vonage-video-api-web`: the `noise-cancellation` row now points to
  `vonage-video-api-media-processors`. It uses the awaitable support check, keeps Krisp's on-by-default
  behaviour, sets the toggle from `getAudioFilter()` after init and after each change, and changes the
  filter only while the Publisher has media and audio is on. In 2.36.0 a change before media or while
  muted does nothing. It also removes the Krisp asset folder and script, and notes the CSP the
  filter's assets need.
- `twilio-to-vonage-video-api-web`: the `video-processors` row now points to
  `vonage-video-api-media-processors`, uses the awaitable video support check, maps Twilio's blur and
  virtual background processors to `backgroundBlur` and `backgroundReplacement`, applies the user's
  choice at `initPublisher` and sets the controls from `getVideoFilter()`, and notes that a filter
  needs a camera source and that a replaced background is mirrored in the self-view.
- `twilio-to-vonage-video-api-web`, `vonage-video-api`: a rule and a pitfall against showing the call
  screen before the call record exists. `sessionConnected` fires before `session.connect` and
  `session.publish` resolve, so a call screen switched on it can read a null room and crash on every
  join.
- `twilio-to-vonage-video-api-web`: the `network-quality` row now says what the events carry. Publisher
  `networkConditionChanged` has no level (its `reason` is always `'networkConditionChanged'`), so the
  local level comes from `publisher.getStats()` → `mediaLink.transport.networkCondition`; remote levels
  come from `qualityScoreChanged`. Apply also forbids casting SDK events to `any` to read a field the
  typings do not have.
- `twilio-to-vonage-video-api-web`: the `video-processors` and `noise-cancellation` rows now say where
  filters work. Video filters are offered in Chromium-based browsers only. Vonage documents Safari 26+,
  but background effects are not supported in Safari yet (a switch between filters never settled
  there), so Safari and iOS browsers never get them; Firefox is a separate choice. Noise suppression
  is Chromium-only. The rows also say to check
  `OT.hasMediaProcessorSupport` once instead of in render code, and to let one filter change settle
  before starting the next.
- `twilio-to-vonage-video-api-web`: `applyVideoFilter`, `clearVideoFilter` and `publishVideo(true)`
  replace the Publisher's video track, like a device switch. The rendering pattern and the
  "Rendering the old track" pitfall now cover them: a self-view built from a copied track showed the
  unfiltered camera while other participants saw the filter. They also say to set `srcObject` again
  on extra elements, without clearing it in between.
- `twilio-to-vonage-video-api-web`: Apply still leaves branding and docs for the report, but changes
  Twilio branding (page title, `manifest.json`, product names and logos in the UI) to Vonage. License
  and copyright notices stay as they are.
- `twilio-to-vonage-video-api-web`, `opentok-to-vonage-video-api-web`: `scripts/detect.mjs` no longer
  splits mapping rows on an escaped `\|` inside a cell, which gave the `local-track-published` row a
  wrong status. The scanner now stops with an error if a mapping row has an unknown status.

## [1.0.0]

First versioned release of the `vonage-video-api` plugin.

### Added

- `vonage-video-api`: base skill for the session/publisher/subscriber model, tokens, lifecycle,
  teardown and publish state, on Vonage Video or OpenTok credentials.
- `vonage-video-api-account-setup`: sign-up, trial limits, Video application and credentials,
  Vonage CLI, callbacks.
- `opentok-credentials`: existing OpenTok projects, API key and secret, server-side use, checking
  credentials together.
- `vonage-video-api-screenshare`, `vonage-video-api-signaling`, `vonage-video-api-quality`,
  `vonage-video-api-active-speaker`, `vonage-video-api-reconnection`: SDK task skills.
- `vonage-video-api-go-live`, `vonage-video-api-diagnostics`, `vonage-video-api-enterprise-network`:
  production workflow skills.
- `twilio-to-vonage-video-api-web`, `opentok-to-vonage-video-api-web`: platform migration workflow
  skills.

[Unreleased]: https://github.com/Vonage/video-api-ai-skills/compare/v1.0.1...HEAD
[1.0.1]: https://github.com/Vonage/video-api-ai-skills/compare/v1.0.0...v1.0.1
[1.0.0]: https://github.com/Vonage/video-api-ai-skills/releases/tag/v1.0.0
