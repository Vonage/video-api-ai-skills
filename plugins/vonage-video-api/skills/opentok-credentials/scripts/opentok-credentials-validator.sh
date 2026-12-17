#!/usr/bin/env bash
#
# OpenTok credentials validator (opentok-credentials skill)
# ---------------------------------------------------------
# Checks, in order, that these belong to the same OpenTok project:
#   1. API key + secret (creates a test session through the REST API)
#   2. Session ID (asks the REST API for the session's connections)
#   3. OpenTok token, verified locally: a JWT or the older T1== format. Checks the signature
#      against the API secret, the project, the session ID, the role, the scope (JWT) and expiry.
#
# For OpenTok projects only (numeric API key + API secret). Vonage Video Applications use an
# Application ID and a private key: use vonage-credentials-validator.sh (vonage-video-api-account-setup).
#
# Run it in your own terminal. Never paste the secret or a token into a chat.
# The script prints no secrets, JWTs or tokens.
#
# Requirements: bash, curl, openssl, python3 (jq is used for JSON when present)
#
# Usage:
#   export OPENTOK_API_KEY="your_api_key"        # or API_KEY / PROJECT_ID
#   export OPENTOK_API_SECRET="your_api_secret"  # or API_SECRET
#   export SESSION_ID="your_session_id"          # Optional: the session to check, and the
#                                                # session the token must belong to
#   export OPENTOK_TOKEN="your_client_token"     # Optional. If empty, step 3 is skipped.
#   export BASE_URL="https://api.opentok.com"    # Optional. Default: https://api.opentok.com
#   export LOCATION="203.0.113.10"               # Optional location hint (an IPv4 address)
#
#   ./opentok-credentials-validator.sh
#   ./opentok-credentials-validator.sh -v        # also print the HTTP status of each request
#   ./opentok-credentials-validator.sh -h
#
set -euo pipefail
[[ $- == *x* ]] && set +x

# ---------- configuration ----------
BASE_URL="${BASE_URL:-https://api.opentok.com}"
OPENTOK_API_KEY="${OPENTOK_API_KEY:-${PROJECT_ID:-${API_KEY:-}}}"
OPENTOK_API_SECRET="${OPENTOK_API_SECRET:-${API_SECRET:-}}"
SESSION_ID="${SESSION_ID:-}"
USER_SESSION_ID="$SESSION_ID"
OPENTOK_TOKEN="${OPENTOK_TOKEN:-}"
LOCATION="${LOCATION:-}"
JWT_TTL_SECONDS=300
EXITCODE=0

# ---------- flags ----------
VERBOSE=0

usage() {
  cat <<EOF
Usage: $(basename "$0") [options]

Options:
  -v, --verbose  Print the HTTP status of each request.
  -h, --help     Show this help.

Config is read from OPENTOK_API_KEY, OPENTOK_API_SECRET and the optional SESSION_ID,
OPENTOK_TOKEN, BASE_URL and LOCATION. See the script header for details.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -v|--verbose) VERBOSE=1 ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'Unknown option: %s\n' "$1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

# ---------- output and helpers ----------
color() {
  [[ -t 1 ]] && printf '\033[%sm%s\033[0m' "$1" "$2" || printf '%s' "$2"
}

pass() {
  printf '%s %s\n' "$(color '1;32' '[PASS]')" "$*"
}

info() {
  printf '%s %s\n' "$(color '1;34' '[INFO]')" "$*"
}

warn() {
  printf '%s %s\n' "$(color '1;33' '[WARN]')" "$*"
}

fail() {
  printf '%s %s\n' "$(color '1;31' '[FAIL]')" "$*"
  EXITCODE=1
}

require_tools() {
  local tool missing=0
  # python3 is always needed: T1 tokens are parsed with it even when jq handles JSON.
  for tool in curl openssl python3; do
    if ! command -v "$tool" >/dev/null 2>&1; then
      fail "$tool is required"
      missing=1
    fi
  done
  (( missing == 0 )) || exit 1
}

json_field() {
  local field="$1"
  if command -v jq >/dev/null 2>&1; then
    jq -r --arg field "$field" 'if type == "array" then .[0][$field] // empty else .[$field] // empty end' 2>/dev/null
  else
    python3 -c 'import json,sys
v=json.load(sys.stdin)
if isinstance(v,list): v=v[0] if v else {}
v=v.get(sys.argv[1],"") if isinstance(v,dict) else ""
print(v if isinstance(v,(str,int,float)) else "")' "$field" 2>/dev/null
  fi
}

