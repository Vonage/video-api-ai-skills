---
name: vonage-video-api-screenshare
description: Covers screen sharing in a Vonage Video session — the separate screen publisher, capture configuration, content hints, and restoring the camera afterwards. Use when adding screen, window, or document sharing to a Vonage Video application.
metadata:
  author: vonage-devrel
  version: "1.0.0"
  product: video
  docs: https://developer.vonage.com/en/video/overview
---
# Vonage Video — Screen Sharing

> Assumes the session, publisher and subscriber model from the `vonage-video-api` base skill.

## Conceptual Model

Screen sharing is **not a property toggled on the camera publisher**. It is a separate
publisher configured with a screen video type, fed by a screen capture source rather than a
camera. Sharing your screen therefore means running a publisher swap:

1. Stop publishing the camera.
2. Start publishing a screen-configured publisher backed by a capture source.
3. When sharing ends, stop the screen publisher and **republish the camera**.

Forgetting step 3 is the defining defect of this feature — the participant silently stops
appearing on camera after they finish sharing.

## Capture Configuration

A screen publisher declares two things beyond an ordinary publisher:

- **Video type: screen.** This tells the platform the source is a screen rather than a camera,
  which affects how the media is treated end to end.
- **Content hint.** Declare whether the shared surface is primarily static text/detail or
  primarily motion. The encoder trades sharpness against frame rate based on this hint;
  choosing wrongly makes shared documents blurry or shared video stutter.

If you supply a custom capture source, it must report **real capture settings** — actual
dimensions, frame rate, and row stride — from the moment it is queried, not placeholder or
zero values filled in after the first frame arrives. A source reporting zero dimensions
produces a stream that negotiates incorrectly.

Cap output dimensions to a sensible maximum and keep pixel dimensions evenly aligned. Very
large or oddly aligned surfaces waste bandwidth and can fail to encode.

## Workflow

1. Confirm the session is connected and the camera publisher is active.
2. Acquire the screen capture source. On most platforms this triggers a system permission or
   picker the user must accept — treat refusal as a normal outcome, not an error state.
3. Stop the camera publisher.
4. Publish the screen publisher with the screen video type and an appropriate content hint.
5. Hide the local self-view of the shared surface while capturing. Rendering a view that is
   itself part of the captured surface produces infinite visual recursion.
6. On stop — whether user-initiated or system-initiated — stop the screen publisher and
   republish the camera.

## Error Recovery

- If publishing the screen publisher fails, **restore the previous publisher and state**. Do
  not leave the participant publishing nothing because the swap failed halfway.
- Screen sharing can be terminated by the operating system rather than by your UI. Handle the
  external-stop path with the same restore logic as the in-app path; do not assume your own
  button is the only way sharing ends.
- On a terminal session disconnect while sharing, tear down the screen publisher and capture
  source as part of normal teardown, and reset sharing state.

## Scope

The screen publisher and the return to camera. Follow the base skill's *Scoping the
Implementation* rule for everything around it: annotation, recording and remote control
are separate features, not part of sharing a screen.

## Mistakes to Avoid

- **Treating screen share as a flag on the camera publisher** rather than a separate publisher.
- **Never republishing the camera** after sharing stops, leaving the participant invisible.
- **Reporting placeholder or zero capture dimensions** until the first frame arrives.
- **Handling only the in-app stop path**, ignoring system-initiated termination.
- **No rollback when the publisher swap fails**, leaving the participant publishing nothing.
- **Rendering the local preview of a captured surface that contains that preview**, causing
  recursive display.
- Omitting the content hint, so shared text is encoded as though it were motion video.

## Gotchas

- Sharing the entire screen means other participants see your view of them echoed back. This
  is inherent to whole-screen capture — share a specific window or document surface when the
  echo matters.
- Screen capture permission is separate from camera and microphone permission, and is
  typically requested at first use rather than at app launch.
