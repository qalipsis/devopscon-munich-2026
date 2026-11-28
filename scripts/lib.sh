#!/usr/bin/env bash
# Shared helpers for the scripts of this repository. Source it, do not run it.

# Git Bash on Windows rewrites arguments that look like paths. Docker gets container paths, so stop it.
export MSYS_NO_PATHCONV=1
export MSYS2_ARG_CONV_EXCL='*'

# Numbers with a dot, whatever the language of the computer: with a French or German locale, awk (mawk on Ubuntu)
# writes 13,5, and the next comparison reads it as text. LC_ALL would win over LC_NUMERIC, so it becomes LANG.
if [[ -n "${LC_ALL:-}" ]]; then
  export LANG="$LC_ALL"
  unset LC_ALL
fi
export LC_NUMERIC=C

# In Git Bash, "pwd -W" writes "C:/Users/..." instead of "/c/Users/...": every path built from ROOT_DIR is then
# one that Docker and Git for Windows understand, since the rewriting above is off. Elsewhere, plain pwd.
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && { pwd -W 2>/dev/null || pwd; })"
DEPLOY_DIR="$ROOT_DIR/deploy"
ENV_FILE="$DEPLOY_DIR/.env"
LOCK_FILE="$DEPLOY_DIR/images.lock.env"
GATE_FILE="$ROOT_DIR/gate.env"
# shellcheck disable=SC2034  # used by gate.sh
SCENARIOS_DIR="$ROOT_DIR/scenarios"
PROJECT=workshop
# Network created by compose for this project. The containers of the gate join it, so they reach the
# platform by service name on every operating system: there is no address of "the host" to guess.
# shellcheck disable=SC2034  # used by gate.sh and gate-ci.sh
NETWORK="${PROJECT}_default"
# The scenarios of this state of the repository. A unit tag holds only the ones its unit has reached; the
# build (scenarios/build.gradle.kts) lists the same.
SCENARIOS=(
  http-only
  http-max
  end-to-end
  db-verification
  dlq-watch
  batch
  ramp
)