b64url_encode() {
  openssl base64 -A | tr '+/' '-_' | tr -d '='
}

b64url_decode() {
  local input="$1" padded
  padded="${input}$(printf '%*s' $(( (4 - ${#input} % 4) % 4 )) '' | tr ' ' '=')"
  printf '%s' "$padded" | tr '_-' '/+' | openssl base64 -d -A 2>/dev/null
}

show_http_status() {
  if (( VERBOSE )); then
    printf '  HTTP %s\n' "${1:-000}"
  fi
}

response_message() {
  json_field message <"$1" 2>/dev/null || true
}

request() {
  local method="$1" url="$2" body_file="$3"
  local data=()
  # Without Accept: application/json, session/create answers in XML.
  if [[ "$method" == POST ]]; then
    data=(-H 'Content-Type: application/x-www-form-urlencoded' --data "${LOCATION:+location=${LOCATION}}")
  fi
  if ! HTTP_STATUS=$(curl -sS --max-time 30 --connect-timeout 10 -o "$body_file" -w '%{http_code}' \
      -X "$method" \
      -H 'Accept: application/json' \
      -H "X-OPENTOK-AUTH: ${JWT}" \
      ${data[@]+"${data[@]}"} \
      "$url"); then
    HTTP_STATUS=000
  fi
  show_http_status "$HTTP_STATUS"
}

# ---------- REST credential and session checks ----------
generate_rest_jwt() {
  local now header payload unsigned signature
  now=$(date +%s)
  header=$(printf '%s' '{"alg":"HS256","typ":"JWT"}' | b64url_encode)
  payload=$(printf '{"iss":"%s","ist":"project","iat":%s,"exp":%s}' "$OPENTOK_API_KEY" "$now" "$((now + JWT_TTL_SECONDS))" | b64url_encode)
  unsigned="${header}.${payload}"
  signature=$(printf '%s' "$unsigned" | openssl dgst -sha256 -hmac "$OPENTOK_API_SECRET" -binary | b64url_encode)
  JWT="${unsigned}.${signature}"
  info "Generated REST JWT with ${JWT_TTL_SECONDS}s lifetime"
}

validate_api_credentials() {
  local response_file="$1" message

  info "Step 1 — POST ${BASE_URL}/session/create${LOCATION:+ (location=${LOCATION})}"
  request POST "${BASE_URL}/session/create" "$response_file"

  case "$HTTP_STATUS" in
    200)
      pass 'OpenTok API key and secret authenticated'
      if [[ -z "$SESSION_ID" ]]; then
        SESSION_ID=$(json_field session_id <"$response_file" || true)
        [[ -n "$SESSION_ID" ]] && info 'No SESSION_ID supplied; step 2 checks the test session instead'
      fi
      ;;
    401|403)
      message=$(response_message "$response_file")
      case "$message" in
        'Invalid token format')
          fail 'OpenTok rejected the REST JWT format. Check that its iss, ist, iat, and exp claims are present.'
          ;;
        'Unauthorized token')
          fail 'OpenTok rejected the project or environment. Check OPENTOK_API_KEY and BASE_URL.'
          ;;
        'Invalid signature')
          fail 'OpenTok rejected the REST JWT signature. Check OPENTOK_API_SECRET.'
          ;;
        'token has expired')
          fail 'OpenTok rejected the REST JWT because it expired. Check the local clock.'
          ;;
        *)
          fail 'OpenTok authentication was rejected. Check that the API key and secret belong to the same project.'
          ;;
      esac
      ;;
    000|5??)
      warn "OpenTok API unavailable (HTTP $HTTP_STATUS); validation is inconclusive"
      ;;
    *)
      fail "OpenTok session creation failed (HTTP $HTTP_STATUS). Check the project, endpoint, and request parameters."
      ;;
  esac
}

