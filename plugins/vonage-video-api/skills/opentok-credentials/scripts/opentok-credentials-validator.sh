#!/usr/bin/env bash
#
# OpenTok Video credentials validator (opentok-credentials skill)
# ---------------------------------------------
# Checks, in order, that these belong to the same OpenTok project:
#   1. API key + secret (creates a test session through the REST API)
#   2. Session ID
#   3. OpenTok token (decoded locally: JWT or the older T1== format)
#
# For OpenTok projects only (numeric API key + API secret). Vonage Video Applications use an
# Application ID and a private key: use vonage-credentials-validator.sh (vonage-video-api-account-setup).
#
# Run it in your own terminal. Never paste the secret or the token into a chat.
#
# Requirements: bash, curl, openssl, base64
#
# Usage:
#   export API_KEY="your_api_key"
#   export API_SECRET="your_api_secret"
#   export BASE_URL="https://api.opentok.com"   # Optional. Default: https://api.opentok.com
#   export SESSION_ID="your_session_id"       # Optional. If empty, step 1 creates a session and reuses it.
#   export OPENTOK_TOKEN="your_opentok_token" # Optional. If empty, step 3 is skipped.
#   export LOCATION="203.0.113.10"            # Optional location hint (an IPv4 address) for the test session.
#
#   ./opentok-credentials-validator.sh           # friendly messages only
#   ./opentok-credentials-validator.sh -v        # also print HTTP status + response body
#   ./opentok-credentials-validator.sh --debug   # pass -v to curl (prints the short-lived REST JWT: do not share)
#   ./opentok-credentials-validator.sh -h        # show help
#
set -u

# ---------- config ----------
BASE_URL="${BASE_URL:-https://api.opentok.com}"
API_KEY="${API_KEY:-}"
API_SECRET="${API_SECRET:-}"
SESSION_ID="${SESSION_ID:-}"
OPENTOK_TOKEN="${OPENTOK_TOKEN:-}"
LOCATION="${LOCATION:-}"
JWT_TTL_SECONDS=300   # 5 minutes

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
                  The request headers include a short-lived REST JWT: do not share the output.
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
FAILURES=0
fail()  { FAILURES=$((FAILURES + 1)); printf '%s %s\n' "$(color '1;31' '✗')"  "$*"; }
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

json_number() {
  sed -n "s/.*\"$1\"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p" | head -n1
}

