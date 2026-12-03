#!/usr/bin/env bash
# Prints the verdict of the last campaign of a scenario, the failed steps with their message, and the
# numbers of the gate checklist: HTTP p99, end-to-end p99, maximum consumer lag, dead-letter records by reason.
# Called by ./run.sh and ./gate.sh after the campaign, so the result is readable without the live report,
# which QALIPSIS shows only in a terminal.
#
#   scripts/summary.sh <scenario> <exit code of the campaign> <file created before the campaign> [key=value...]
#
# The key=value arguments are the settings of the campaign: the summary of ramp reads its steps from them.
#
# The verdict and the failures come from the JUnit report in reports/<scenario>/. The numbers come from
# InfluxDB, through the container of the sandbox; without it (a pipeline), they are left out.
#
# Exits with 1 when the scenario has a gate on the consumer lag but never read it: a gate that cannot measure
# must not pass. Otherwise exits with 0.
set -uo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "$0")/lib.sh"

# Exit code of QALIPSIS when the campaign ran, but an assertion failed.
ASSERTION_FAILED=201

# Newest JUnit report of the scenario, written after the file $2: a report of an earlier run says nothing.
latest_report() {
  local file newest=""
  for file in "$ROOT_DIR/reports/$1"/*.xml; do
    [[ -f "$file" && "$file" -nt "$2" ]] || continue
    [[ -z "$newest" || "$file" -nt "$newest" ]] && newest="$file"
  done
  printf '%s\n' "$newest"
}

# "  <step>: <message>" for every failed step of the report.
failed_steps() {
  awk '
    /<testcase / { match($0, /name="[^"]*"/); step = substr($0, RSTART + 6, RLENGTH - 7) }
    /<failure / {
      match($0, /message="[^"]*"/); message = substr($0, RSTART + 9, RLENGTH - 10)
      gsub(/&quot;/, "\"", message); gsub(/&lt;/, "<", message); gsub(/&gt;/, ">", message); gsub(/&amp;/, "\\&", message)
      printf "  %s: %s\n", step, message
    }
  ' "$1"
}

# True when the report has the poll of the consumer lag, and that poll never succeeded.
lag_not_measured() {
  awk '
    /<testcase / { in_poll = ($0 ~ /name="poll-consumer-lag"/) }
    in_poll && /influxdb-poll-successes \(counter\)/ { found = 1; if ($0 ~ /count=0([^0-9]|$)/) unmeasured = 1 }
    END { exit !(found && unmeasured) }
  ' "$1"
}

# Flux query in the InfluxDB container, as CSV. Fails quietly when the sandbox is not there.
influx_csv() {
  compose exec -T influxdb influx query --org qalipsis --raw "$1" </dev/null 2>/dev/null | tr -d '\r'
}

# "<measurement>,<value>" lines: p99 of the latency timers (µs), maximum of the consumer lag.
ledger_numbers() {
  influx_csv "from(bucket: \"workshop\")
    |> range(start: -3h)
    |> filter(fn: (r) => r.campaign == \"$1\")
    |> filter(fn: (r) =>
        (r.scope == \"campaign\" and r._field == \"percentile_99.0\"
          and (r._measurement == \"qalipsis.http-latency\" or r._measurement == \"qalipsis.end-to-end-latency\"))
        or (r.scope == \"period\" and r._field == \"value\" and r._measurement == \"qalipsis.kafka-consumer-lag\"))
    |> group(columns: [\"_measurement\"])
    |> max()" |
    awk -F, '$1 == "" && $0 ~ /qalipsis\./ {
      for (i = 1; i <= NF; i++) { if ($i ~ /^qalipsis\./) name = $i; if ($i ~ /^-?[0-9.]+(e[+-]?[0-9]+)?$/) value = $i }
      print name "," value
    }'
}

# Orders the persister sent to the dead-letter topic between the start of the campaign ($2, RFC 3339) and
# $3 seconds later. Empty when the sandbox does not answer.
dead_lettered() {
  influx_csv "import \"date\"
    start = time(v: \"$1\")
    from(bucket: \"workshop\")
    |> range(start: start, stop: date.add(d: ${2}s, to: start))
    |> filter(fn: (r) => r._measurement == \"persist_dlq\" and r._field == \"value\")
    |> group()
    |> sum()" | awk -F, '$1 == "" && $NF ~ /^[0-9.]+$/ { printf "%.0f\n", $NF }' | tail -n 1
}

# $2 is true when the lag was not measured: its gauge then holds a meaningless 0.
print_numbers() {
  local name value
  while IFS=, read -r name value; do
    case "$name" in
      qalipsis.http-latency) printf '  HTTP p99            %s ms\n' "$(awk -v v="$value" 'BEGIN { printf "%.0f", v / 1000 }')" ;;
      qalipsis.end-to-end-latency) printf '  End-to-end p99      %s ms\n' "$(awk -v v="$value" 'BEGIN { printf "%.0f", v / 1000 }')" ;;
      qalipsis.kafka-consumer-lag) [[ "$2" == true ]] || printf '  Max consumer lag    %s orders\n' "$(awk -v v="$value" 'BEGIN { printf "%.0f", v }')" ;;
    esac
  done < <(ledger_numbers "$1")
}

# The persister keeps retrying after the last order is sent: the window covers the campaign plus that time.
DLQ_GRACE_SECONDS=60

print_dead_lettered() {
  local start seconds count
  start="$(sed -n 's/.*<testsuite id=[^>]* timestamp="\([^"]*\)".*/\1/p' "$1" | head -n 1)"
  seconds="$(sed -n 's/.*<testsuite id=[^>]* time="\([0-9]*\)".*/\1/p' "$1" | head -n 1)"
  [[ -n "$start" && -n "$seconds" ]] || return 0
  count="$(dead_lettered "$start" "$((seconds + DLQ_GRACE_SECONDS))")"
  [[ -n "$count" ]] && printf '  Dead-letter topic   %s orders (sent by the persister during the run)\n' "$count"
}