validate_session_id() {
  local response_file="$1" message

  if [[ -z "$SESSION_ID" ]]; then
    warn 'Step 2 skipped: no SESSION_ID was supplied and session creation returned no ID.'
    return
  fi

  info "Step 2 — GET ${BASE_URL}/v2/project/${OPENTOK_API_KEY}/session/${SESSION_ID}/connection"
  request GET "${BASE_URL}/v2/project/${OPENTOK_API_KEY}/session/${SESSION_ID}/connection" "$response_file"

  case "$HTTP_STATUS" in
    200)
      pass 'OpenTok session connection check passed'
      ;;
    404)
      if grep -qi 'No clients are actively connected' "$response_file"; then
        pass 'OpenTok session is valid; no clients are actively connected'
      else
        message=$(response_message "$response_file")
        if [[ "$message" == 'Invalid session id' ]]; then
          fail 'OpenTok rejected the session ID for this project or environment.'
        else
          fail 'OpenTok could not validate the session ID. Check that it belongs to this project.'
        fi
      fi
      ;;
    401|403)
      fail 'OpenTok rejected the session check. Verify the project credentials and environment.'
      ;;
    000|5??)
      warn "OpenTok connection check unavailable (HTTP $HTTP_STATUS); validation is inconclusive"
      ;;
    *)
      fail "OpenTok session connection check failed (HTTP $HTTP_STATUS)."
      ;;
  esac
}

# ---------- legacy T1 token checks ----------
t1_field() {
  python3 -c '
from urllib.parse import parse_qs
import sys

print(parse_qs(sys.stdin.read(), keep_blank_values=True).get(sys.argv[1], [""])[0])
' "$1" 2>/dev/null
}

# ---------- checks shared by both token formats ----------
# The token's session is compared with the SESSION_ID the user supplied, never with the
# test session from step 1: a real token cannot belong to a session created seconds ago.
check_token_session() {
  local format="$1" token_session="$2"
  if [[ -z "$USER_SESSION_ID" ]]; then
    warn "OpenTok $format token session not checked: set SESSION_ID to the session the client joins"
  elif [[ "$token_session" == "$USER_SESSION_ID" ]]; then
    pass "OpenTok $format token session matches SESSION_ID"
  else
    fail "OpenTok $format token session does not match SESSION_ID"
  fi
}

check_token_role() {
  local format="$1" role="$2"
  case "$role" in
    publisher|subscriber|moderator|publisheronly) pass "OpenTok $format token role is $role" ;;
    '') fail "OpenTok $format token has no role" ;;
    *) warn "OpenTok $format token role is not a known role" ;;
  esac
}

validate_t1_token() {
  local token decoded metadata payload partner supplied expected token_session token_exp
  info 'Step 3 — validating legacy OpenTok T1 token locally'
  token="${OPENTOK_TOKEN#T1==}"
  decoded=$(printf '%s' "$token" | openssl base64 -d -A 2>/dev/null | tr -d '\0' || true)
  [[ "$decoded" == *:* ]] || {
    fail 'OpenTok T1 token could not be decoded'
    return
  }

  metadata="${decoded%%:*}"
  payload="${decoded#*:}"
  partner=$(sed -n 's/^partner_id=\([^&]*\)&sig=.*/\1/p' <<<"$metadata")
  supplied=$(sed -n 's/^partner_id=[^&]*&sig=\([0-9a-fA-F]*\)$/\1/p' <<<"$metadata")
  if [[ "$partner" == "$OPENTOK_API_KEY" ]]; then
    pass 'OpenTok T1 token project matches the API key'
  else
    fail 'OpenTok T1 token belongs to a different project'
  fi

  expected=$(printf '%s' "$payload" | openssl dgst -sha1 -hmac "$OPENTOK_API_SECRET" -hex | sed 's/^.*= //')
  if [[ "$supplied" == "$expected" ]]; then
    pass 'OpenTok T1 token signature is valid'
  else
    fail 'OpenTok T1 token signature is invalid'
  fi

  token_session=$(printf '%s' "$payload" | t1_field session_id || true)
  check_token_session T1 "$token_session"
  check_token_role T1 "$(printf '%s' "$payload" | t1_field role || true)"

  token_exp=$(printf '%s' "$payload" | t1_field expire_time || true)
  if [[ "$token_exp" =~ ^[0-9]+$ && "$token_exp" -gt "$NOW" ]]; then
    pass 'OpenTok T1 token is not expired'
  else
    fail 'OpenTok T1 token is expired or has no expire_time'
  fi
}

# ---------- OpenTok JWT token checks ----------
validate_jwt_format() {
  [[ "$OPENTOK_TOKEN" == *.*.* && "${OPENTOK_TOKEN#*.*.}" != *.* ]] || {
    fail 'OpenTok client token is not a JWT with exactly three segments'
    return 1
  }
}

