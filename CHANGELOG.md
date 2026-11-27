# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html). See [Versioning](README.md#versioning)
for what counts as a major, minor or patch change.

## [Unreleased]

## [1.0.0] - 2026-11-26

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

[Unreleased]: https://github.com/Vonage/video-api-ai-skills/compare/v1.0.0...HEAD
[1.0.0]: https://github.com/Vonage/video-api-ai-skills/releases/tag/v1.0.0
