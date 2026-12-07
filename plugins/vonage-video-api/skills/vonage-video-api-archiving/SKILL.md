---
name: vonage-video-api-archiving
description: Covers recording a Vonage Video session (archiving) — the routed-media prerequisite, composed vs individual-stream output, automatic vs server-started archives, layout selection for composed archives, the archive lifecycle states, and that completion arrives as a status webhook rather than a return value. Use when adding recording, a record button, recording storage or playback of recorded calls to a Vonage Video or OpenTok application.
metadata:
  author: vonage-devrel
  version: "1.0.0"
  product: video
  docs: https://developer.vonage.com/en/video/guides/archiving/overview
---
# Vonage Video — Archiving

> Assumes the session, publisher and subscriber model from the `vonage-video-api` base skill.

## Conceptual Model

An **archive** is a recording of a session, made on Vonage's media servers. Nothing is recorded
on a client, and no client uploads anything.

Archiving is a **server-side feature**. Your server starts, stops, lists, reads and deletes
archives with the project's credentials. A client's only part is to ask your server to start or
stop, and to show that recording is in progress.

Starting an archive returns an **archive ID and a status**. It does not return a file. The file
exists only after the archive stops and is processed, and you learn that from a **status
webhook** (see *Completion Is a Webhook*).

Starting and stopping are server calls, so they follow the base skill's "Which Platform the
Project Is On" rule: an OpenTok project keeps its API key, secret and server SDK; a Vonage Video
project uses its Application ID and private key.

## Prerequisites

Check these before writing any recording code. Each one fails at start time, or silently
produces nothing.

1. **The session uses routed media.** Only sessions that send media through the Vonage Media
   Router can be archived. Media mode is fixed when the session is created. A relayed session
   cannot be archived and cannot be switched: create a new routed session. Check the
   session-creation code first: a session created without a media mode is often relayed.
2. **The session is not end-to-end encrypted.** Archiving needs the media server to decode the
   media, which end-to-end encryption prevents.
3. **At least one client is connected** when the archive starts. If nobody publishes within a
   minute, the recording stops.
4. **A status callback URL is registered** for the application (Vonage Video) or project
   (OpenTok), on a public HTTPS endpoint of your server. Without it you have to poll.
5. **A storage decision is made.** Either an upload target is configured in the account (an S3
   bucket, an S3-compatible store or an Azure container), or you accept Vonage cloud storage,
   where a file can be downloaded for 72 hours only.

The callback URL and the storage target are account settings, not code. An agent cannot set
them from the repository: name both as steps for the account owner, for every environment, and
do not call the feature finished while they are open.

## Composed vs Individual-Stream Output

The output mode is chosen when the archive starts and cannot be changed afterwards.

| | Composed (default) | Individual stream |
|---|---|---|
| Result | One MP4 with every stream mixed into a layout | A ZIP with one media file per stream and a JSON manifest |
| Playable as delivered | Yes | No. It needs post-processing first |
| Video streams recorded at once | 16 | 50 |
| Audio streams recorded at once | 50 | 50 |
| Layout and resolution options | Yes | No, each stream is kept as received |
| Automatic archiving | Yes | Not available |
| Post-call transcription | Not available | Yes |

Choose **composed** when someone will watch the recording: a meeting replay, a shareable file.

Choose **individual stream** when your own pipeline will process the media: custom layouts,
per-participant files, compliance capture, or post-call transcription
(`vonage-video-api-post-call-transcription`).

Individual-stream files are raw captures, not finished videos. Their headers, dimensions and
timestamps are not reliable for direct playback, a muted track leaves a gap rather than silent
frames, and a stream that reconnects is split into several files. The manifest gives each file's
stream ID, connection data and start and stop offsets, which is what a post-processor uses to
line them up. Do not hand these files to a video player or to end users.

If the product needs both a watchable file and per-stream media, record **two archives at the
same time**. Each simultaneous archive of a session needs its own unique tag when it starts.

## Starting: Automatic or From Your Server

- **Server-started.** Your server starts and stops the archive, normally from a user action
  such as a record button. You choose output mode, layout, resolution, audio-only or video-only,
  and which streams are included. This is the default choice.
- **Automatic.** Set when the session is created. Recording begins when the first client
  connects. It is always composed, with audio and video, and your server cannot stop it. It
  ends 60 seconds after the last client disconnects, or 60 minutes after the last client stops
  publishing.

Use automatic archiving only when every session of that kind must be recorded. It bills every
session, including short pre-call and connectivity tests, so never turn it on for those. Do not
reuse a session ID that is automatically archived.