# Time between the start of the campaign and its first minion: campaign.start-offset of qalipsis.yml.
START_OFFSET_SECONDS=5

# Seconds of a duration such as 10s, 2m or 500ms (rounded down).
seconds_of() {
  case "$1" in
    *ms) echo $((${1%ms} / 1000)) ;;
    *s) echo "${1%s}" ;;
    *m) echo $((${1%m} * 60)) ;;
    *) echo "$1" ;;
  esac
}

# "<step>,<highest lag>" for each step of the ramp: the lag of the persister, read by Telegraf every 2 s, summed over
# the partitions. $1 is the start of the campaign (RFC 3339), $2 the hold of a step in seconds, $3 the step count.
lag_per_step() {
  influx_csv "import \"date\"
    first = date.add(d: ${START_OFFSET_SECONDS}s, to: time(v: \"$1\"))
    from(bucket: \"workshop\")
    |> range(start: first, stop: date.add(d: $(($2 * $3))s, to: first))
    |> filter(fn: (r) => r._measurement == \"kafka_consumergroup_lag\" and r.consumergroup == \"persister\" and r.topic == \"orders\")
    |> group(columns: [\"_time\"])
    |> sum()
    |> group()
    |> map(fn: (r) => ({_value: r._value, step: (int(v: r._time) - int(v: first)) / $(($2 * 1000000000))}))
    |> group(columns: [\"step\"])
    |> max()
    |> group()" |
    awk -F, '
      $1 == "" && $0 ~ /_value/ { for (i = 1; i <= NF; i++) { if ($i == "_value") v = i; if ($i == "step") s = i }; next }
      $1 == "" && v && $s ~ /^[0-9]+$/ { printf "%d,%.0f\n", $s, $v }'
}

# One line per step of ramp, and the knee: the first rate the persister could not keep up with, that is where
# more than one second of orders waited in Kafka. $1 is the report, then the settings of the campaign.
print_ramp_steps() {
  local report="$1" start first step max hold rate lags kept="" knee="" lag index=0
  shift
  first="$(setting workshop.ramp.start 100 "$@")"
  step="$(setting workshop.ramp.step 100 "$@")"
  max="$(setting workshop.ramp.max 400 "$@")"
  hold="$(seconds_of "$(setting workshop.ramp.hold 10s "$@")")"
  start="$(sed -n 's/.*<testsuite id=[^>]* timestamp="\([^"]*\)".*/\1/p' "$report" | head -n 1)"
  [[ -n "$start" && "$step" -gt 0 && "$hold" -gt 0 ]] || return 0
  lags="$(lag_per_step "$start" "$hold" "$(((max - first) / step + 1))")"
  [[ -n "$lags" ]] || return 0
  info ""
  info "Steps of the ramp (highest consumer lag during each step of $hold s):"
  for ((rate = first; rate <= max; rate += step)); do
    lag="$(awk -F, -v i="$index" '$1 == i { print $2 }' <<<"$lags")"
    index=$((index + 1))
    [[ -n "$lag" ]] || continue
    if [[ "$lag" -lt "$rate" ]]; then
      printf '  %4d orders/s   lag %6d   kept up\n' "$rate" "$lag"
      [[ -n "$knee" ]] || kept="$rate"
    else
      printf '  %4d orders/s   lag %6d   fell behind\n' "$rate" "$lag"
      [[ -n "$knee" ]] || knee="$rate"
    fi
  done
  if [[ -z "$knee" ]]; then
    info "No knee up to $max orders/s: raise workshop.ramp.max and run again."
  elif [[ -z "$kept" ]]; then
    info "The knee is below $knee orders/s: lower workshop.ramp.start and run again."
  else
    info "Knee: between $kept and $knee orders/s. For line 6 of the checklist, the measured rate is $kept."
  fi
}

main() {
  local scenario="$1" status="$2" since="$3" report campaign
  shift 3
  report="$(latest_report "$scenario" "$since")"
  info ""
  info "======== Result of $scenario ========"
  if [[ -z "$report" ]]; then
    info "Verdict: FAILED (exit code $status): the campaign did not run, so there is no report."
    info "Read the messages above. If QALIPSIS could not start, check ./logs.sh qalipsis"
    info "If Gradle says 'Timeout has been exceeded', the campaign took far longer than workshop.duration:"
    info "the load generator could not keep up. Close other programs, or give Docker more CPU, and run again."
    return 0
  fi
  campaign="$(sed -n 's/.*<testsuites id="\([^"]*\)".*/\1/p' "$report" | head -n 1)"

  local unmeasured=false
  lag_not_measured "$report" && unmeasured=true
  if [[ "$status" == 0 && "$unmeasured" == false ]]; then
    info "Verdict: PASSED (exit code 0)"
  elif [[ "$status" == 0 ]]; then
    info "Verdict: FAILED (exit code 1): the consumer lag could not be read from InfluxDB, so its gate checked nothing."
    info "  Check workshop.influx.url and workshop.influx.password, and that InfluxDB runs: ./logs.sh influxdb"
  else
    local failures
    failures="$(failed_steps "$report")"
    if [[ -n "$failures" ]]; then
      info "Verdict: FAILED (exit code $status$([[ "$status" == "$ASSERTION_FAILED" ]] && echo ": an assertion failed"))"
      info "$failures"
    else
      info "Verdict: FAILED (exit code $status)"
      info "  No step failed: QALIPSIS stopped the campaign at its time limit (workshop.timeout), while a scenario"
      info "  still waited. The HTML report below says which scenario: its status is ABORTED."
    fi
  fi
  if [[ -n "$campaign" ]]; then
    info ""
    info "Numbers for the gate checklist (campaign $campaign):"
    print_numbers "$campaign" "$unmeasured"
    print_dead_lettered "$report"
  fi
  [[ "$scenario" == ramp ]] && print_ramp_steps "$report" "$@"
  info ""
  info "Report: reports/$scenario/$(basename "$report")"
  [[ -z "$campaign" || ! -f "$ROOT_DIR/reports/$scenario/$campaign.html" ]] ||
    info "HTML report, to open in a browser: reports/$scenario/$campaign.html"
  [[ "$unmeasured" == false ]]
}

main "$@"
