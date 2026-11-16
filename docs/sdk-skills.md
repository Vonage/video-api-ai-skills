# Vonage SDK skills

General Vonage Video SDK usage: the conceptual model, lifecycle, and the failure modes AI tools
most often produce. `vonage-video` is the base skill; every other `vonage-video-*` skill assumes it.

Rule for this group: **no code, package names or method signatures.** If a sentence would change
depending on the SDK language, it does not belong in a skill here — point the agent at the SDK
documentation instead.

Exception: account and setup tooling that is the same for every SDK language, such as Vonage
Dashboard steps and Vonage CLI commands, may appear in setup skills like
`vonage-video-account-setup`.
