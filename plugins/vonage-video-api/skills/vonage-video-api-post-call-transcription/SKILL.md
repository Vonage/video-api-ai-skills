---
name: vonage-video-api-post-call-transcription
description: Covers post-call transcription of a Vonage Video session — a transcript and optional AI summary produced from an individual-stream archive after the call ends, its own status lifecycle, the result format, and matching transcript channels to participants. Use when adding call transcripts, meeting notes, summaries or searchable call records to a Vonage Video or OpenTok application. For text shown during the call, that is live captions, not this.
metadata:
  author: vonage-devrel
  version: "1.0.0"
  product: video
  docs: https://developer.vonage.com/en/video/guides/transcription
---
# Vonage Video — Post-Call Transcription

> Assumes the session, publisher and subscriber model from the `vonage-video-api` base skill, and
> the archive model from `vonage-video-api-archiving`.

## Conceptual Model

Post-call transcription is **an option on an archive**, not a feature of its own. You ask for
it when the archive starts. After the archive finishes, Vonage transcribes the recorded audio
and delivers a transcript file. An AI-written summary can be included.

Three things follow:

- **No archive, no transcript.** Everything in `vonage-video-api-archiving` applies first: a
  routed session, a server-side start with the project's credentials, a status webhook.
- **It cannot be added afterwards.** An archive started without transcription cannot be
  transcribed later by this feature.
- **Nothing appears during the call.** The transcript exists only after the recording ends and
  processing completes. Text on screen while people talk is **live captions**, a different
  feature with a different API. Ask which one the user means when "transcription" is unclear.

## Prerequisites

1. Everything archiving needs: a routed session, not end-to-end encrypted, a registered status
   callback URL.
2. **The archive uses individual-stream output.** Transcription is not available for composed
   archives.
3. **The archive records audio.** A video-only archive has nothing to transcribe.
4. The archive is **not an encrypted archive**. The two are not compatible.
5. The **spoken language** is known. The default is US English. Any other language must be set
   when the archive starts, as one primary language code for the whole transcript.
6. The server can set the option. Transcription was added to the REST API first, and server SDK
   support came later. Check the project's server SDK version for the option. If it is missing,
   call the start-archive REST endpoint directly with the project's existing credentials. Do not
   switch server SDK or platform for this.

## Combining With a Watchable Recording

Individual-stream output is not directly playable. A product that wants both a recording people
can watch and a transcript needs **two archives of the same session, running at the same time**:
a composed one for viewing, and an individual-stream one with transcription. Each is started
with its own unique tag.

The same applies to **automatically archived sessions**. An automatic archive is composed and
is never transcribed. Start a second, tagged, individual-stream archive with transcription from
your server.

If only the transcript is wanted, the individual-stream archive can be audio-only.

Users see the two archives either as **two features** or as **one recording**. Keep the model
the product already has. Do not split one record control into two, or merge two into one,
without asking.

- **Two features.** Recording and transcription each have their own control, state and
  indicator. Track each archive by its ID, and let a stop event clear only the state of the
  archive it names. A failed start affects only that feature. This is the simpler design:
  nothing has to be coordinated, and a transcription that cannot start never blocks a recording.
- **One recording.** One record action starts both, usually because the product made its
  transcript from its single recording. Stop both from that same control, and keep the recording
  indicator on until both have stopped. Start the composed archive first: if it fails, start
  nothing else and report the failure. If only the transcription start fails, keep recording and
  tell the user this call will have no transcript. Transcription can fail to start for reasons
  that do not go away, such as region availability or an encrypted archive, and undoing the
  recording each time would make recording impossible.

With an automatic archive, only the transcription start can fail, and the recording continues
either way.

## Transcription Has Its Own Status

The archive's status and the transcription's status are separate. The transcription status sits
inside the archive's data:

| Transcription status | Meaning |
|---|---|
| `requested` | Asked for when the archive started. Nothing has been transcribed yet |
| `started` | Transcription is in progress, after the recording ended |
| `available` | The transcript can be downloaded from Vonage, through a link |
| `uploaded` | The transcript is in your configured storage target, as a ZIP in the archive's folder |
| `failed` | Transcription failed. A reason is given |

- **An archive that is `uploaded` or `available` does not mean the transcript is ready.**
  Transcription finishes later than the recording. Check the transcription status, not the
  archive status.
- **Completion arrives on the archive status webhook**, the same callback URL that archiving
  uses. The callback body carries the transcription data. Polling the archive by ID is the
  fallback.
