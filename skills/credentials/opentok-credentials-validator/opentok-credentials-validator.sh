#!/usr/bin/env bash
#
# OpenTok Video credentials validator
# ---------------------------------------------
# Validates, in order:
#   1. API key + secret
#   2. Session ID 
#   3. OpenTok token
#
# Requirements: bash, curl, openssl
#
# Usage:
#   export API_KEY="your_api_key"
#   export API_SECRET="your_api_secret"
#   export BASE_URL="https://api.opentok.com"   # Optional. If empty, default is "https://api.opentok.com".
#   export SESSION_ID="your_session_id"       # Optional. If empty, step 1 creates a session and reuses it.
#   export OPENTOK_TOKEN="your_opentok_token" # Optional. If empty, step 3 is skipped.
#
#   ./validate_credentials.sh              # default with friendly messages only
#   ./validate_credentials.sh -v           # also print HTTP status + response body
#   ./validate_credentials.sh --debug      # pass -v to curl for transport-level debug
#   ./validate_credentials.sh -h           # show help
#
set -u

# ---------- config ----------
BASE_URL="${BASE_URL:-https://api.opentok.com}"
API_KEY="${API_KEY:-}"
API_SECRET="${API_SECRET:-}"
SESSION_ID="${SESSION_ID:-}"
OPENTOK_TOKEN="${OPENTOK_TOKEN:-}"
LOCATION="${LOCATION:-10.1.200.30}"
JWT_TTL_SECONDS=300   # 5 minutes
RENDER_URL="${RENDER_URL:-https://webapp.customer.com/}"

# ---------- flags ----------
VERBOSE=0   # -v, --verbose : print HTTP status + body alongside the friendly message
DEBUG=0     # --debug       : pass -v to curl for transport-level debugging

usage() {
  cat <<EOF
Usage: $(basename "$0") [options]

Options:
  -v, --verbose   Print HTTP status and response body for each step.
  -d, --debug     Pass -v to curl for full transport-level debugging
                  (TLS handshake, request/response headers, etc.).
  -h, --help      Show this help.

Config is read from environment variables — see the script header.
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    -v|--verbose) VERBOSE=1 ;;
    -d|--debug)   DEBUG=1 ;;
    -h|--help)    usage; exit 0 ;;
    *) printf 'Unknown argument: %s\n' "$1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

CURL_FLAGS=(-sS -i)
[ "$DEBUG" = "1" ] && CURL_FLAGS+=(-v)

# ---------- helpers ----------
color() { # $1=code $2=text
  if [ -t 1 ]; then printf '\033[%sm%s\033[0m' "$1" "$2"; else printf '%s' "$2"; fi
}
info()  { printf '%s %s\n' "$(color '1;34' '›')"  "$*"; }
ok()    { printf '%s %s\n' "$(color '1;32' '✓')"  "$*"; }
fail()  { printf '%s %s\n' "$(color '1;31' '✗')"  "$*"; }
warn()  { printf '%s %s\n' "$(color '1;33' '!')"  "$*"; }

require() {
  local missing=0
  for v in "$@"; do
    if [ -z "${!v}" ]; then fail "Missing required env var: $v"; missing=1; fi
  done
  [ "$missing" -eq 0 ] || exit 1
}

b64url() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }

json_field() {
  sed -n "s/.*\"$1\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" | head -n1
}

show_response() { # $1=status $2=body
  [ "$VERBOSE" = "1" ] || return 0
  printf '  HTTP %s\n  %s\n' "${1:-?}" "$2"
}

generate_jwt() {
  require API_KEY API_SECRET
  local now exp header payload unsigned sig
  now=$(date +%s)
  exp=$(( now + JWT_TTL_SECONDS ))
  header=$(printf '%s' '{"alg":"HS256","typ":"JWT"}' | b64url)
  payload=$(printf '{"iss":"%s","ist":"project","iat":%s,"exp":%s}' "$API_KEY" "$now" "$exp" | b64url)
  unsigned="${header}.${payload}"
  sig=$(printf '%s' "$unsigned" \
        | openssl dgst -sha256 -hmac "$API_SECRET" -binary \
        | b64url)
  printf '%s.%s' "$unsigned" "$sig"
}

validate_api_key_secret() {
  info "Step 1 — validating API key & secret via POST ${BASE_URL}/session/create"
  local resp status body msg
  resp=$(curl "${CURL_FLAGS[@]}" \
      -X POST \
      -H "Content-Type:application/x-www-form-urlencoded" \
      -H "Accept:application/json" \
      -H "X-OPENTOK-AUTH:${JWT}" \
      -d "location=${LOCATION}" \
      "${BASE_URL}/session/create")
  status=$(printf '%s' "$resp" | awk 'NR==1 {print $2; exit}')
  body=$(printf '%s' "$resp"   | awk 'BEGIN{h=1} /^\r?$/ && h {h=0; next} !h {print}')
  show_response "$status" "$body"

  if [ "$status" = "200" ]; then
    ok "API key and secret are valid"
  else
    msg=$(printf '%s' "$body" | json_field message)
    case "$msg" in
      "Invalid token format")
        fail "Invalid JWT format. Make sure iss, ist, iat and exp are present in the payload." ;;
      "Unauthorized token")
        fail "API key does not match the environment. Check BASE_URL (dev -> api.dev.opentok.com, prod -> api.opentok.com) and that API_KEY belongs to that environment." ;;
      "Invalid signature")
        fail "JWT signature does not match API_SECRET. Confirm the secret and that the token is signed with HS256." ;;
      "token has expired")
        fail "JWT has expired. The script regenerates it on each run. Check your machine's clock." ;;
      "")
        fail "Request failed (HTTP ${status:-?}) with no 'message' field. Raw body: $body" ;;
      *)
        fail "Request failed (HTTP ${status:-?}): $msg" ;;
    esac
  fi

  # If the user did not pass one in, reuse the one we just created.
  if [ -z "$SESSION_ID" ]; then
    SESSION_ID=$(printf '%s' "$resp" | json_field session_id)
    [ -n "$SESSION_ID" ] && info "Reusing newly created session_id: $SESSION_ID"
  fi
}

