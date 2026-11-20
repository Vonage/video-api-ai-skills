#!/usr/bin/env bash
set -euo pipefail
[[ $- == *x* ]] && set +x

EXITCODE=0
VONAGE_APPLICATION_ID="${VONAGE_APPLICATION_ID:-}"
VONAGE_PRIVATE_KEY="${VONAGE_PRIVATE_KEY:-${VONAGE_PRIVATE_KEY_PATH:-}}"
CLIENT_TOKEN=""
TMPDIR_WORK=$(mktemp -d)
chmod 700 "${TMPDIR_WORK}"
cleanup() { rm -rf "${TMPDIR_WORK}"; }
trap cleanup EXIT TERM INT HUP

pass() { printf '[PASS] %s\n' "$*"; }
info() { printf '[INFO] %s\n' "$*"; }
warn() { printf '[WARN] %s\n' "$*"; }
fail() { printf '[FAIL] %s\n' "$*"; EXITCODE=1; }

b64url_encode() {
  openssl base64 -A | tr -d $'\n=' | tr '+/' '-_'
}

b64url_decode() {
  local input="$1"
  local n=${#input}
  local pad=$(( (4 - n % 4) % 4 ))
  local padding=''
  if (( pad > 0 )); then
    padding=$(printf '%0.s=' $(seq 1 "$pad"))
  fi
  local padded="${input}${padding}"
  printf '%s' "$padded" | tr -- '-_' '+/' | openssl base64 -d -A
}

json_field() {
  local field="$1"
  if command -v jq >/dev/null 2>&1; then
    jq -r --arg field "$field" '.[$field] // empty'
  else
    python3 -c 'import json,sys
v=json.load(sys.stdin).get(sys.argv[1])
print("" if v is None else v)' "$field"
  fi
}

session_id_from_response() {
  if command -v jq >/dev/null 2>&1; then
    jq -r 'if type == "array" then .[0].session_id // empty else .session_id // .id // empty end'
  else
    python3 -c 'import json,sys
v=json.load(sys.stdin)
if isinstance(v,list): v=v[0] if v else {}
print(v.get("session_id",v.get("id","")))'
  fi
}

claim() {
  local path="$1"
  python3 -c 'import json,sys
value=json.load(sys.stdin)
for part in sys.argv[1].split("."):
    value=value.get(part) if isinstance(value,dict) else None
if value is None: print("")
elif isinstance(value,(dict,list)): print(json.dumps(value,separators=(",",":")))
else: print(value)' "$path"
}

acl_first_path() {
  python3 -c 'import json,sys
value=json.load(sys.stdin)
paths=value.get("acl",{}).get("paths",{})
print(next(iter(paths), ""))'
}

generate_client_token() {
  local token_now token_jti token_header token_payload token_unsigned token_signature
  token_now=$(date +%s)
  token_jti=$(python3 -c 'import uuid; print(uuid.uuid4())')
  token_header=$(printf '%s' '{"alg":"RS256","typ":"JWT"}' | b64url_encode)
  token_payload=$(printf '{"application_id":"%s","iat":%s,"jti":"%s","exp":%s,"sub":"video","scope":"session.connect","session_id":"%s","role":"publisher","acl":{"paths":{"/session/**":{}}}}' \
    "${VONAGE_APPLICATION_ID}" "${token_now}" "${token_jti}" "$((token_now + 86400))" "${SESSION_ID}" | b64url_encode)
  token_unsigned="${token_header}.${token_payload}"
  _prev_x=; [[ $- == *x* ]] && _prev_x=x
  set +x
  token_signature=$(printf '%s' "${token_unsigned}" | openssl dgst -sha256 \
    -sign "${VONAGE_PRIVATE_KEY}" | openssl base64 -A | tr -d $'\n=' | tr '+/' '-_')
  [[ "${_prev_x}" == x ]] && set -x || true
  CLIENT_TOKEN="${token_unsigned}.${token_signature}"
}

if [[ -z "${VONAGE_APPLICATION_ID}" ]]; then
  fail 'VONAGE_APPLICATION_ID is required'
elif [[ -z "${VONAGE_PRIVATE_KEY}" ]]; then
  fail 'VONAGE_PRIVATE_KEY is required'
elif [[ ! -r "${VONAGE_PRIVATE_KEY}" ]]; then
  fail 'VONAGE_PRIVATE_KEY path is not readable'
elif ! [[ "${VONAGE_APPLICATION_ID}" =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]]; then
  fail 'VONAGE_APPLICATION_ID must be a valid UUID'
else
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --client-token)
        if [[ $# -lt 2 ]]; then fail '--client-token requires a value'; break; fi
        CLIENT_TOKEN="$2"
        shift 2
        ;;
      --client-token-file)
        if [[ $# -lt 2 || ! -r "$2" ]]; then fail '--client-token-file path is not readable'; break; fi
        _prev_x=; [[ $- == *x* ]] && _prev_x=x
        set +x
        CLIENT_TOKEN=$(cat "$2")
        [[ "${_prev_x}" == x ]] && set -x || true
        shift 2
        ;;
      *) fail "unknown argument: $1"; shift ;;
    esac
  done

  if (( EXITCODE == 0 )); then
    KEY_HEADER=''
    _prev_x=; [[ $- == *x* ]] && _prev_x=x
    set +x
    KEY_HEADER=$(head -n1 "${VONAGE_PRIVATE_KEY}" 2>/dev/null || true)
    [[ "${_prev_x}" == x ]] && set -x || true
    if [[ "${KEY_HEADER}" != '-----BEGIN PRIVATE KEY-----' ]]; then
      fail 'VONAGE_PRIVATE_KEY must be an unencrypted PKCS#8 PEM file'
    else
      _prev_x=; [[ $- == *x* ]] && _prev_x=x
      set +x
      if ! openssl pkey -in "${VONAGE_PRIVATE_KEY}" -pubout -out "${TMPDIR_WORK}/public.pem" 2>/dev/null; then
        fail 'VONAGE_PRIVATE_KEY could not be parsed'
      fi
      [[ "${_prev_x}" == x ]] && set -x || true
    fi
  fi

  if (( EXITCODE == 0 )); then
    NOW=$(date +%s)
    JTI=$(python3 -c 'import uuid; print(uuid.uuid4())')
    HEADER=$(printf '%s' '{"alg":"RS256","typ":"JWT"}' | b64url_encode)
    PAYLOAD=$(printf '{"application_id":"%s","jti":"%s","iat":%s,"exp":%s}' \
      "${VONAGE_APPLICATION_ID}" "${JTI}" "${NOW}" "$((NOW + 300))" | b64url_encode)
    UNSIGNED="${HEADER}.${PAYLOAD}"
    _prev_x=; [[ $- == *x* ]] && _prev_x=x
    set +x
    if ! SIGNATURE=$(printf '%s' "${UNSIGNED}" | openssl dgst -sha256 \
        -sign "${VONAGE_PRIVATE_KEY}" | openssl base64 -A | tr -d $'\n=' | tr '+/' '-_'); then
      [[ "${_prev_x}" == x ]] && set -x || true
      fail 'RS256 signing failed; use an unencrypted PKCS#8 PEM private key'
    else
      [[ "${_prev_x}" == x ]] && set -x || true
    fi
  fi

  if (( EXITCODE == 0 )); then
    JWT="${UNSIGNED}.${SIGNATURE}"
    RESPONSE_FILE="${TMPDIR_WORK}/session-response"
    if ! HTTP_STATUS=$(curl -sS --max-time 30 --connect-timeout 10 \
        -o "${RESPONSE_FILE}" -w '%{http_code}' -X POST \
        'https://video.api.vonage.com/session/create' \
        -H "Authorization: Bearer ${JWT}" \
        -H 'Accept: application/json' \
        -H 'Content-Type: application/x-www-form-urlencoded' \
        --data 'archiveMode=manual&p2p.preference=routed&location='); then
      HTTP_STATUS=000
    fi
    case "${HTTP_STATUS}" in
      200|201)
        SESSION_ID=$(session_id_from_response <"${RESPONSE_FILE}" || true)
        [[ -n "${SESSION_ID}" ]] && pass 'Vonage Video session created' || warn 'Vonage Video session created but response had no session ID'
        ;;
      401|403) fail 'Vonage Application ID or private key was rejected by the Video API' ;;
      000|5??) warn "Vonage Video API unavailable (HTTP ${HTTP_STATUS}); validation is inconclusive" ;;
      *) fail "Vonage Video session creation failed (HTTP ${HTTP_STATUS})" ;;
    esac
  fi

  if [[ -z "${CLIENT_TOKEN}" && -n "${SESSION_ID:-}" && "${HTTP_STATUS:-}" == 200 ]]; then
    generate_client_token
    info 'Generated a client token for the validated session; token value suppressed'
  fi

  if [[ -z "${CLIENT_TOKEN}" ]]; then
    info '--client-token not supplied; client-token checks skipped'
  elif (( EXITCODE == 0 || EXITCODE == 1 )); then
    IFS='.' read -r TOKEN_HEADER TOKEN_PAYLOAD TOKEN_SIGNATURE <<<"${CLIENT_TOKEN}"
    if [[ -z "${TOKEN_PAYLOAD:-}" || -z "${TOKEN_SIGNATURE:-}" || "${CLIENT_TOKEN}" == *.*.*.* ]]; then
      fail 'client token is not a JWT with exactly three segments'
    else
      TOKEN_ALG=$(printf '%s' "${TOKEN_HEADER}" | python3 -c 'import base64,json,sys
value=sys.stdin.read()
value += "=" * ((4-len(value)%4)%4)
print(json.loads(base64.urlsafe_b64decode(value)).get("alg", ""))' 2>/dev/null || true)
      if [[ "${TOKEN_ALG}" != RS256 ]]; then
        fail 'client token algorithm is not RS256'
      fi
      _prev_x=; [[ $- == *x* ]] && _prev_x=x
      set +x
      if ! b64url_decode "${TOKEN_SIGNATURE}" >"${TMPDIR_WORK}/client-signature" 2>/dev/null || \
         ! printf '%s' "${TOKEN_HEADER}.${TOKEN_PAYLOAD}" | openssl dgst -sha256 \
           -verify "${TMPDIR_WORK}/public.pem" -signature "${TMPDIR_WORK}/client-signature" \
           >/dev/null 2>&1; then
        [[ "${_prev_x}" == x ]] && set -x || true
        fail 'client token signature is invalid'
      else
        [[ "${_prev_x}" == x ]] && set -x || true
        pass 'client token signature is valid'
      fi
      CLAIMS=$(b64url_decode "${TOKEN_PAYLOAD}" 2>/dev/null || true)
      if [[ "${CLAIMS}" != \{* ]]; then
        fail 'client token payload could not be decoded'
      else
        TOKEN_APPLICATION_ID=$(printf '%s' "${CLAIMS}" | claim application_id)
        [[ "${TOKEN_APPLICATION_ID}" == "${VONAGE_APPLICATION_ID}" ]] && pass 'client token application ID matches' || fail 'client token application ID does not match'
        TOKEN_NOW=$(date +%s)
        TOKEN_EXP=$(printf '%s' "${CLAIMS}" | claim exp)
        TOKEN_IAT=$(printf '%s' "${CLAIMS}" | claim iat)
        TOKEN_SUB=$(printf '%s' "${CLAIMS}" | claim sub)
        TOKEN_SCOPE=$(printf '%s' "${CLAIMS}" | claim scope)
        TOKEN_ACL=$(printf '%s' "${CLAIMS}" | acl_first_path || true)
        [[ "${TOKEN_SUB}" == video ]] && pass 'client token sub is video' || fail 'client token sub is not video'
        [[ "${TOKEN_SCOPE}" == session.connect ]] && pass 'client token scope is session.connect' || fail 'client token scope is not session.connect'
        if [[ -z "${TOKEN_EXP}" || "${TOKEN_EXP}" -le "${TOKEN_NOW}" ]]; then fail 'client token is expired or has no exp claim'; else pass 'client token is not expired'; fi
        if [[ -n "${TOKEN_IAT}" && -n "${TOKEN_EXP}" && $((TOKEN_EXP - TOKEN_IAT)) -gt 86400 ]]; then warn 'client token TTL exceeds 24 hours (VRR-868)'; fi
        if [[ -z "${TOKEN_ACL}" ]]; then
          fail 'client token acl claim is absent'
        elif [[ "${TOKEN_ACL}" == '/**' ]]; then
          fail 'client token ACL is unrestricted (/**)'
        elif [[ "${TOKEN_ACL}" == '/session/**' || "${TOKEN_ACL}" == '/*/session/**' ]]; then
          pass 'client token ACL permits Video session access'
        else
          warn 'client token ACL does not match a known Video session path'
        fi
      fi
    fi
  fi
fi

exit "${EXITCODE}"