A start can be refused for three different reasons: nobody is connected to the session yet,
the session is relayed, or the session is already being recorded. Tell them apart from the error
the server receives and give each its own message. Reporting every refusal as "already
recording" hides the two that need fixing.

Stopping must work from any server instance and after a restart. Find the running archive by
its session, or keep the archive ID in storage every instance shares, never only in one
process's memory.

By default every stream is included. With manual stream selection, your server adds and removes
streams during the recording and chooses audio, video or both for each one.

## Layout Selection (Composed Only)

A composed archive arranges streams with a layout. Individual-stream archives have none.

| Layout | What it does | What it needs |
|---|---|---|
| Best fit (default) | A grid that grows with the number of streams, up to 16 | Nothing. Layout classes are ignored |
| Picture-in-picture | One full-size stream with a second in the corner. Only two streams are visible | One stream marked as the full-size one |
| Vertical presentation | One large stream with smaller ones down the side | One stream marked as the focus |
| Horizontal presentation | One large stream with smaller ones along the bottom | One stream marked as the focus |
| Custom | Your own CSS stylesheet positions streams by class | Classes on streams that match the stylesheet |

Rules that decide whether the layout looks right:

- **A layout other than best fit does nothing useful until streams carry layout classes.**
  Classes are set server-side: as the initial class list in a client's token, or changed later
  for a live stream. Picking a presentation layout and assigning no classes is the usual defect.
- **For screen sharing, keep best fit and add a screen-share layout.** While a screen is
  shared, the archive switches to that layout with the screen in the main position, and returns
  to best fit when sharing ends. This needs no layout classes. The main layout must be best fit
  for this option to be accepted.
- **The layout can be changed while recording.** A speaker or presenter change is a server call
  that updates the layout or the stream classes, not a new archive.
- **Resolution is fixed at start.** The default is standard-definition landscape (640x480).
  Choose HD or a portrait size when the archive starts. Portrait suits sessions that are mostly
  mobile cameras. Streams whose shape differs from their slot are letterboxed.
- When more streams are published than the layout can show, streams with layout classes and
  screen shares are placed first.

## Archive Lifecycle States

| Status | Meaning |
|---|---|
| `started` | Recording, with at least one stream published |
| `paused` | Nothing is being recorded, because no client is publishing. Recording resumes when someone publishes |
| `stopped` | Recording has ended. The file is not ready yet |
| `uploaded` | The file is in your configured storage target |
| `available` | The file can be downloaded from Vonage cloud storage |
| `expired` | The file was in Vonage cloud storage and its 72 hours have passed |
| `failed` | The recording failed, or the upload failed and fallback to Vonage storage is turned off |

What follows from the states:

- **`stopped` is not the end.** A recording is finished for your application at `uploaded` or
  `available`, or at `failed`. Wait for one of those three.
- **Which success state you get depends on storage.** With an upload target, expect `uploaded`,
  and read the file from your own storage. Without one, or when upload fails and fallback is on,
  expect `available` with a download link.
- **`paused` is not something your code does.** There is no pause call. It happens when nobody
  is publishing, and it ends on its own.
- **An archive can stop without your stop call.** It stops 60 seconds after the last client
  disconnects, after 60 minutes with nobody publishing, at 4 hours of recorded time, and at 12
  hours in total including paused time. The stop reason in the status says which. A stop call
  on an archive that has already stopped is an error to handle, not a crash.
- **Server rotation ends an archive in progress.** Automatic archives restart on their own.
  Server-started ones must be restarted by your server (`vonage-video-api-reconnection`).
- For a session longer than 4 hours, start the next archive before the current one ends, or use
  automatic archiving, which rolls over to a new file. The result is several archives for one
  session, ordered by creation time.

## Completion Is a Webhook

The stop call returns as soon as recording ends, with status `stopped`. The file comes later.
Vonage reports each status change by sending an HTTP POST with a JSON body to the registered
callback URL.

Build the server side around that:

1. When the archive starts, store the **archive ID** with your own record of the call (room,
   meeting, owner). The archive ID is the only stable key.
2. Expose the callback endpoint. Read the archive ID and status from the body, find your
   record, and update it.
3. Make the handler safe to run twice and in any order. For a very small archive, `uploaded`
   can arrive before `stopped`. Never move a record backwards from a finished state.
4. Answer the callback quickly and do slow work (post-processing, notifications) afterwards.
5. Show the recording to users only when your record says `uploaded` or `available`.

Rules for the file itself:

- **Do not store the download link.** A link to Vonage cloud storage is pre-signed and expires
  after about 10 minutes. Store the archive ID, and ask for the archive again when a user wants
  the file, which returns a fresh link.
