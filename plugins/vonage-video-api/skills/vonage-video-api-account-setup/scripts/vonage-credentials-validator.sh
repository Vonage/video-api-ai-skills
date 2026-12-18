#!/usr/bin/env bash
#
# Vonage Video credentials validator (vonage-video-api-account-setup skill)
# ------------------------------------------------------------------------
# Checks, in order, that these belong to the same Vonage Video Application:
#   1. Private key (read and parsed locally; must be an unencrypted PKCS#8 PEM file)
#   2. Application ID + private key (creates a test session through the REST API)
#   3. Client token (decoded and verified locally). If none is given, the script signs one for
#      the test session and checks that instead; the token is never printed.
#
# For Vonage Video Applications only (Application ID + private key). OpenTok projects use an API
# key and secret; use opentok-credentials-validator.sh from the opentok-credentials skill.
#
# Run it in your own terminal. Never paste the private key or a token into a chat.
#
# Requirements: bash, curl, openssl, python3
#
# Usage:
#   export VONAGE_APPLICATION_ID="your-application-id"
#   export VONAGE_PRIVATE_KEY="$HOME/.vonage/my-app-dev.key"   # path to the key file
#
#   ./vonage-credentials-validator.sh
#   ./vonage-credentials-validator.sh --client-token-file "$HOME/.vonage/client.token"
#   ./vonage-credentials-validator.sh -h
#
# A token file is safer than --client-token: command-line arguments can appear in shell
# history, process listings and tool logs.
#
set -euo pipefail
[[ $- == *x* ]] && set +x

# ---------- configuration ----------
VONAGE_APPLICATION_ID="${VONAGE_APPLICATION_ID:-}"
VONAGE_PRIVATE_KEY="${VONAGE_PRIVATE_KEY:-${VONAGE_PRIVATE_KEY_PATH:-}}"
VIDEO_API_URL='https://video.api.vonage.com'
CLIENT_TOKEN=''
EXITCODE=0
WORK_DIR=''

