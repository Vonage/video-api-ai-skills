#!/usr/bin/env bash
set -euo pipefail
[[ $- == *x* ]] && set +x

EXITCODE=0
BASE_URL="${BASE_URL:-https://api.opentok.com}"
OPENTOK_API_KEY="${OPENTOK_API_KEY:-${PROJECT_ID:-${API_KEY:-}}}"
OPENTOK_API_SECRET="${OPENTOK_API_SECRET:-${API_SECRET:-}}"
SESSION_ID="${SESSION_ID:-}"
OPENTOK_TOKEN="${OPENTOK_TOKEN:-}"
LOCATION="${LOCATION:-10.1.200.30}"
JWT_TTL_SECONDS=300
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

_jq() {
  if command -v jq >/dev/null 2>&1; then
    jq "$@"
  else
    python3 -c 'import json,sys
value=json.load(sys.stdin)
path=sys.argv[1].lstrip(".").split(".")
for part in path:
    value=value.get(part) if isinstance(value,dict) else None
if value is None:
    print("null")
elif isinstance(value,bool):
    print(str(value).lower())
elif isinstance(value,(dict,list)):
    print(json.dumps(value,separators=(",",":")))
else:
    print(value)' "${1#-r }"
  fi
}

json_field() {
  local field="$1"
  if command -v jq >/dev/null 2>&1; then
    jq -r --arg field "$field" 'if type == "array" then .[0][$field] // empty else .[$field] // empty end'
  else
    python3 -c 'import json,sys
v=json.load(sys.stdin)
if isinstance(v,list): v=v[0] if v else {}
v=v.get(sys.argv[1])
print("" if v is None else v)' "$field"
  fi
}

request() {
  local method="$1" url="$2" body_file="$3"
  if ! HTTP_STATUS=$(curl -sS --max-time 30 --connect-timeout 10 \
      -o "${body_file}" -w '%{http_code}' -X "${method}" \
      -H "X-OPENTOK-AUTH: ${JWT}" "${url}"); then
    HTTP_STATUS=000
  fi
}

t1_field() {
  local field="$1"
  python3 -c 'from urllib.parse import parse_qs
import sys
print(parse_qs(sys.stdin.read(), keep_blank_values=True).get(sys.argv[1], [""])[0])' "$field"
}

validate_t1_token() {
  local encoded decoded metadata payload supplied_signature expected_signature partner_id token_session token_exp
  encoded="${OPENTOK_TOKEN#T1==}"
  decoded=$(printf '%s' "${encoded}" | openssl base64 -d -A 2>/dev/null || true)
  if [[ "${decoded}" != *:* ]]; then
    fail 'OpenTok T1 token could not be decoded'
    return
  fi
  metadata="${decoded%%:*}"
  payload="${decoded#*:}"
  partner_id=$(printf '%s' "${metadata}" | sed -n 's/^partner_id=\([^&]*\)&sig=.*/\1/p')
  supplied_signature=$(printf '%s' "${metadata}" | sed -n 's/^partner_id=[^&]*&sig=\([0-9a-fA-F]*\)$/\1/p')
  if [[ -z "${partner_id}" || -z "${supplied_signature}" ]]; then
    fail 'OpenTok T1 token metadata is invalid'
    return
  fi
  if [[ "${partner_id}" != "${OPENTOK_API_KEY}" ]]; then
    fail 'OpenTok T1 token belongs to a different project'
  else
    pass 'OpenTok T1 token project matches the API key'
  fi
  _prev_x=; [[ $- == *x* ]] && _prev_x=x
  set +x
  expected_signature=$(printf '%s' "${payload}" | openssl dgst -sha1 -hmac "${OPENTOK_API_SECRET}" -hex | sed 's/^.*= //')
  [[ "${_prev_x}" == x ]] && set -x || true
  if [[ "${supplied_signature}" == "${expected_signature}" ]]; then
    pass 'OpenTok T1 token signature is valid'
  else
    fail 'OpenTok T1 token signature is invalid'
  fi
  token_session=$(printf '%s' "${payload}" | t1_field session_id)
  token_exp=$(printf '%s' "${payload}" | t1_field expire_time)
  if [[ -z "${SESSION_ID}" ]]; then
    fail 'OpenTok T1 validation requires SESSION_ID for session binding'
  elif [[ "${token_session}" == "${SESSION_ID}" ]]; then
    pass 'OpenTok T1 token session matches SESSION_ID'
  else
    fail 'OpenTok T1 token session does not match SESSION_ID'
  fi
  if [[ -z "${token_exp}" || "${token_exp}" -le "${NOW}" ]]; then
    fail 'OpenTok T1 token is expired or has no expire_time'
  else
    pass 'OpenTok T1 token is not expired'
  fi
}