validate_session_id() {
  if [ -z "$SESSION_ID" ]; then
    warn "Step 2 — skipped (no SESSION_ID available)"
    return
  fi
  info "Step 2 — validating session id via GET ${BASE_URL}/v2/project/${API_KEY}/session/${SESSION_ID}/connection"
  local resp status body msg
  resp=$(curl "${CURL_FLAGS[@]}" \
      -X GET \
      -H "X-OPENTOK-AUTH:${JWT}" \
      "${BASE_URL}/v2/project/${API_KEY}/session/${SESSION_ID}/connection")
  status=$(printf '%s' "$resp" | awk 'NR==1 {print $2; exit}')
  body=$(printf '%s' "$resp"   | awk 'BEGIN{h=1} /^\r?$/ && h {h=0; next} !h {print}')
  show_response "$status" "$body"

  if [ "$status" = "200" ]; then
    ok "Session id is valid (active connections present)"
  elif printf '%s' "$body" | grep -qF "No clients are actively connected"; then
    ok "Session id is valid"
  else
    msg=$(printf '%s' "$body" | json_field message)
    case "$msg" in
      "Invalid session id")
        fail "Session id is not valid for this project or environment." ;;
      "")
        fail "Request failed (HTTP ${status:-?}) with no 'message' field. Raw body: $body" ;;
      *)
        fail "Request failed (HTTP ${status:-?}): $msg" ;;
    esac
  fi
}

validate_opentok_token() {
  if [ -z "$OPENTOK_TOKEN" ]; then
    warn "Step 3 — skipped (OPENTOK_TOKEN is empty)"
    return
  fi

  info "Step 3 — decoding OpenTok token locally"

  # Strip the T1== prefix, base64-decode the payload, split on '&'
  # so each field appears on its own line.
  local decoded partner_id session_id role expire_time now
  decoded=$(printf '%s' "${OPENTOK_TOKEN#T1==}" | base64 -d 2>/dev/null | tr '&' '\n')
  if [ -z "$decoded" ]; then
    fail "Could not decode the OpenTok token. Make sure it starts with 'T1==' and has not been truncated or URL-encoded."
    return
  fi
  if [ "$VERBOSE" = "1" ]; then
    printf '  Decoded payload:\n'
    printf '%s\n' "$decoded" | sed 's/^/    /'
  fi

  partner_id=$(printf  '%s' "$decoded" | grep '^partner_id='  | cut -d= -f2)
  session_id=$(printf  '%s' "$decoded" | grep '^session_id='  | cut -d= -f2)
  role=$(printf        '%s' "$decoded" | grep '^role='        | cut -d= -f2)
  expire_time=$(printf '%s' "$decoded" | grep '^expire_time=' | cut -d= -f2)

  # partner_id must match the API key we are using.
  if [ -n "$partner_id" ] && [ "$partner_id" = "$API_KEY" ]; then
    ok "partner_id matches API_KEY ($API_KEY)"
  else
    fail "partner_id (${partner_id:-missing}) does not match API_KEY ($API_KEY). Token was generated for a different project."
  fi

  # session_id in the token must match the session we are testing (if we know one).
  if [ -n "$SESSION_ID" ]; then
    if [ "$session_id" = "$SESSION_ID" ]; then
      ok "session_id in token matches the session being tested"
    else
      fail "session_id in token (${session_id:-missing}) does not match SESSION_ID ($SESSION_ID)."
    fi
  else
    info "session_id in token: ${session_id:-missing} (no SESSION_ID to compare against)"
  fi

  # role is informational — publisher, subscriber, or moderator.
  info "role: ${role:-missing}"

  # expire_time must be in the future.
  now=$(date +%s)
  if [ -z "$expire_time" ]; then
    fail "expire_time is missing from the token payload."
  elif [ "$expire_time" -gt "$now" ]; then
    ok "Token has not expired (expires at $expire_time, now $now)"
  else
    fail "Token has expired (expired at $expire_time, now $now). Regenerate it server-side."
  fi

  warn "This check verifies the token's claims only, not its signature. The signature is validated by Vonage's servers when session.connect() is called from a client."
}

# ---------- main ----------
require API_KEY API_SECRET
JWT=$(generate_jwt)
info "JWT issued (${JWT_TTL_SECONDS}s TTL)"

validate_api_key_secret
validate_session_id
validate_opentok_token