# ---------- flags ----------
usage() {
  cat <<EOF
Usage: $(basename "$0") [options]

Options:
  --client-token-file PATH  Check a client token read from a local file.
  --client-token TOKEN      Check a client token value (prefer a token file).
  -h, --help                Show this help.

Config is read from VONAGE_APPLICATION_ID and VONAGE_PRIVATE_KEY (a path to the key file).
See the script header for details.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --client-token-file)
      [[ $# -ge 2 && -r "$2" ]] || { printf '[FAIL] --client-token-file path is not readable\n' >&2; exit 2; }
      CLIENT_TOKEN=$(tr -d '[:space:]' <"$2"); shift 2 ;;
    --client-token)
      [[ $# -ge 2 ]] || { printf '[FAIL] --client-token requires a value\n' >&2; exit 2; }
      CLIENT_TOKEN="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) printf '[FAIL] Unknown option: %s\n' "$1" >&2; exit 2 ;;
  esac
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

json_claim() {
  local path="$1"
  python3 -c 'import json,sys
v=json.load(sys.stdin)
for part in sys.argv[1].split("."):
 v=v.get(part) if isinstance(v,dict) else None
print("" if v is None else (json.dumps(v,separators=(",",":")) if isinstance(v,(dict,list)) else v))' "$path" 2>/dev/null
}

session_id_from_response() {
  python3 -c 'import json,sys
v=json.load(sys.stdin)
if isinstance(v,list): v=v[0] if v else {}
print(v.get("session_id",v.get("id","")) if isinstance(v,dict) else "")' 2>/dev/null
}

acl_path() {
  python3 -c 'import json,sys; v=json.load(sys.stdin); print(next(iter(v.get("acl",{}).get("paths",{})),""))' 2>/dev/null
}

b64url_encode() {
  openssl base64 -A | tr '+/' '-_' | tr -d '='
}

b64url_decode() {
  local value="$1"
  value="${value}$(printf '%*s' $(( (4 - ${#value} % 4) % 4 )) '' | tr ' ' '=')"
  printf '%s' "$value" | tr '_-' '/+' | openssl base64 -d -A 2>/dev/null
}

# ---------- local key and REST credential checks ----------
validate_private_key() {
  if [[ -z "$VONAGE_PRIVATE_KEY" ]]; then
    fail 'VONAGE_PRIVATE_KEY is required'
    return
  fi

  if [[ ! -r "$VONAGE_PRIVATE_KEY" ]]; then
    fail 'VONAGE_PRIVATE_KEY path is not readable'
    return
  fi

  if [[ "$(head -n1 "$VONAGE_PRIVATE_KEY" 2>/dev/null || true)" != '-----BEGIN PRIVATE KEY-----' ]]; then
    fail 'VONAGE_PRIVATE_KEY must be an unencrypted PKCS#8 PEM file'
    return
  fi

  if openssl pkey -in "$VONAGE_PRIVATE_KEY" -pubout -out "$WORK_DIR/public.pem" >/dev/null 2>&1; then
    pass 'Private key is a readable PKCS#8 PEM file'
  else
    fail 'VONAGE_PRIVATE_KEY could not be parsed'
  fi
}

generate_rest_jwt() {
  local now jti header payload unsigned signature
  now=$(date +%s)
  jti=$(python3 -c 'import uuid; print(uuid.uuid4())')
  header=$(printf '%s' '{"alg":"RS256","typ":"JWT"}' | b64url_encode)
  payload=$(printf '{"application_id":"%s","jti":"%s","iat":%s,"exp":%s}' "$VONAGE_APPLICATION_ID" "$jti" "$now" "$((now + 300))" | b64url_encode)
  unsigned="${header}.${payload}"
  signature=$(printf '%s' "$unsigned" | openssl dgst -sha256 -sign "$VONAGE_PRIVATE_KEY" | openssl base64 -A | tr '+/' '-_' | tr -d '=')
  JWT="${unsigned}.${signature}"
  info 'Generated REST JWT with 300s lifetime'
}

create_session() {
  info "Step 2 — POST ${VIDEO_API_URL}/session/create (archiveMode=manual, p2p.preference=routed)"
  if ! HTTP_STATUS=$(curl -sS --max-time 30 --connect-timeout 10 -o "$WORK_DIR/session-response" -w '%{http_code}' \
      -X POST "$VIDEO_API_URL/session/create" \
      -H "Authorization: Bearer ${JWT}" \
      -H 'Accept: application/json' \
      -H 'Content-Type: application/x-www-form-urlencoded' \
      --data 'archiveMode=manual&p2p.preference=routed&location='); then
    HTTP_STATUS=000
  fi

  case "$HTTP_STATUS" in
    200|201)
      SESSION_ID=$(session_id_from_response <"$WORK_DIR/session-response" || true)
      if [[ -n "$SESSION_ID" ]]; then
        pass 'Vonage Video session created'
      else
        warn 'Vonage Video session was created, but the response had no session ID'
      fi
      ;;
    401|403)
      if grep -qi 'quota' "$WORK_DIR/session-response" 2>/dev/null; then
        fail 'Vonage refused the request: quota exceeded. This is the account balance, not the credentials: trial minutes still need a positive balance.'
      else
        fail 'Vonage rejected the Application ID or private key. Verify that both belong to the same application.'
      fi
      ;;
    000|5??)
      warn "Vonage Video API unavailable (HTTP $HTTP_STATUS); validation is inconclusive"
      ;;
    *)
      fail "Vonage Video session creation failed (HTTP $HTTP_STATUS). Check the application, endpoint, and request parameters."
      ;;
  esac
}

# ---------- client token checks ----------
generate_client_token() {
  local now jti header payload unsigned signature
  now=$(date +%s)
  jti=$(python3 -c 'import uuid; print(uuid.uuid4())')
  header=$(printf '%s' '{"alg":"RS256","typ":"JWT"}' | b64url_encode)
  payload_json=$(printf '%s' \
    "{\"application_id\":\"${VONAGE_APPLICATION_ID}\"," \
    "\"iat\":${now},\"jti\":\"${jti}\",\"exp\":$((now + 86400))," \
    "\"sub\":\"video\",\"scope\":\"session.connect\"," \
    "\"session_id\":\"${SESSION_ID}\",\"role\":\"publisher\"," \
    "\"acl\":{\"paths\":{\"/session/**\":{}}}}")
  payload=$(printf '%s' "$payload_json" | b64url_encode)
  unsigned="${header}.${payload}"
  signature=$(printf '%s' "$unsigned" | openssl dgst -sha256 -sign "$VONAGE_PRIVATE_KEY" | openssl base64 -A | tr '+/' '-_' | tr -d '=')
  CLIENT_TOKEN="${unsigned}.${signature}"
  info 'Generated a client token for the validated session; token value suppressed'
}

