#!/usr/bin/env bash
# Runs the real GitHub workflow of this repository on this laptop, with act.
# No account, no cloud runner: the same file your own CI would run.
#
#   ./gate-ci.sh                       the job "gate"
#   ./gate-ci.sh workshop.e2e.p99=1s   one threshold, for this run only
#
# act itself runs in a container (ghcr.io/qalipsis/workshop-platform-act), so Docker is the only thing
# you need. If you already have act installed, it is used instead.
#
# The workflow reads gate.env, so a threshold you change there changes the job.
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "$0")/scripts/lib.sh"

ACT_IMAGE="${ACT_IMAGE:-$(act_image)}"
# Image act runs the job in. Published for amd64 and arm64, so it works on every laptop.
RUNNER_IMAGE="${RUNNER_IMAGE:-catthehacker/ubuntu:act-latest}"
DOCKER_SOCKET="${DOCKER_SOCKET:-/var/run/docker.sock}"
# Same volume as ./gate.sh, filled by the pre-flight.
GRADLE_CACHE_VOLUME=workshop-gradle-cache
# The credentials of your own sandbox, handed to the job the way a pipeline hands over its secrets.
# Global, so the EXIT trap still sees it after main returned.
SECRETS_FILE="$ROOT_DIR/.act.secrets"
# act names the job container after the workflow: act-<workflow name>-<job name>-<hash>.
JOB_CONTAINER_PREFIX=act-Performance-gate-

# The containers act started for the job of this workflow.
remove_job_containers() {
  local ids
  ids="$(docker ps -aq --filter "name=$JOB_CONTAINER_PREFIX" 2>/dev/null)" || return 0
  # shellcheck disable=SC2086  # one id per word
  [[ -z "$ids" ]] || docker rm -f $ids >/dev/null 2>&1 || true
}

main() {
  require docker
  docker network inspect "$NETWORK" >/dev/null 2>&1 ||
    die "The job reaches the platform through the network $NETWORK, which does not exist yet. Start the sandbox first: ./up.sh"

  local inputs=()
  [[ $# -gt 0 ]] && inputs=(--input "settings=$*")

  # Readable by you only (where the file system knows permissions), and deleted when this script ends.
  # The job container goes too, even after Ctrl+C: left running, its Gradle daemon holds the lock of the
  # shared Gradle cache, and ./gate.sh then waits for it and fails.
  trap 'rm -f "$SECRETS_FILE"; remove_job_containers' EXIT
  (umask 077 && cat >"$SECRETS_FILE" <<SECRETS
WORKSHOP_DB_PASSWORD=$(env_get POSTGRES_PASSWORD)
WORKSHOP_INFLUX_PASSWORD=$(env_get INFLUX_WORKSHOP_PASSWORD)
SECRETS
  )

  # The job runs in a container of its own, inside the Compose network: it calls the services by
  # their names, so there is no address of "the host" to find out, on any operating system.
  # The Gradle files come from the volume the pre-flight filled, so the job does not download them again.
  # act's cache server listens on the default bridge, out of reach of the Compose network: without it,
  # actions/setup-java skips its cache instead of waiting for it. The runner image is pulled by the
  # pre-flight, not at every run.
  local act_args=(
    workflow_dispatch
    -W .github/workflows/performance-gate.yml
    -j gate
    -P "ubuntu-latest=$RUNNER_IMAGE"
    --network "$NETWORK"
    --container-options "-v $GRADLE_CACHE_VOLUME:/gradle-home"
    --env GRADLE_USER_HOME=/gradle-home
    --env WORKSHOP_NETWORK=true
    --secret-file .act.secrets
    --artifact-server-path reports/ci
    --no-cache-server
    --pull=false
    --rm
  )

  info "Running .github/workflows/performance-gate.yml with act, in the network $NETWORK."
  info ""

  mkdir -p "$ROOT_DIR/reports/ci"
  if command -v act >/dev/null 2>&1; then
    (cd "$ROOT_DIR" && act "${act_args[@]}" "${inputs[@]+"${inputs[@]}"}")
  else
    # No -t: without a terminal (a pipe, an IDE, Git Bash without winpty) docker refuses a TTY.
    # In the network of the sandbox, like the job: act's artifact server listens on the address of this
    # container, and the job could not reach it on the default network (the upload of the report timed out).
    docker run --rm -i \
      --network "$NETWORK" \
      -v "$DOCKER_SOCKET:/var/run/docker.sock" \
      -v "$(host_path "$ROOT_DIR"):/workshop" \
      -w /workshop \
      "$ACT_IMAGE" "${act_args[@]}" "${inputs[@]+"${inputs[@]}"}"
  fi
}

main "$@"
