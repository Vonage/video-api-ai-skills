---
name: vonage-video-api-signaling
description: Covers in-session messaging in Vonage Video — broadcasting and targeting signals, message types, distinguishing your own echoed messages, and delivery during reconnection. Use when adding chat, reactions, or custom control messages to a Vonage Video application.
metadata:
  author: vonage-devrel
  version: "1.0.0"
  product: video
  docs: https://developer.vonage.com/en/video/overview
---
# Vonage Video — Signaling

> Assumes the session, publisher and subscriber model from the `vonage-video-api` base skill.

## Conceptual Model

Signaling sends small text payloads between participants over the existing session. It is the
mechanism for chat, reactions, and custom application control messages — anything that is not
audio or video.

A signal carries a **type** and a **string payload**. The type is your own namespace: receivers
filter on it to route messages. Define distinct types for distinct purposes rather than
overloading one type with an encoded discriminator.

A signal is **broadcast to the whole session by default**, including back to the sender. To
address one participant, target their connection specifically.

Signaling requires only a connected session. It does not require a publisher, so it keeps
working for participants who have not enabled their camera or microphone.

## The Echo Rule

Your own broadcast signals come back to you. This is deliberate — it gives every participant a
single consistent ordering of messages — but it means you must not optimistically append your
own message locally *and* append it again on receipt, or every message you send appears twice.

Determine whether a received signal is your own by **comparing the signal's sender connection
against your own session connection**. Do not compare display names, which are not unique, and
do not rely on send-ordering assumptions.

## Workflow

1. Confirm the session is connected. Signals sent before connection completes are lost.
2. Register a receive handler for the signal types your application uses.
3. To send, provide a type and a string payload; supply a target connection for a private
   message or omit it to broadcast.
4. On receipt, filter by type, determine whether it is your own via connection comparison, then
   render it.
5. Trim and validate payloads before sending — reject empty messages rather than broadcasting
   whitespace.

## Delivery and Reconnection

Signals are subject to a size limit and a rate limit; a large payload must be sent by reference
(a URL or identifier the receiver fetches) rather than inline.

A signal sent while the session is transiently reconnecting may not be delivered. Where the
platform offers a retry-after-reconnect option, use it for messages that must survive an
interruption, such as chat. Do not use it for time-sensitive control messages, where a late
delivery is worse than none.

On a terminal disconnect, clear or freeze the message UI in line with the base skill's teardown
rules; do not leave a composer active for a session that no longer exists.

## Scope

Messaging only. Follow the base skill's *Scoping the Implementation* rule for everything
around it: a chat feature does not imply persistence, read receipts, typing indicators or
a delivery-retry queue of your own unless asked. Use the platform's retry option rather
than building one.

## Mistakes to Avoid

- **Duplicating your own messages** by appending locally and again on echo, instead of
  detecting your own signals via connection comparison.
- **Identifying the sender by display name** rather than connection identity.
- **Sending before the session is connected**, silently losing the message.
- **Sending large payloads inline** rather than by reference, exceeding the size limit.
- Ignoring the retry-after-reconnect option for chat messages that should survive an
  interruption.
- Overloading a single signal type for every message purpose, forcing receivers to parse
  payloads to decide what a message is.

## Gotchas

- Signaling is not persistent. Participants who join later receive nothing that was sent
  before they joined — persist chat history server-side if it must be durable.
- Delivery is best-effort within the session; treat signaling as a real-time channel, not a
  guaranteed message queue.