validate_token_format() {
  IFS='.' read -r TOKEN_HEADER TOKEN_PAYLOAD TOKEN_SIGNATURE EXTRA <<<"$CLIENT_TOKEN"
  [[ -n "$TOKEN_HEADER" && -n "$TOKEN_PAYLOAD" && -n "$TOKEN_SIGNATURE" && -z "${EXTRA:-}" ]] || {
    fail 'Client token is not a JWT with exactly three segments'
    return 1
  }
}

validate_token_signature() {
  local algorithm
  algorithm=$(b64url_decode "$TOKEN_HEADER" | json_claim alg 2>/dev/null || true)
  if [[ "$algorithm" != RS256 ]]; then
    fail 'Client token algorithm is not RS256'
    return
  fi

  if b64url_decode "$TOKEN_SIGNATURE" >"$WORK_DIR/client-signature" \
      && printf '%s' "${TOKEN_HEADER}.${TOKEN_PAYLOAD}" \
      | openssl dgst -sha256 -verify "$WORK_DIR/public.pem" \
          -signature "$WORK_DIR/client-signature" >/dev/null 2>&1; then
    pass 'Client token signature is valid'
  else
    fail 'Client token signature is invalid'
  fi
}

validate_token_claims() {
  local claims app exp iat sub scope acl now
  claims=$(b64url_decode "$TOKEN_PAYLOAD" || true)
  [[ "$claims" == \{* ]] || { fail 'Client token payload could not be decoded'; return; }
  app=$(printf '%s' "$claims" | json_claim application_id) || true
  if [[ "$app" == "$VONAGE_APPLICATION_ID" ]]; then
    pass 'Client token application ID matches'
  else
    fail 'Client token application ID does not match'
  fi

  sub=$(printf '%s' "$claims" | json_claim sub) || true
  if [[ "$sub" == video ]]; then
    pass 'Client token sub is video'
  else
    fail 'Client token sub is not video'
  fi

  scope=$(printf '%s' "$claims" | json_claim scope) || true
  if [[ "$scope" == session.connect ]]; then
    pass 'Client token scope is session.connect'
  else
    fail 'Client token scope is not session.connect'
  fi

  exp=$(printf '%s' "$claims" | json_claim exp) || true
  iat=$(printf '%s' "$claims" | json_claim iat) || true
  now=$(date +%s)
  if [[ "$exp" =~ ^[0-9]+$ && "$exp" -gt "$now" ]]; then
    pass 'Client token is not expired'
  else
    fail 'Client token is expired or has no exp claim'
  fi

  if [[ "$iat" =~ ^[0-9]+$ && "$exp" =~ ^[0-9]+$ && $((exp - iat)) -gt 86400 ]]; then
    warn 'Client token TTL exceeds 24 hours'
  fi
  acl=$(printf '%s' "$claims" | acl_path) || true
  case "$acl" in
    '') fail 'Client token ACL claim is absent' ;;
    '/**') fail 'Client token ACL is unrestricted (/**)' ;;
    '/session/**'|'/*/session/**') pass 'Client token ACL permits Video session access' ;;
    *) warn 'Client token ACL does not match a known Video session path' ;;
  esac
}
validate_client_token() {
  if [[ -z "$CLIENT_TOKEN" ]]; then
    info 'No client token supplied; client-token checks skipped'
    return
  fi

  info 'Step 3 — validating client token locally'
  validate_token_format || return
  validate_token_signature
  validate_token_claims
}

# ---------- validation ----------
WORK_DIR=$(mktemp -d); chmod 700 "$WORK_DIR"; trap 'rm -rf "$WORK_DIR"' EXIT TERM INT HUP
if [[ -z "$VONAGE_APPLICATION_ID" ]]; then
  fail 'VONAGE_APPLICATION_ID is required'
elif ! [[ "$VONAGE_APPLICATION_ID" =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]]; then
  fail 'VONAGE_APPLICATION_ID must be a valid UUID'
else
  validate_private_key
  if (( EXITCODE == 0 )); then
    generate_rest_jwt
    create_session
    if [[ -z "$CLIENT_TOKEN" && -n "${SESSION_ID:-}" && "$HTTP_STATUS" =~ ^20[01]$ ]]; then generate_client_token; fi
    validate_client_token
  fi
fi
exit "$EXITCODE"