- **The recording can succeed while the transcription fails.** Store and show the two
  separately, so a failed transcript does not hide a good recording.
- Upload, retry and fallback work as they do for the archive file. With a storage target,
  expect `uploaded` and read the ZIP from your storage. Otherwise expect `available` and a link.
- **Do not store the download link.** It is short-lived and needs no authentication, so anyone
  holding it can read the transcript until it expires. Download the file to your server when
  the callback arrives, or ask for the archive again to get a fresh link. Never send the link
  to a client.

## The Result

The transcript is delivered as a **ZIP file containing one JSON document**. It holds:

- **Segments** of transcribed text, each with a plain and a punctuated form, a confidence
  score, the audio channel it came from, and word-level timings in milliseconds from the start
  of the transcription.
- **Channel metadata**, which gives the stream ID behind each channel number.
- **Confidence and reliability scores**, for the whole transcript and for each channel.
- **A summary**, only when one was requested at start.

Each published audio stream is one channel. The transcript has no participant names.

## Identifying Speakers

A segment gives a channel number. The channel metadata gives a stream ID. Your application has
to supply the person:

1. Put a user identifier in each client's **connection data** when the server creates the
   token.
2. Record **stream ID → connection → user** on your server while the call runs, from session
   monitoring callbacks or from what your server already knows about who joined.
3. When the transcript arrives, map channel → stream ID → user.

Collect this mapping **during the call**. After the session ends, stream IDs can no longer be
looked up. A participant who reconnects or republishes gets a new stream ID, so one person can
be several channels: merge them by user. A screen share with audio is its own channel.

## Workflow

1. Confirm the archiving prerequisites, and that the archive uses individual-stream output with
   audio.
2. Decide the language and whether a summary is wanted. Decide whether a second, composed
   archive is needed for viewing.
3. Start the archive from the server with transcription turned on. Store the archive ID and
   that a transcript was requested.
4. Record the stream-to-user mapping during the call.
5. In the status callback handler, read the transcription status as well as the archive status.
   On `available` or `uploaded`, fetch the ZIP, read the JSON, and store what the product needs.
6. Map channels to users, then build the output: a readable transcript ordered by word or
   segment time, notes, or a search index.

## Limits

- A transcript covers at most **120 minutes**. For longer calls, plan consecutive archives, each
  with its own transcript.
- Up to **50 streams** are transcribed.
- **One primary language per archive.** A mixed-language call is transcribed as that language.
- Transcription is billed per minute, in addition to the individual-stream archive. Turn it on
  for the calls that need it, not for every archive.
- Availability depends on the project's **regional media zone**. Outside the US and the EU it
  may need to be arranged with Vonage. Check before promising the feature for a regulated
  deployment.

## Scope

Requesting a transcript and receiving it. Follow the base skill's *Scoping the Implementation*
rule for everything around it: a transcript does not imply a viewer, search, translation,
speaker analytics, or your own summarisation with another model unless asked. Use the built-in
summary option before building one.

## Mistakes to Avoid

- **Asking for transcription on a composed archive**, or expecting one from an automatic
  archive.
- **Treating it as live captions**, and looking for transcript events in the client during the
  call.
- **Trying to transcribe an archive that has already been recorded** without the option.
- **Reading the archive status as the transcription status**, and fetching a transcript that
  does not exist yet.
- **Waiting in a request** for the transcript instead of handling the status callback.
- **Leaving the language at its default** for a call that is not in US English.
- **Using stream IDs or channel numbers as speaker names**, or assuming channel order matches
  join order.
- **Building the stream-to-user mapping after the call**, when it can no longer be looked up.
- **Storing or forwarding the download link**, rather than fetching the file server-side.
- **Sending the raw transcript JSON to the client** when the product needs a readable
  transcript.
- **Replacing the composed recording with an individual-stream one** to get a transcript, and
  losing the watchable file. Run both.
- **Turning transcription on for every archive** when only some calls need it. It is billed per
  minute, so keep the condition the product had.
- **Calling it done after mocked tests only.** Report it as unverified until one real transcript
  has arrived and its speakers were matched to the right people.

## Gotchas

- Confidence scores are estimates per word, segment and channel. Show low-confidence text as
  uncertain rather than dropping it without saying so.
- Transcripts and summaries hold everything that was said. Apply the same access control,
  retention and consent as for the recording itself.
- The summary is generated by AI. Label it as such where users read it.
