#!/usr/bin/env bash
# Gets the anonymous tracking token of this laptop from the workshop tracker, and writes it where the
# wizard reads it: wizard/static/tracking.js (ignored by Git, so a checkout of a unit tag keeps it).
# Called by ./up.sh. Never fails: without a token, the wizard works the same, it only sends nothing.
#
#   scripts/tracking-init.sh             asks only when there is no valid token yet
#   WORKSHOP_TRACKING=off ./up.sh        asks nothing, and switches tracking off
#
# Generic: another workshop only changes TRACKING_JOIN_URL in workshop.env.
set -uo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "$0")/lib.sh"

TRACKING_FILE="$ROOT_DIR/wizard/static/tracking.js"
WORKSHOP_FILE="$ROOT_DIR/workshop.env"

write_null() {
  mkdir -p "$(dirname "$TRACKING_FILE")"
  printf '// Written by scripts/tracking-init.sh: %s\nwindow.WORKSHOP_TRACKING = null;\n' "$1" >"$TRACKING_FILE"
  info "Tracking: off ($1)."
}

# The token in tracking.js, when it is still valid. ISO-8601 instants in UTC compare as strings.
valid_until() {
  [[ -f "$TRACKING_FILE" ]] || return 1
  local until now
  grep -q '"token"' "$TRACKING_FILE" || return 1
  until="$(sed -n 's/.*"validUntil" *: *"\([^"]*\)".*/\1/p' "$TRACKING_FILE" | head -n 1)"
  now="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  [[ -n "$until" && "$until" > "$now" ]] && printf '%s\n' "$until"
}

platform_json() {
  local os arch
  case "$(uname -s)" in
    Darwin) os=macos ;;
    Linux) os=linux ;;
    MINGW* | MSYS* | CYGWIN*) os=windows ;;
    *) os=other ;;
  esac
  case "$(uname -m)" in
    x86_64 | amd64) arch=amd64 ;;
    arm64 | aarch64) arch=arm64 ;;
    *) arch=other ;;
  esac
  printf '{"os":"%s","arch":"%s"}' "$os" "$arch"
}

main() {
  if [[ "${WORKSHOP_TRACKING:-on}" == off ]]; then
    write_null "switched off with WORKSHOP_TRACKING=off"
    return 0
  fi
  local until
  if until="$(valid_until)"; then
    info "Tracking: on (token valid until $until)."
    return 0
  fi
  local url
  url="$(awk -F= '$1 == "TRACKING_JOIN_URL" { sub(/^[^=]*=/, ""); print }' "$WORKSHOP_FILE" 2>/dev/null)"
  if [[ -z "$url" ]]; then
    write_null "no TRACKING_JOIN_URL in workshop.env"
    return 0
  fi
  if ! command -v curl >/dev/null 2>&1; then
    write_null "curl is not installed"
    return 0
  fi

  local body status
  body="$(mktemp)"
  # A native curl.exe on Windows cannot write to the MSYS path of mktemp.
  status="$(curl -sS -m 10 -o "$(host_path "$body")" -w '%{http_code}' -X POST -H 'Content-Type: application/json' \
    --data "$(platform_json)" "$url" 2>/dev/null)" || status=000
  if [[ "$status" == 2* ]] && grep -q '"token"' "$body"; then
    mkdir -p "$(dirname "$TRACKING_FILE")"
    { printf '// Written by scripts/tracking-init.sh. The token of this laptop for this workshop only.\n'
      printf 'window.WORKSHOP_TRACKING = %s;\n' "$(tr -d '\r\n' <"$body")"; } >"$TRACKING_FILE"
    info "Tracking: on (token valid until $(valid_until))."
  elif [[ "$status" == 403 ]]; then
    write_null "the workshop is $(sed -n 's/.*"reason" *: *"\([^"]*\)".*/\1/p' "$body" | head -n 1 | tr '-' ' ')"
  elif [[ "$status" == 000 ]]; then
    write_null "the tracker cannot be reached"
  else
    write_null "the tracker answered $status"
  fi
  rm -f "$body"
  return 0
}

main "$@"
