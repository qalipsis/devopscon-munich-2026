#!/usr/bin/env bash
# The gate, the way a pipeline runs it: build the scenario from source with Gradle, run it with the
# thresholds of gate.env, and return the campaign verdict as the exit code.
#
#   ./gate.sh                                  end-to-end, thresholds from gate.env
#   ./gate.sh db-verification                  another scenario
#   ./gate.sh end-to-end workshop.e2e.p99=1s   one threshold, for this run only
#
# Gradle and QALIPSIS run in a container of eclipse-temurin:21-jdk, which joins the Compose network of the
# sandbox and calls the services by their names: Docker stays the only thing you need, no Java to install.
# The Gradle files go into the Docker volume workshop-gradle-cache, filled by the pre-flight.
# The scenarios are copied into the volume workshop-gate-work and built there, like a CI runner checks them out:
# on Windows, a build that reads its classes from a folder of the laptop is slow enough to change the latencies.
# GATE_RUNNER=local runs Gradle on this machine instead, with your own Java (any version starts it; Gradle
# then downloads JDK 21 into ~/.gradle when it is missing).
#
# Slower than ./run.sh, on purpose: this is what a pipeline pays to build from source.
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "$0")/scripts/lib.sh"

# JDK 21, the version of the toolchain, so nothing is downloaded on top. The container joins the Compose
# network, so it reaches the platform by service name, on every operating system.
GRADLE_IMAGE="${GRADLE_IMAGE:-eclipse-temurin:21-jdk}"
GRADLE_CACHE_VOLUME=workshop-gradle-cache
GATE_WORK_VOLUME=workshop-gate-work


# "docker" unless GATE_RUNNER=local asks for the Java of this machine.
pick_runner() {
  local runner="${GATE_RUNNER:-docker}"
  case "$runner" in
    local) command -v java >/dev/null 2>&1 || die "GATE_RUNNER=local needs Java on this machine to start Gradle. Leave GATE_RUNNER unset to use a container." ;;
    docker)
      require docker
      docker network inspect "$NETWORK" >/dev/null 2>&1 ||
        die "Gradle runs in a container and reaches the platform through the network $NETWORK, which does not exist yet. Start the sandbox first: ./up.sh"
      ;;
    *) die "GATE_RUNNER must be 'docker' (the default) or 'local'." ;;
  esac
  printf '%s\n' "$runner"
}

# In the container: replaces the sources in the work volume by the ones read on stdin (build/ stays, so the build
# is incremental), runs Gradle, and copies the JUnit report of $SCENARIO into /reports, the reports/ of the laptop.
# The reports of earlier campaigns are removed first: the copies all get the same time, and the summary could
# not tell the new report from the old ones.
# shellcheck disable=SC2016  # expanded by the shell of the container
IN_CONTAINER='rm -rf /work/src /work/gradle "/work/build/test-results/$SCENARIO" && tar -xf - -C /work && cd /work &&
  { sh ./gradlew --console=plain "$@"; status=$?; } &&
  rm -rf "/reports/$SCENARIO" && { cp -R "build/test-results/$SCENARIO" /reports/ 2>/dev/null || true; } &&
  exit $status'

# The sources of the scenarios, without what Gradle and QALIPSIS write next to them.
scenario_sources() {
  (cd "$SCENARIOS_DIR" && tar -cf - --exclude=build --exclude=.gradle --exclude=.kotlin --exclude=qalipsis.log \
    --exclude=.DS_Store .)
}

# Runs Gradle and leaves the JUnit report of the scenario $1 in reports/.
run_gradle() {
  local runner="$1" scenario="$2"
  shift 2
  if [[ "$runner" == local ]]; then
    local status=0
    rm -rf "$SCENARIOS_DIR/build/test-results/$scenario"
    (cd "$SCENARIOS_DIR" && ./gradlew --console=plain "$@") || status=$?
    mkdir -p "$ROOT_DIR/reports"
    cp -Rp "$SCENARIOS_DIR/build/test-results/$scenario" "$ROOT_DIR/reports/" 2>/dev/null || true
    return $status
  fi
  local user=() arg
  while IFS= read -r arg; do user+=("$arg"); done < <(container_user "$GRADLE_IMAGE" "$GRADLE_CACHE_VOLUME")
  container_user "$GRADLE_IMAGE" "$GATE_WORK_VOLUME" >/dev/null
  mkdir -p "$ROOT_DIR/reports"
  scenario_sources | docker run --rm -i --init \
    "${user[@]+"${user[@]}"}" \
    --network "$NETWORK" \
    -v "$GATE_WORK_VOLUME:/work" \
    -v "$GRADLE_CACHE_VOLUME:/gradle-home" \
    -v "$(host_path "$ROOT_DIR/reports"):/reports" \
    -e GRADLE_USER_HOME=/gradle-home \
    -e SCENARIO="$scenario" \
    --entrypoint sh \
    "$GRADLE_IMAGE" -c "$IN_CONTAINER" gate "$@"
}

main() {
  local scenario="${1:-end-to-end}"
  [[ $# -gt 0 ]] && shift
  local task runner
  task="$(task_of "$scenario")"
  runner="$(pick_runner)"
  # In a container the gate is inside the Compose network and calls the services by their names.
  [[ "$runner" == docker ]] && export WORKSHOP_NETWORK=true

  read_gate_settings
  local setting
  while IFS= read -r setting; do
    override_gate_settings "$setting"
  done < <(platform_settings; platform_credentials)
  override_gate_settings "$@"

  local args=()
  for setting in "${GATE_SETTINGS[@]}"; do
    args+=("-P$setting")
  done

  warn_pending_orders
  info "Gate on $scenario, Gradle runs $([[ "$runner" == docker ]] && echo "in $GRADLE_IMAGE" || echo "on this machine"), with:"
  print_gate_settings
  info ""

  local status=0 since
  since="$(mktemp)"
  # Expanded now: the trap runs after main returned, when the local variable is gone.
  # shellcheck disable=SC2064
  trap "rm -f '$since'" EXIT
  run_gradle "$runner" "$scenario" "$task" "${args[@]}" || status=$?

  "$ROOT_DIR/scripts/summary.sh" "$scenario" "$status" "$since" "${GATE_SETTINGS[@]}" || { [[ $status -ne 0 ]] || status=1; }
  return $status
}

main "$@"
