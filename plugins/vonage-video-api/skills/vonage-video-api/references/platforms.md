# Platforms: Vonage Video and OpenTok

How to tell which platform a project is on, and what differs between the two. Everything not listed
here (sessions, publishers, subscribers, events, reconnection, signaling, statistics) is the same on both.

Last verified on 2026-11-21 against the public npm, PyPI, RubyGems, Packagist, NuGet, Maven Central and
CocoaPods registries.

## Signals, strongest first

| Signal | Vonage Video | OpenTok |
|---|---|---|
| Project identifier | Application ID: a UUID | API key: digits only |
| Server secret | Private key: a PEM file, or a path to one | API secret: a string |
| Credential variable names | Usually contain `APPLICATION_ID` and `PRIVATE_KEY` | Usually contain `API_KEY` and `API_SECRET`, often prefixed `OPENTOK_` or `TOKBOX_` |
| Server SDK constructed with (the package name alone does not decide; see Server SDKs) | Application ID + private key | API key + API secret |
| Token claims (decode the middle part of a JWT; never print the token) | `application_id` | `iss` set to the API key, `ist` set to `project`. Tokens starting `T1==` are an older OpenTok format. |
| REST calls | `video.api.vonage.com`, `Authorization: Bearer` JWT signed with the private key | `api.opentok.com`, `X-OPENTOK-AUTH` JWT signed with the API secret |
| Account | Vonage Dashboard: applications | OpenTok (TokBox) account portal: projects |

Variable names are only a hint: a project can store an Application ID in a variable called `API_KEY`.
When the name and the value's shape disagree, the shape wins. Check the shape from config files the
project commits (examples, defaults, docs), never by opening `.env` files or secret stores.

## Server SDKs

| Language | Vonage Video | OpenTok |
|---|---|---|
| Node.js | `@vonage/video` (also through `@vonage/server-sdk`) | `opentok` |
| Python | `vonage` (includes `vonage-video-api`) | `opentok` |
| Java | `com.vonage:server-sdk` | `com.tokbox:opentok-server-sdk` |
| PHP | `vonage/video` | `opentok/opentok` |
| Ruby | `vonage` | `opentok` |
| .NET | `Vonage` | `OpenTok` |

What the server SDK is **constructed with** is the strongest code signal: it decides which credentials the
server holds and how it signs tokens. The package name alone is not enough: the Node.js `opentok` package
(2.21.0 and later) also runs on Vonage Video when it is given an Application ID and a private key, and then
calls the Vonage Video API and issues Vonage tokens. `new OpenTok(VONAGE_APPLICATION_ID, VONAGE_PRIVATE_KEY)`
is a Vonage Video project. A project with both a Vonage Video API Server SDK and OpenTok credentials is mid-migration or
broken; ask the user which one issues the tokens the clients use.

## Client SDKs

| Platform | Vonage Video package | OpenTok package |
|---|---|---|
| Web | `@vonage/client-sdk-video` | `@opentok/client`, or the `static.opentok.com` script |
| iOS | `VonageClientSDKVideo` (CocoaPods) | `OTXCFramework` (CocoaPods; the older `OpenTok` pod stopped at 2.24.3) |
| Android | `com.vonage:client-sdk-video` | `com.opentok.android:opentok-android-sdk` |
| React Native | `@vonage/client-sdk-video-react-native` | `opentok-react-native` |

**The client package does not decide the platform.** On the web, `@opentok/client` and
`@vonage/client-sdk-video` are published in step with the same build (identical at 2.36.0), and the
session takes the API key or the Application ID in the same argument. Decide from the credentials and the
server SDK. Do not swap a client package as part of an unrelated task.

## Companion libraries

| Library | Vonage Video | OpenTok |
|---|---|---|
| Pre-call network test (web) | `@vonage/video-client-network-test`, configured with `applicationId` | `opentok-network-test-js`, configured with `apiKey` |

Both are at 5.x and need client SDK 2.35 or later. They are separate packages with different
configuration fields, not one package under two names.

## Documentation

| Topic | Vonage Video | OpenTok |
|---|---|---|
| Client SDK behaviour | developer.vonage.com | developer.vonage.com first; tokbox.com/developer when it is not covered |
| Server SDK, tokens, session creation | developer.vonage.com and the Vonage Video API Server SDK README | The OpenTok server SDK README and tokbox.com/developer |
| REST API | developer.vonage.com Video API reference | tokbox.com/developer REST reference |
| Credentials and account | `vonage-video-api-account-setup` | `opentok-credentials` |