- The link is only present when the status is `available`. With your own storage target there
  is no link: the file is in your bucket or container, under the project and archive ID.
- **Do not wait in the request that stopped the archive.** No sleep, no loop until the file
  appears. Return, and let the callback continue the work.
- Polling the archive by ID is a fallback, for local development where no public callback URL
  exists, or as a reconciliation job for callbacks that were missed.

## Client Side

Every client in the session receives an event when an archive starts and when it stops,
including clients that connect while recording is already in progress.

- **Drive the recording indicator from those events**, on every client. Do not drive it from
  the button press: other participants never pressed it, and the start call may have failed.
- The record control sends a request to **your server**, which checks that this user may
  record and then starts the archive. Clients hold no credentials that can start one. The
  request names the call in your application's own terms (the room or meeting), and the server
  looks up the session and the archive. A server that acts on a session ID or archive ID sent by
  a client lets any signed-in user record or stop someone else's call.
- When two archives can run at once, keep the IDs of the running ones and clear the indicator
  only when none is left. The first stop event does not mean recording has ended.
- Clear the indicator on a terminal disconnect, with the rest of the base skill's teardown.
- Telling participants they are being recorded is usually a legal requirement. The indicator
  is part of the feature, not decoration.

## Workflow

1. Find how the session is created and confirm it is routed. Fix that first if it is not.
2. Decide output mode, automatic or server-started, and where files are stored.
3. Add server endpoints to start and stop, behind your own authorization. Store the archive ID.
4. Add the status callback endpoint and register its URL in the account.
5. For composed archives, choose the layout, and assign stream classes if it is not best fit.
6. Wire the client: the control calls your server, and the indicator follows archive events.
7. Add the "recording ready" path from the callback, and a way to get a fresh download link or
   read from your own storage.
8. Record one real call and watch the archive reach `uploaded` or `available`. Tests with a
   mocked SDK cannot show that the session is routed, that a client was connected, or where the
   file went, so report recording as unverified until this has run.

## Scope

Recording a session and learning when the file is ready. Follow the base skill's *Scoping the
Implementation* rule for everything around it: a record button does not imply a recordings
library, a player, transcoding, sharing links or retention rules unless asked. Live streaming
broadcasts, live captions and post-call transcription are separate features.

## Mistakes to Avoid

- **Archiving a relayed session.** The start call fails. Create the session as routed.
- **Treating the start or stop response as the recording.** It carries an ID and a status. The
  file arrives later, reported by webhook.
- **Blocking or polling in the stop request** until the file exists, instead of handling the
  status callback.
- **Treating `stopped` as ready**, and showing users a recording that cannot be opened yet.
- **Storing the download link** instead of the archive ID. The link expires within minutes and
  the file in Vonage storage within 72 hours.
- **Handling only `available`** when the account has an upload target, where the success state
  is `uploaded` and there is no link. Or the reverse.
- **Starting or stopping archives from the client**, or putting server credentials in the
  client to do it.
- **Choosing a presentation or picture-in-picture layout without assigning layout classes.**
- **Choosing individual-stream output for something people will watch directly.**
- **Turning on automatic archiving for every session**, including pre-call tests, and paying
  for all of them.
- **Showing the recording indicator from local button state** rather than archive events.
- **Starting a new archive to change the layout**, instead of updating the layout of the one
  that is running.
- **Starting the archive when someone joins or when a token is issued**, rather than from the
  record control. Every call is then recorded and billed, and a failed start delays joining.
- **Reporting every failed start as "already recording"**, when nobody was connected or the
  session is relayed.
- **Keeping the running archive's ID in one server process**, so another instance, or the same
  one after a restart, cannot stop it.
- **Calling recording done after mocked tests only**, with the callback URL and storage target
  never set in the account.

## Gotchas

- An archive in which nothing was ever published produces a 0-byte file.
- Streams published after the recording limit is reached are not recorded, and nothing reports
  it at the time.
- Only one archive per session runs at a time unless each one is started with its own tag.
- A server SDK's option types can lag behind the REST API (the tag for simultaneous archives is
  one example). Check the SDK version first. If the option is missing, extend the option type or
  call the REST endpoint with the same credentials. Do not switch SDK or platform for it.
- Starting, stopping and starting again in one call gives two archives and two files, not one.
- The archive created time in a callback is when the start call was made. Recording itself
  begins when the first stream is published, so the two can differ.
- If upload to your storage fails and fallback is on, the file lands in Vonage cloud storage as
  `available`. Handle that state even when a storage target is configured, or turn fallback off
  and handle `failed`.
- In a composed archive, a stream's video can begin slightly after its audio, showing black
  until it starts.