info() { printf '%s\n' "$*"; }
warn() { printf 'WARNING: %s\n' "$*" >&2; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

require() {
  command -v "$1" >/dev/null 2>&1 || die "'$1' is required but not installed."
}

# A folder of this machine, written the way Docker expects it in a volume mount.
# Git Bash on Windows knows "/c/Users/...", Docker needs "C:/Users/...".
host_path() {
  if command -v cygpath >/dev/null 2>&1; then
    cygpath -m "$1"
  else
    printf '%s\n' "$1"
  fi
}

# On Linux, a container writes into a bind mount with its own user id: root, by default, which leaves files
# you cannot delete. Prints the docker run arguments that make the container use your ids, and hands the
# given volume over to them. Prints nothing elsewhere: Docker Desktop maps the ids by itself.
container_user() {
  local image="$1" volume="$2" uid gid
  [[ "$(uname -s)" == Linux ]] || return 0
  uid="$(id -u)"
  gid="$(id -g)"
  [[ "$uid" == 0 ]] && return 0
  docker run --rm --user 0 -v "$volume:/volume" --entrypoint chown "$image" -R "$uid:$gid" /volume >/dev/null
  printf '%s\n' --user "$uid:$gid" -e HOME=/tmp
}

# Image that runs act, published by the workshop platform and pinned by digest in deploy/images.lock.env.
act_image() {
  local pinned=""
  [[ -f "$LOCK_FILE" ]] && pinned="$(awk -F= '$1 == "ACT_IMAGE" { sub(/^[^=]*=/, ""); print }' "$LOCK_FILE")"
  printf '%s\n' "${pinned:-ghcr.io/qalipsis/workshop-platform-act:latest}"
}

# docker compose with the platform files, the QALIPSIS and wizard overlays of this workshop, deploy/.env
# and the pinned image digests. COMPOSE_PROFILES=loadtest adds the one-shot campaign container.
compose() {
  local args=(-p "$PROJECT" -f "$DEPLOY_DIR/compose.yaml" -f "$DEPLOY_DIR/compose.observability.yaml"
    -f "$DEPLOY_DIR/compose.qalipsis.yaml" -f "$DEPLOY_DIR/compose.wizard.yaml")
  [[ -f "$ENV_FILE" ]] && args+=(--env-file "$ENV_FILE")
  [[ -f "$LOCK_FILE" ]] && args+=(--env-file "$LOCK_FILE")
  docker compose "${args[@]}" "$@"
}

# Prints the value of a key in deploy/.env (empty when absent).
env_get() {
  [[ -f "$ENV_FILE" ]] || return 0
  awk -F= -v key="$1" '$1 == key { sub(/^[^=]*=/, ""); value = $0 } END { print value }' "$ENV_FILE"
}

# Sets a key in deploy/.env. Adds the key when it is missing.
env_set() {
  local key="$1" value="$2" tmp
  tmp="$(mktemp)"
  awk -F= -v key="$key" -v value="$value" '
    $1 == key { print key "=" value; done = 1; next }
    { print }
    END { if (!done) print key "=" value }
  ' "$ENV_FILE" >"$tmp"
  cat "$tmp" >"$ENV_FILE"
  rm -f "$tmp"
}

# Gradle task of a scenario: http-only -> runHttpOnly. Fails on a scenario that is not in SCENARIOS.
task_of() {
  local part parts task=run
  has_scenario "$1" || die "Unknown scenario '$1'. Scenarios: ${SCENARIOS[*]:-none yet}"
  IFS=- read -ra parts <<<"$1"
  for part in "${parts[@]}"; do
    task+="$(printf '%s' "${part:0:1}" | tr '[:lower:]' '[:upper:]')${part:1}"
  done
  echo "$task"
}

has_scenario() {
  printf '%s\n' "${SCENARIOS[@]+"${SCENARIOS[@]}"}" | grep -qx -- "$1"
}

# Reads gate.env into GATE_SETTINGS, as "key=value" entries.
# A value given on the command line wins: ./gate.sh workshop.e2e.p99=800ms
read_gate_settings() {
  [[ -f "$GATE_FILE" ]] || die "gate.env is missing. It holds the thresholds of your gate."
  GATE_SETTINGS=()
  local line key
  while IFS= read -r line; do
    line="${line%%#*}"
    line="${line#"${line%%[![:space:]]*}"}"
    line="${line%"${line##*[![:space:]]}"}"
    [[ -z "$line" ]] && continue
    [[ "$line" == *=* ]] || die "gate.env: '$line' is not a key=value line."
    key="${line%%=*}"
    [[ "$key" == workshop.* ]] || die "gate.env: '$key' does not start with 'workshop.'."
    GATE_SETTINGS+=("$line")
  done <"$GATE_FILE"
}

# Adds the key=value arguments given on the command line, replacing the ones from gate.env.
override_gate_settings() {
  local given key index
  for given in "$@"; do
    key="${given%%=*}"
    for index in "${!GATE_SETTINGS[@]}"; do
      [[ "${GATE_SETTINGS[index]%%=*}" == "$key" ]] && unset "GATE_SETTINGS[index]"
    done
    GATE_SETTINGS+=("$given")
  done
}

# Value of the setting $1 among the key=value arguments after it, or the default $2.
setting() {
  local key="$1" value="$2" given
  shift 2
  for given in "$@"; do
    [[ "${given%%=*}" == "$key" ]] && value="${given#*=}"
  done
  printf '%s\n' "$value"
}

# Prints the settings in use, so every run says what it asserted. Passwords are not printed.
print_gate_settings() {
  local setting
  for setting in "${GATE_SETTINGS[@]}"; do
    case "${setting%%=*}" in
      *password*) printf '  %s=%s\n' "${setting%%=*}" "$([[ -n "${setting#*=}" ]] && echo '<set>' || echo '<empty>')" ;;
      *) printf '  %s\n' "$setting" ;;
    esac
  done
}

# Where the platform is, for a campaign that runs outside the Compose network (on the laptop itself).
# Inside the network, the service names answer, and WORKSHOP_NETWORK=true selects them.
platform_settings() {
  if [[ "${WORKSHOP_NETWORK:-false}" == "true" ]]; then
    printf '%s\n' \
      "workshop.ingest.url=http://ingest-service:8081" \
      "workshop.kafka.bootstrap=kafka:9092" \
      "workshop.db.host=postgres" \
      "workshop.influx.url=http://influxdb:8086"
  else
    printf '%s\n' "workshop.host=${WORKSHOP_HOST:-$(env_get WORKSHOP_HOST)}"
  fi
}

# Credentials of the platform, read from deploy/.env unless the environment already carries them
# (a pipeline passes them as secrets).
platform_credentials() {
  printf '%s\n' \
    "workshop.db.password=${POSTGRES_PASSWORD:-$(env_get POSTGRES_PASSWORD)}" \
    "workshop.influx.password=${INFLUX_WORKSHOP_PASSWORD:-$(env_get INFLUX_WORKSHOP_PASSWORD)}"
}

# Orders already in Kafka that the persister has not processed yet, as read last by Telegraf. Empty when the
# sandbox does not answer (a pipeline against another platform).
pending_orders() {
  compose exec -T influxdb influx query --org qalipsis --raw 'from(bucket: "workshop")
    |> range(start: -1m)
    |> filter(fn: (r) => r._measurement == "kafka_consumergroup_lag" and r.consumergroup == "persister" and r.topic == "orders")
    |> last()
    |> group()
    |> sum()' </dev/null 2>/dev/null | tr -d '\r' | awk -F, '$1 == "" && $NF ~ /^[0-9.]+$/ { printf "%.0f\n", $NF }' | tail -n 1
}

# A run that starts while the persister still works on the orders of an earlier run measures both. Warns.
warn_pending_orders() {
  local pending
  pending="$(pending_orders)"
  [[ -n "$pending" && "$pending" -gt 0 ]] || return 0
  warn "The persister still has $pending orders of an earlier run to process. This run would measure them too."
  warn "Wait until the consumer lag is 0 (Chaos Mixer, CONSUMER LAG), then run again."
}

# Random values without openssl, which is not everywhere.
random_hex() {
  local bytes="$1"
  if command -v openssl >/dev/null 2>&1; then
    openssl rand -hex "$bytes"
  else
    od -An -tx1 -N "$bytes" /dev/urandom | tr -d ' \n'
  fi
}

random_token() {
  if command -v openssl >/dev/null 2>&1; then
    openssl rand -base64 48 | tr '+/' '-_' | tr -d '=\n'
  else
    random_hex 32
  fi
}
