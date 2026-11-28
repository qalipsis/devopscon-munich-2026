#!/usr/bin/env bash
# Runs one campaign in the published QALIPSIS image, next to the sandbox.
# The campaign verdict is the exit code of this script.
#
#   ./run.sh http-only
#   ./run.sh end-to-end
#   ./run.sh end-to-end workshop.e2e.p99=1s      one threshold, for this run only
#   ./run.sh end-to-end,dlq-watch                 several scenarios in the same campaign
#   ./run.sh end-to-end workshop.timeout=90s      stop the campaign after 90 s at the latest
#
# The thresholds come from gate.env. The JUnit and the HTML reports land in reports/<scenario>/, or
# reports/<scenario>+<scenario>/ for several scenarios.
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "$0")/scripts/lib.sh"

# Hard limit of a campaign: QALIPSIS stops it after this time, whatever its scenarios still wait for. The
# longest run of the workshop, end-to-end with the defaults, takes about 95 s.
TIMEOUT_KEY=workshop.timeout
DEFAULT_TIMEOUT=2m

usage() {
  printf 'Usage: ./run.sh <scenario>[,<scenario>...] [key=value ...]\n\nScenarios: %s\n' "${SCENARIOS[*]:-none yet}" >&2
  exit 2
}

# True when every name of the comma-separated list $1 is a scenario.
has_scenarios() {
  local names name
  IFS=, read -ra names <<<"$1"
  [[ ${#names[@]} -gt 0 ]] || return 1
  for name in "${names[@]}"; do
    has_scenario "$name" || return 1
  done
}

main() {
  require docker
  local scenario="${1:-}"
  [[ -n "$scenario" ]] || usage
  shift
  has_scenarios "$scenario" || usage
  # One folder per campaign: "end-to-end,dlq-watch" -> reports/end-to-end+dlq-watch/
  local folder="${scenario//,/+}"

  read_gate_settings
  override_gate_settings "$@"

  local args=() setting timeout
  timeout="$(setting "$TIMEOUT_KEY" "$DEFAULT_TIMEOUT" "${GATE_SETTINGS[@]}")"
  for setting in "${GATE_SETTINGS[@]}"; do
    args+=(-c "$setting")
  done
  args+=(-c "campaign.configuration.validation.max-execution-duration=$timeout")
  args+=(-c "report.export.junit.enabled=true" -c "report.export.junit.folder=/reports/$folder")
  args+=(-c "report.export.html.enabled=true" -c "report.export.html.folder=/reports/$folder")
  # The live report needs a terminal. Without one (a pipe, a CI, an IDE), its renderer keeps a core busy and
  # slows the campaign down: the summary printed at the end says the same.
  [[ -t 1 ]] || args+=(-c "report.export.console-live.enabled=false")

  mkdir -p "$ROOT_DIR/reports"
  warn_pending_orders
  info "Scenario $scenario, stopped after $timeout at the latest, with:"
  print_gate_settings
  info ""

  local status=0 since
  since="$(mktemp)"
  # Expanded now: the trap runs after main returned, when the local variable is gone.
  # shellcheck disable=SC2064
  trap "rm -f '$since'" EXIT
  COMPOSE_PROFILES=loadtest compose run --rm \
    -v "$ROOT_DIR/reports:/reports" \
    loadtest --autostart -s "$scenario" "${args[@]}" || status=$?
  "$ROOT_DIR/scripts/summary.sh" "$folder" "$status" "$since" "${GATE_SETTINGS[@]}" || { [[ $status -ne 0 ]] || status=1; }
  return $status
}

main "$@"
