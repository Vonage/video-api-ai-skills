---
name: vonage-video-api-quality
description: Covers media quality monitoring in Vonage Video — polling media statistics, deriving packet loss and bitrate from cumulative counters, and stopping polling correctly on disconnect. Use when adding network quality indicators, diagnostics, or adaptive behaviour to a Vonage Video application.
metadata:
  author: vonage-devrel
  version: "0.1.0"
  product: video
  docs: https://developer.vonage.com/en/video/overview
---
# Vonage Video — Media Quality Monitoring

> Assumes the session, publisher and subscriber model from the `vonage-video-api` base skill.

## Conceptual Model

Media statistics are reported **per stream**, not per session. A publisher reports outbound
statistics; each subscriber reports inbound statistics for the remote stream it renders. A
session-wide quality figure is something you derive by aggregating across streams — the API
does not hand you one.

Statistics are delivered on request rather than pushed continuously. You poll on an interval,
and the response arrives asynchronously through a reporting callback rather than as a return
value.

Poll roughly **once per second**. Faster polling adds cost without adding signal, because the
underlying counters update on their own cadence.

## Counters Are Cumulative — Always Take Deltas

This is the central correctness point. Packet and byte counters are **cumulative totals since
the stream began**, not per-interval values. Reading them directly produces a number that
only ever rises and is meaningless as a current-quality indicator.

Every derived metric is a delta between two consecutive samples:

- **Packet loss rate** = packets lost in this interval ÷ total packets expected in this
  interval. Both terms are differences from the previous sample, never raw totals.
- **Bitrate** = (bytes now − bytes previously) ÷ elapsed time between the samples, scaled to
  your display unit.

Store the previous sample per stream. Discard the first sample — with nothing to compare
against, it cannot produce a rate. Guard against a zero or negative interval before dividing.

## Lifecycle — Stop the Timer

A statistics poller is a timer started during the session, and the base skill's teardown rules
apply to it in full. It must be stopped:

- when the individual subscriber it monitors is removed, **and**
- on **terminal session disconnect**

Stopping it only in subscriber cleanup is the most common defect in this feature: after the
session ends, the timer keeps firing against a released stream, wasting work and often logging
errors indefinitely. Stop polling in the terminal disconnect path as well, and clear the stored
previous samples so a subsequent session starts clean.

During a **transient** reconnection, keep the poller running but expect gaps or flat counters.
Do not interpret a reconnection gap as total packet loss and do not tear the poller down.

## Workflow

1. Once a subscriber is active, start a per-stream poller on a ~1s interval.
2. On each tick, request the statistics report; handle the response in the reporting callback.
3. Locate the inbound entries for the stream, compute deltas against the stored previous
   sample, then store the current sample.
4. Present what the task actually asked for. A diagnostic ask — "was it their network or
   ours?" — wants the derived numbers, and hiding them behind a badge throws away the
   answer. An end-user indicator wants the opposite: a small number of coarse states, good,
   degraded, poor. Build whichever was asked for, not both.
5. Stop the poller and clear stored samples on subscriber removal **and** on terminal
   disconnect.

## Scope

Statistics only. Follow the base skill's *Scoping the Implementation* rule for everything
around them: a task asking for numbers does not also need a quality-badge UI, an
aggregate session score, or per-publisher stats nothing displays. The one thing never to
drop is stopping the poller — see below.

## Mistakes to Avoid

- **Never stopping the poller on terminal disconnect**, only on subscriber cleanup, leaving it
  polling a released stream forever. This is the single most common defect here.
- **Reporting cumulative counters as current values** instead of computing deltas.
- **Dividing by a zero or missing interval** on the first sample, or emitting a bogus first
  reading instead of discarding it.
- **Assuming one statistics object for the whole session** rather than per-stream reports.
- Treating a transient reconnection gap as catastrophic packet loss.
- Polling far more often than once per second in the belief it yields finer resolution.

## Gotchas

- Statistics are diagnostic, not billing-grade. Use them for indicators and adaptation, not as
  an authoritative record.
- Inbound and outbound statistics answer different questions. Poor inbound quality for one
  subscriber points at that remote participant's uplink or your downlink — not at your own
  publisher.
- A quality indicator is only actionable if it distinguishes "your connection" from "their
  connection". Aggregating everything into one figure hides the cause.