# Decode a Base64URL string (as used in JWT parts) to plain text.
b64url_decode() { # $1=base64url string
  local s pad
  s=$(printf '%s' "$1" | tr '_-' '/+')
  pad=$(( (4 - ${#s} % 4) % 4 ))
  s="${s}$(printf '%*s' "$pad" '' | tr ' ' '=')"
  printf '%s' "$s" | base64 -d 2>/dev/null
}

show_response() { # $1=status $2=body
  [ "$VERBOSE" = "1" ] || return 0
  printf '  HTTP %s\n  %s\n' "${1:-?}" "$2"
}

generate_jwt() {
  require API_KEY API_SECRET
  local now exp header payload unsigned sig
  # This JWT authenticates server-to-server REST calls (X-OPENTOK-AUTH) and it
  # intentionally omits sub/acl claims.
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
  local form=()
  [ -n "$LOCATION" ] && form=(-d "location=${LOCATION}")
  resp=$(curl "${CURL_FLAGS[@]}" \
      -X POST \
      -H "Content-Type:application/x-www-form-urlencoded" \
      -H "Accept:application/json" \
      -H "X-OPENTOK-AUTH:${JWT}" \
      ${form[@]+"${form[@]}"} \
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
        fail "API key is not known to ${BASE_URL}. Check that API_KEY is an OpenTok project API key and that BASE_URL is the OpenTok API (default https://api.opentok.com)." ;;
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

  local claims issuer issuer_name session_id role scope expire_time issued_at now format
  case "$OPENTOK_TOKEN" in
    T1==*)
      # Older OpenTok token format: "T1==" + base64("partner_id=<key>&sig=<hex>:session_id=...&role=...&expire_time=...").
      format="T1"
      claims=$(printf '%s' "${OPENTOK_TOKEN#T1==}" | base64 -d 2>/dev/null | tr -d '\0')
      case "$claims" in
        partner_id=*:*) ;;
        *)
          fail "Could not decode the T1 token. Make sure it has not been truncated or URL-encoded."
          return ;;
      esac
      [ "$VERBOSE" = "1" ] && printf '  Decoded token data:\n    %s\n' "$(printf '%s' "$claims" | sed 's/&sig=[^:]*//')"
      issuer_name="partner_id"
      issuer=$(printf '%s' "${claims%%:*}" | tr '&' '\n' | sed -n 's/^partner_id=//p' | head -n1)
      local params="${claims#*:}"
      session_id=$(printf  '%s' "$params" | tr '&' '\n' | sed -n 's/^session_id=//p'  | head -n1)
      role=$(printf        '%s' "$params" | tr '&' '\n' | sed -n 's/^role=//p'        | head -n1)
      expire_time=$(printf '%s' "$params" | tr '&' '\n' | sed -n 's/^expire_time=\([0-9]*\).*/\1/p' | head -n1)
      issued_at=$(printf   '%s' "$params" | tr '&' '\n' | sed -n 's/^create_time=\([0-9]*\).*/\1/p' | head -n1)
      scope="" ;;
    *.*.*)
      # A JWT: header.payload.signature (Base64URL-encoded parts). Decode the payload to read the claims.
      format="JWT"
      claims=$(b64url_decode "$(printf '%s' "$OPENTOK_TOKEN" | cut -d. -f2)")
      case "$claims" in
        "{"*) ;;
        *)
          fail "Could not decode the token payload. Make sure the token has not been truncated or URL-encoded."
          return ;;
      esac
      if [ "$VERBOSE" = "1" ]; then
        printf '  Decoded payload:\n'
        printf '    %s\n' "$claims"
      fi
      issuer_name="iss"
      issuer=$(printf '%s' "$claims" | json_field iss)
      if [ -z "$issuer" ] && [ -n "$(printf '%s' "$claims" | json_field application_id)" ]; then
        issuer_name="application_id"
        issuer=$(printf '%s' "$claims" | json_field application_id)
      fi
      session_id=$(printf  '%s' "$claims" | json_field session_id)
      role=$(printf        '%s' "$claims" | json_field role)
      scope=$(printf       '%s' "$claims" | json_field scope)
      expire_time=$(printf '%s' "$claims" | json_number exp)
      issued_at=$(printf '%s' "$claims" | json_number iat) ;;
    *)
      fail "The token is neither a JWT (three dot-separated parts) nor a T1 token. It may be truncated or URL-encoded. Regenerate it server-side."
      return ;;
  esac
  info "Token format: $format"

  # The token's issuer must be the API key we are using.
  if [ "$issuer_name" = "application_id" ]; then
    fail "The token carries an application_id (${issuer:-missing}): it was made for a Vonage Video Application, not an OpenTok project. Use a token from the OpenTok project's server SDK, or move the client to Vonage Video credentials."
  elif [ -n "$issuer" ] && [ "$issuer" = "$API_KEY" ]; then
    ok "$issuer_name matches API_KEY ($API_KEY)"
  else
    fail "$issuer_name (${issuer:-missing}) does not match API_KEY ($API_KEY). The token was generated for a different project."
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

  # role naming/casing can vary by SDK, so we don't validate it against a
  # fixed list — just surface it and let the user confirm it's what they expect.
  if [ -n "$role" ]; then
    info "role: $role (verify this is what you expect)"
  else
    fail "role is missing from the token payload."
  fi

  # scope must allow connecting to a session (JWT tokens only; T1 tokens have no scope).
  if [ "$format" = "JWT" ]; then
    if [ "$scope" = "session.connect" ]; then
      ok "scope: session.connect"
    else
      fail "scope (${scope:-missing}) is not 'session.connect'."
    fi
  fi

  # exp must be in the future.
  now=$(date +%s)
  if [ -z "$expire_time" ]; then
    fail "exp is missing from the token payload."
  elif [ "$expire_time" -gt "$now" ]; then
    ok "Token has not expired (expires at $expire_time, now $now)"
    if [ -n "$issued_at" ] && [ $(( expire_time - issued_at )) -gt 86400 ]; then
      warn "Token TTL is $(( expire_time - issued_at ))s (>24h)."
    fi
  else
    fail "Token has expired (expired at $expire_time, now $now). Regenerate it server-side."
  fi

  warn "This check verifies the token's claims only, not its signature. The signature is validated by Vonage's servers when session.connect() is called from a client."
}

# ---------- main ----------
require API_KEY API_SECRET
case "$API_KEY" in
  *[!0-9]*)
    if printf '%s' "$API_KEY" | grep -Eq '^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$'; then
      fail "API_KEY looks like a Vonage Video Application ID (a UUID). This script checks OpenTok projects only. Vonage Video Applications use an Application ID and a private key."
      exit 1
    fi
    warn "API_KEY is not all digits. OpenTok project API keys are numeric; check that the right value is set." ;;
esac
JWT=$(generate_jwt)
info "JWT issued (${JWT_TTL_SECONDS}s TTL)"

validate_api_key_secret
validate_session_id
validate_opentok_token

if [ "$FAILURES" -gt 0 ]; then
  fail "${FAILURES} check(s) failed."
  exit 1
fi
ok "All checks passed."