validate_jwt_signature() {
  local unsigned expected
  unsigned="${TOKEN_HEADER}.${TOKEN_PAYLOAD}"
  expected=$(printf '%s' "$unsigned" | openssl dgst -sha256 -hmac "$OPENTOK_API_SECRET" -binary | b64url_encode)
  if [[ "$TOKEN_SIGNATURE" == "$expected" ]]; then
    pass 'OpenTok JWT signature is valid'
  else
    fail 'OpenTok JWT signature is invalid'
  fi
}

validate_jwt_claims() {
  local issuer exp iat scope now
  CLAIMS=$(b64url_decode "$TOKEN_PAYLOAD" 2>/dev/null || true)
  [[ "$CLAIMS" == \{* ]] || { fail 'OpenTok JWT payload could not be decoded'; return; }
  if [[ -n "$(printf '%s' "$CLAIMS" | json_field application_id || true)" ]]; then
    fail 'The token has an application_id claim: it came from a Vonage Video Application, not this OpenTok project'
  fi

  issuer=$(printf '%s' "$CLAIMS" | json_field iss || true)
  if [[ "$issuer" == "$OPENTOK_API_KEY" ]]; then
    pass 'OpenTok JWT project matches the API key'
  else
    fail 'OpenTok JWT project does not match the API key'
  fi

  check_token_session JWT "$(printf '%s' "$CLAIMS" | json_field session_id || true)"
  check_token_role JWT "$(printf '%s' "$CLAIMS" | json_field role || true)"

  scope=$(printf '%s' "$CLAIMS" | json_field scope || true)
  if [[ "$scope" == session.connect ]]; then
    pass 'OpenTok JWT scope is session.connect'
  else
    fail 'OpenTok JWT scope is not session.connect'
  fi

  exp=$(printf '%s' "$CLAIMS" | json_field exp || true)
  iat=$(printf '%s' "$CLAIMS" | json_field iat || true)
  now=$(date +%s)
  if [[ "$exp" =~ ^[0-9]+$ && "$exp" -gt "$now" ]]; then
    pass 'OpenTok JWT is not expired'
  else
    fail 'OpenTok JWT is expired or has no exp claim'
  fi

  if [[ "$iat" =~ ^[0-9]+$ && "$exp" =~ ^[0-9]+$ && $((exp - iat)) -gt 86400 ]]; then
    warn 'OpenTok JWT TTL exceeds 24 hours'
  fi
}

validate_opentok_jwt() {
  info 'Step 3 — validating OpenTok JWT locally'
  IFS='.' read -r TOKEN_HEADER TOKEN_PAYLOAD TOKEN_SIGNATURE <<<"$OPENTOK_TOKEN"
  validate_jwt_format || return
  validate_jwt_signature
  validate_jwt_claims
}

validate_opentok_token() {
  if [[ -z "$OPENTOK_TOKEN" ]]; then
    info 'Step 3 skipped: OPENTOK_TOKEN is not set'
    return
  fi

  if [[ "$OPENTOK_TOKEN" == T1==* ]]; then
    validate_t1_token
  elif [[ "$OPENTOK_TOKEN" == *.*.* ]]; then
    validate_opentok_jwt
  else
    fail 'OpenTok client token is neither a JWT nor a legacy T1 token'
  fi
}

# ---------- validation ----------
require_tools
if [[ -z "$OPENTOK_API_KEY" || -z "$OPENTOK_API_SECRET" ]]; then
  fail 'OPENTOK_API_KEY and OPENTOK_API_SECRET are required'
elif [[ "$OPENTOK_API_KEY" =~ ^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$ ]]; then
  fail 'OPENTOK_API_KEY looks like a Vonage Video Application ID (a UUID). This project is on Vonage Video: use vonage-credentials-validator.sh from vonage-video-api-account-setup.'
elif ! [[ "$OPENTOK_API_KEY" =~ ^[0-9]+$ ]]; then
  fail 'OPENTOK_API_KEY must be numeric'
else
  NOW=$(date +%s)
  generate_rest_jwt
  WORK_DIR=$(mktemp -d); chmod 700 "$WORK_DIR"; trap 'rm -rf "$WORK_DIR"' EXIT TERM INT HUP
  validate_api_credentials "$WORK_DIR/session"
  if [[ "$HTTP_STATUS" == 200 ]]; then
    validate_session_id "$WORK_DIR/connection"
  else
    info 'Step 2 skipped: step 1 did not authenticate'
  fi
  validate_opentok_token
fi
exit "$EXITCODE"
