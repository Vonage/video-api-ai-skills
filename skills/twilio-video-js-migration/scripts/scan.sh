#!/usr/bin/env bash
# Read-only Twilio Video usage scanner for the twilio-video-js-migration skill.
# Usage: bash scripts/scan.sh [TARGET]   (TARGET defaults to the current directory)
# Needs ripgrep (rg). Respects .gitignore and skips Markdown, lockfiles, and build output.
# Exits nonzero if rg fails, so an incomplete inventory is never reported as "(none)".
set -u

command -v rg >/dev/null 2>&1 || { echo "SCAN ERROR: ripgrep (rg) is required" >&2; exit 127; }
cd "${1:-.}" || { echo "SCAN ERROR: cannot enter target '${1:-.}'" >&2; exit 1; }

Q='["\x27\x60]' # any quote or backtick
IMPORT="require\(\s*${Q}twilio(-video)?${Q}\s*\)|from\s+${Q}twilio(-video)?${Q}|Twilio\.Video|sdk\.twilio\.com"

scan() { # scan GROUP rg-args... ; rg exits 1 for no match and >1 for errors
  printf '\n### %s\n' "$1"; shift
  rg --sort path -n --no-heading --color=never --max-columns 220 --max-columns-preview \
    -g '!**/{node_modules,dist,build,coverage}/**' -g '!*.{min.js,map,md}' \
    -g '!{package-lock.json,yarn.lock,pnpm-lock.yaml}' "$@" .
  local rc=$?
  case $rc in 0) ;; 1) echo '(none)' ;; *) echo "SCAN ERROR (rg exit $rc): inventory incomplete" >&2; exit "$rc" ;; esac
}

scan DEPS      -e "\"(twilio-video|twilio|@twilio/[a-z-]+)\"\s*:|${IMPORT}|import\(\s*${Q}twilio-video|media\.twiliocdn\.com|twilio-video(\.min)?\.js"
scan CONNECT   -e "\b(Video\.)?connect\(\s*[\w.\$\"\x27\x60]*[Tt]oken|\bname\s*:\s*\w*[Rr]oom\w*|\.name\s*=\s*\w*[Rr]oom\w*"
scan SUPPORT   -e "\bisSupported\b|Logger\.getLogger|\bTwilioError\b"
scan LOCAL     -e "\b(createLocalTracks|createLocalAudioTrack|createLocalVideoTrack)\s*\(|new\s+(Video\.)?Local(Audio|Video)Track\s*\(|\b(un)?publishTracks?\s*\(|\blocalParticipant\b|\.(audioTracks|videoTracks|dataTracks)\b|\.mediaStreamTrack\b|\.(enable|disable|restart)\s*\(|\bisEnabled\b|[Tt]rack\w*\.stop\s*\("
scan REMOTE    -e "\.participants\b|\.tracks\.forEach|\.(on|once|off|addListener|removeListener)\(\s*${Q}(participantConnected|participantDisconnected|participantReconnecting|participantReconnected|trackSubscribed|trackUnsubscribed|trackPublished|trackUnpublished|trackSubscriptionFailed|trackEnabled|trackDisabled|trackStarted|trackStopped|trackDimensionsChanged|subscribed|unsubscribed|started|stopped|enabled|disabled)${Q}"
scan RENDER    -e "\.(attach|detach)\s*\("
scan LIFECYCLE -e "\b\w*[Rr]oom\w*\.disconnect\s*\(|\.(on|once)\(\s*${Q}(disconnected|reconnecting|reconnected)${Q}"
scan GAP       -e "LocalDataTrack|[Dd]ataTrack\w*\.send|\.on\(\s*${Q}(message|trackMessage)${Q}|networkQuality\w*|dominantSpeaker\w*|bandwidthProfile|clientTrackSwitchOffControl|contentPreferencesMode|maxSubscriptionBitrate|renderDimensions|trackSwitchOffMode|\.setPriority\s*\(|\.switch(On|Off)\s*\(|\bisSwitchedOff\b|setContentPreferences|renderHint|preferred(Audio|Video)Codecs|maxAudioBitrate|maxVideoBitrate|addProcessor|removeProcessor|VideoProcessor|noiseCancellation|automaticSubscription|\.getStats\s*\(|\b\w+\._signaling\b|recordingRules|\bcompositions?\b|statusCallback|\.video\.(v1\.)?(rooms|recordings|compositions|compositionHooks)"
scan TOKEN     -e "\bAccessToken\b|\bVideoGrant\b|\btoJwt\s*\(|\bTWILIO_[A-Z_]+\b|new\s+Twilio\s*\(|require\(\s*${Q}twilio${Q}\s*\)\s*\("
scan DOMAINS   -e "twilio\.com|twiliocdn\.com|twil\.io|[Cc]ontent-[Ss]ecurity-[Pp]olicy|connect-src|media-src"
scan FILES     -l -e "$IMPORT"