validate_opentok_jwt() {
  local header payload signature unsigned expected claims exp iat scope issuer
  IFS='.' read -r header payload signature <<<"${OPENTOK_TOKEN}"
  unsigned="${header}.${payload}"
  _prev_x=; [[ $- == *x* ]] && _prev_x=x
  set +x
  expected=$(printf '%s' "${unsigned}" | openssl dgst -sha256 -hmac "${OPENTOK_API_SECRET}" -binary | b64url_encode)
  [[ "${_prev_x}" == x ]] && set -x || true
  if [[ "${signature}" == "${expected}" ]]; then
    pass 'OpenTok JWT signature is valid'
  else
    fail 'OpenTok JWT signature is invalid'
  fi
  claims=$(b64url_decode "${payload}" 2>/dev/null || true)
  if [[ "${claims}" != \{* ]]; then
    fail 'OpenTok JWT payload could not be decoded'
    return
  fi
  issuer=$(printf '%s' "${claims}" | json_field iss || true)
  [[ "${issuer}" == "${OPENTOK_API_KEY}" ]] && pass 'OpenTok JWT project matches the API key' || fail 'OpenTok JWT project does not match the API key'
  exp=$(printf '%s' "${claims}" | json_field exp || true)
  iat=$(printf '%s' "${claims}" | json_field iat || true)
  scope=$(printf '%s' "${claims}" | json_field scope || true)
  if [[ -z "${exp}" || "${exp}" -le "${NOW}" ]]; then fail 'OpenTok JWT client token is expired or has no exp claim'; else pass 'OpenTok JWT client token is not expired'; fi
  if [[ -n "${iat}" && -n "${exp}" && $((exp - iat)) -gt 86400 ]]; then warn 'OpenTok JWT client token TTL exceeds 24 hours (VRR-868)'; fi
  [[ "${scope}" == session.connect ]] && pass 'OpenTok JWT client token scope is session.connect' || fail 'OpenTok JWT client token scope is not session.connect'
}

if [[ -z "${OPENTOK_API_KEY}" || -z "${OPENTOK_API_SECRET}" ]]; then
  fail 'OPENTOK_API_KEY and OPENTOK_API_SECRET are required'
elif ! [[ "${OPENTOK_API_KEY}" =~ ^[0-9]+$ ]]; then
  fail 'OPENTOK_API_KEY must be numeric'
else
  NOW=$(date +%s)
  HEADER=$(printf '%s' '{"alg":"HS256","typ":"JWT"}' | b64url_encode)
  PAYLOAD=$(printf '{"iss":"%s","ist":"project","iat":%s,"exp":%s}' \
    "${OPENTOK_API_KEY}" "${NOW}" "$((NOW + JWT_TTL_SECONDS))" | b64url_encode)
  UNSIGNED="${HEADER}.${PAYLOAD}"
  local_x=; [[ $- == *x* ]] && local_x=x
  set +x
  SIGNATURE=$(printf '%s' "${UNSIGNED}" | openssl dgst -sha256 \
    -hmac "${OPENTOK_API_SECRET}" -binary | b64url_encode)
  [[ "${local_x}" == x ]] && set -x || true
  JWT="${UNSIGNED}.${SIGNATURE}"

  BODY_FILE="${TMPDIR_WORK}/response"
  request POST "${BASE_URL}/session/create" "${BODY_FILE}"
  case "${HTTP_STATUS}" in
    200)
      pass 'OpenTok API key and secret authenticated'
      if [[ -z "${SESSION_ID}" ]]; then
        SESSION_ID=$(json_field session_id <"${BODY_FILE}" || true)
      fi
      ;;
    401|403) fail 'OpenTok authentication rejected by the API' ;;
    000|5??) warn "OpenTok API unavailable (HTTP ${HTTP_STATUS}); validation is inconclusive" ;;
    *) fail "OpenTok session creation failed (HTTP ${HTTP_STATUS})" ;;
  esac

  if [[ -n "${SESSION_ID}" && "${HTTP_STATUS}" == 200 ]]; then
    request GET "${BASE_URL}/v2/project/${OPENTOK_API_KEY}/session/${SESSION_ID}/connection" "${TMPDIR_WORK}/connection"
    case "${HTTP_STATUS}" in
      200) pass 'OpenTok session connection check passed' ;;
      401|403) fail 'OpenTok session connection check was unauthorized' ;;
      404)
        if grep -qi 'No clients are actively connected' "${TMPDIR_WORK}/connection" 2>/dev/null; then
          pass 'OpenTok session is valid; no clients are actively connected'
        else
          fail 'OpenTok session connection check failed (HTTP 404)'
        fi
        ;;
      000|5??) warn "OpenTok connection check unavailable (HTTP ${HTTP_STATUS})" ;;
      *) fail "OpenTok session connection check failed (HTTP ${HTTP_STATUS})" ;;
    esac
  fi

  if [[ -n "${OPENTOK_TOKEN}" ]]; then
    if [[ "${OPENTOK_TOKEN}" == T1==* ]]; then
      validate_t1_token
    elif [[ "${OPENTOK_TOKEN}" == *.*.* ]]; then
      validate_opentok_jwt
    else
      fail 'OpenTok client token is neither a JWT nor a legacy T1 token'
    fi
  else
    info 'No OpenTok client token supplied; token checks skipped'
  fi
fi

exit "${EXITCODE}"
