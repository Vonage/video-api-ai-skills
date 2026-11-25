#!/usr/bin/env bash
#
# OpenTok credentials validator
# ----------------------------
# Validates, in order:
#   1. API key + secret by creating a session
#   2. Session ID by querying its connections
#   3. An optional OpenTok JWT or legacy T1 client token locally
#
# Requirements: Bash 4+, curl, openssl, and jq or Python 3.
#
# Usage:
#   export OPENTOK_API_KEY="your_api_key"
#   export OPENTOK_API_SECRET="your_api_secret"
#   export SESSION_ID="your_session_id"       # Optional
#   export OPENTOK_TOKEN="your_client_token"  # Optional
#   bash opentok-credentials-validator.sh
#
# Optional environment variables: BASE_URL, LOCATION.
# Options: -v|--verbose (show HTTP status), -h|--help.

set -euo pipefail
[[ $- == *x* ]] && set +x

# ---------- configuration ----------
BASE_URL="${BASE_URL:-https://api.opentok.com}"
OPENTOK_API_KEY="${OPENTOK_API_KEY:-${PROJECT_ID:-${API_KEY:-}}}"
OPENTOK_API_SECRET="${OPENTOK_API_SECRET:-${API_SECRET:-}}"
SESSION_ID="${SESSION_ID:-}"
OPENTOK_TOKEN="${OPENTOK_TOKEN:-}"
LOCATION="${LOCATION:-10.1.200.30}"
JWT_TTL_SECONDS=300
EXITCODE=0

# ---------- flags ----------
VERBOSE=0

usage() {
  sed -n '2,/^$/p' "$0" | sed 's/^#\s\?//'
  printf '\nOptions:\n  -v, --verbose  Show HTTP status for requests.\n  -h, --help     Show this help.\n'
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
  for tool in curl openssl; do
    if ! command -v "$tool" >/dev/null 2>&1; then
      fail "$tool is required"
      missing=1
    fi
  done

  if ! command -v jq >/dev/null 2>&1 && ! command -v python3 >/dev/null 2>&1; then
    fail 'jq or Python 3 is required to parse JSON'
    missing=1
  fi
  (( missing == 0 )) || exit 1
}

json_field() {
  local field="$1"
  if command -v jq >/dev/null 2>&1; then
    jq -r --arg field "$field" 'if type == "array" then .[0][$field] // empty else .[$field] // empty end'
  else
    python3 -c 'import json,sys
v=json.load(sys.stdin)
if isinstance(v,list): v=v[0] if v else {}
v=v.get(sys.argv[1],"") if isinstance(v,dict) else ""
print(v if isinstance(v,(str,int,float)) else "")' "$field"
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
  if ! HTTP_STATUS=$(curl -sS --max-time 30 --connect-timeout 10 -o "$body_file" -w '%{http_code}' \
      -X "$method" \
      -H "X-OPENTOK-AUTH: ${JWT}" \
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

  info "Step 1 — POST ${BASE_URL}/session/create (location parameter supplied)"
  request POST "${BASE_URL}/session/create" "$response_file"

  case "$HTTP_STATUS" in
    200)
      pass 'OpenTok API key and secret authenticated'
      if [[ -z "$SESSION_ID" ]]; then
        SESSION_ID=$(json_field session_id <"$response_file" || true)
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
' "$1"
}

validate_t1_token() {
  local decoded metadata payload partner supplied expected token_session token_exp
  info 'Step 3 — validating legacy OpenTok T1 token locally'
  token="${OPENTOK_TOKEN#T1==}"
  decoded=$(printf '%s' "$token" | openssl base64 -d -A 2>/dev/null || true)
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

  token_session=$(printf '%s' "$payload" | t1_field session_id)
  if [[ -n "$SESSION_ID" && "$token_session" == "$SESSION_ID" ]]; then
    pass 'OpenTok T1 token session matches SESSION_ID'
  else
    fail 'OpenTok T1 token session does not match SESSION_ID'
  fi
  token_exp=$(printf '%s' "$payload" | t1_field expire_time)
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
  issuer=$(printf '%s' "$CLAIMS" | json_field iss)
  if [[ "$issuer" == "$OPENTOK_API_KEY" ]]; then
    pass 'OpenTok JWT project matches the API key'
  else
    fail 'OpenTok JWT project does not match the API key'
  fi

  scope=$(printf '%s' "$CLAIMS" | json_field scope)
  if [[ "$scope" == session.connect ]]; then
    pass 'OpenTok JWT scope is session.connect'
  else
    fail 'OpenTok JWT scope is not session.connect'
  fi

  exp=$(printf '%s' "$CLAIMS" | json_field exp)
  iat=$(printf '%s' "$CLAIMS" | json_field iat)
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
elif ! [[ "$OPENTOK_API_KEY" =~ ^[0-9]+$ ]]; then
  fail 'OPENTOK_API_KEY must be numeric'
else
  NOW=$(date +%s)
  generate_rest_jwt
  WORK_DIR=$(mktemp -d); chmod 700 "$WORK_DIR"; trap 'rm -rf "$WORK_DIR"' EXIT TERM INT HUP
  validate_api_credentials "$WORK_DIR/session"
  [[ "$HTTP_STATUS" == 200 && -n "$SESSION_ID" ]] && validate_session_id "$WORK_DIR/connection"
  validate_opentok_token
fi
exit "$EXITCODE"
