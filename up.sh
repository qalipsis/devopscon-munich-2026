#!/usr/bin/env bash
# Starts the workshop sandbox on this laptop: Kafka, PostgreSQL, the two services,
# the Chaos Mixer, InfluxDB, Jaeger, QALIPSIS with its web interface, and the wizard.
#
#   ./up.sh                     start everything
#   ./up.sh kafka               start only the given services
#   WORKSHOP_ROOM=on ./up.sh    presenter: also serve the wizard to the room, on port 1314
#
# Nothing is built: every image is pulled from GHCR, pinned by digest in deploy/images.lock.env.
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "$0")/scripts/lib.sh"

detect_docker_gid() {
  if docker info --format '{{.OperatingSystem}}' 2>/dev/null | grep -q 'Docker Desktop'; then
    echo 0
  elif [[ "$(uname -s)" == Linux && -S /var/run/docker.sock ]]; then
    stat -c %g /var/run/docker.sock
  else
    echo 0
  fi
}

# Fills a secret only when it is empty, so restarts keep the same values.
ensure_secret() {
  local key="$1" value="$2"
  if [[ -z "$(env_get "$key")" ]]; then
    env_set "$key" "$value"
  fi
}

# The passwords of PostgreSQL and InfluxDB are set once, when their volumes are created, from deploy/.env.
# A new deploy/.env has new passwords: the data of an earlier sandbox (a deleted or second copy of this
# folder) would refuse every service. Stop before that, instead of starting a sandbox that cannot log in.
check_no_orphan_data() {
  local volumes
  volumes="$(docker volume ls -q --filter "label=com.docker.compose.project=$PROJECT" 2>/dev/null | tr '\n' ' ')"
  [[ -z "$volumes" ]] && return 0
  die "Docker still holds the data of an earlier sandbox (volumes: ${volumes% }), but deploy/.env
with its passwords is gone. Delete that data with ./reset.sh, then run ./up.sh again."
}

prepare_env() {
  if [[ ! -f "$ENV_FILE" ]]; then
    check_no_orphan_data
    (umask 077 && cp "$DEPLOY_DIR/.env.example" "$ENV_FILE")
    info "Created deploy/.env from deploy/.env.example."
  fi

  env_set WORKSHOP_HOST "${WORKSHOP_HOST:-$(env_get WORKSHOP_HOST)}"
  [[ -z "$(env_get WORKSHOP_HOST)" ]] && env_set WORKSHOP_HOST localhost
  env_set DOCKER_GID "$(detect_docker_gid)"

  ensure_secret CHAOS_TOKEN "$(random_hex 24)"
  ensure_secret POSTGRES_PASSWORD "$(random_hex 16)"
  ensure_secret TELEGRAF_PG_PASSWORD "$(random_hex 16)"
  ensure_secret POSTGRES_READER_PASSWORD "$(random_hex 12)"
  ensure_secret QALIPSIS_PG_PASSWORD "$(random_hex 16)"
  ensure_secret INFLUX_TOKEN "$(random_token)"
  ensure_secret INFLUX_ADMIN_PASSWORD "$(random_hex 12)"
  ensure_secret INFLUX_WORKSHOP_PASSWORD "$(random_hex 12)"
}

wait_for_postgres() {
  for _ in $(seq 1 60); do
    compose exec -T postgres pg_isready -q </dev/null && return 0
    sleep 2
  done
  die "PostgreSQL is not ready after 2 minutes. Check: ./logs.sh postgres"
}

wait_for_influxdb() {
  for _ in $(seq 1 60); do
    [[ "$(docker inspect -f '{{.State.Health.Status}}' "$(compose ps -q influxdb)" 2>/dev/null)" == healthy ]] && return 0
    sleep 2
  done
  die "InfluxDB is not healthy after 2 minutes. Check: ./logs.sh influxdb"
}

# The init scripts run by themselves only on the first start, with empty volumes.
# Running them again is safe: they keep the passwords in line with deploy/.env.
run_init_scripts() {
  local service="$1" dir="$2" script
  for script in $(compose exec -T "$service" sh -c "ls $dir/*.sh" </dev/null | tr -d '\r'); do
    compose exec -T "$service" bash "$script" </dev/null >/dev/null
  done
}

# The QALIPSIS dashboard is a stack of its own in InfluxDB, next to the dashboards of the platform.
apply_qalipsis_dashboard() {
  local container
  container="$(compose ps -q influxdb)"
  docker cp "$DEPLOY_DIR/qalipsis/qalipsis-campaign.yml" "$container:/tmp/qalipsis-campaign.yml" >/dev/null
  docker cp "$DEPLOY_DIR/qalipsis/apply-dashboard.sh" "$container:/tmp/apply-dashboard.sh" >/dev/null
  compose exec -T influxdb bash /tmp/apply-dashboard.sh </dev/null >/dev/null
}

# QALIPSIS creates its tables with Liquibase when it starts: wait for them, then add the data series of the interface.
provision_qalipsis() {
  local i
  for ((i = 0; i < 60; i++)); do
    if [[ "$(compose exec -T postgres psql -U "$(env_get POSTGRES_USER)" -d qalipsis -Atc \
      "select to_regclass('qalipsis.data_series') is not null" </dev/null 2>/dev/null | tr -d '\r')" == t ]]; then
      compose exec -T postgres psql -q -v ON_ERROR_STOP=1 -U "$(env_get POSTGRES_USER)" -d qalipsis \
        <"$DEPLOY_DIR/qalipsis/data-series.sql" >/dev/null
      return 0
    fi
    sleep 2
  done
  warn "QALIPSIS did not create its tables within 2 minutes: the interface has no data series yet."
}

# The commit the wizard is served from: main, which holds every page. A clone has it as origin/main, since
# its default branch is start.
wizard_ref() {
  local ref
  for ref in refs/heads/main refs/remotes/origin/main; do
    git -C "$(host_path "$ROOT_DIR")" rev-parse --verify -q "$ref^{commit}" 2>/dev/null && return 0
  done
  return 1
}

# The wizard is served from a worktree of main, so a git checkout of a unit tag never changes the page
# being read. Without Git or main, it is served from this folder.
# Git for Windows does not know "/c/Users/...", and lib.sh stops Git Bash from rewriting it: Git gets host_path.
prepare_wizard() {
  "$ROOT_DIR/scripts/tracking-init.sh"
  local source="$ROOT_DIR" version=dev tree="$ROOT_DIR/.wizard" commit root
  root="$(host_path "$ROOT_DIR")"
  if commit="$(wizard_ref)"; then
    if [[ -e "$tree/.git" ]] && git -C "$(host_path "$tree")" checkout -q --detach -f "$commit" 2>/dev/null; then
      source="$tree"
    elif git -C "$root" worktree prune 2>/dev/null && rm -rf "$tree" &&
      git -C "$root" worktree add -q --detach "$(host_path "$tree")" "$commit" 2>/dev/null; then
      source="$tree"
    else
      warn "No worktree of main for the wizard: it follows the checkout of this folder."
    fi
    version="$(git -C "$root" rev-parse --short "$commit")"
  fi
  if [[ "$source" != "$ROOT_DIR" ]]; then
    cp "$ROOT_DIR/wizard/static/tracking.js" "$source/wizard/static/tracking.js"
  fi
  env_set WIZARD_SOURCE "$(host_path "$source")"
  env_set WIZARD_VERSION "$version"
}

# "on", or "off (<reason>)", as written by scripts/tracking-init.sh into the wizard.
tracking_status() {
  local file="$ROOT_DIR/wizard/static/tracking.js"
  if grep -q '"token"' "$file" 2>/dev/null; then
    echo on
  else
    sed -n 's|^// Written by scripts/tracking-init.sh: \(.*\)$|off (\1)|p' "$file" 2>/dev/null | head -n 1
  fi
}

print_summary() {
  local host
  host="$(env_get WORKSHOP_HOST)"
  cat <<SUMMARY

The sandbox is up.

  Wizard              http://localhost:1313      keep it open: every step of the workshop is there
  QALIPSIS            http://localhost:8400
  Chaos Mixer         http://$host:8080      token $(env_get CHAOS_TOKEN)
  Ingest API          http://$host:8081/orders
  InfluxDB            http://$host:8086      user $(env_get INFLUX_ADMIN_USER)  password $(env_get INFLUX_ADMIN_PASSWORD)
  Jaeger              http://$host:16686

Tracking: $(tracking_status)

Next: open the wizard, and follow it.
SUMMARY
  if [[ "${WORKSHOP_ROOM:-off}" == on ]]; then
    local address="$host"
    [[ "$address" == localhost ]] && address="<address of this laptop>"
    printf '\nThe wizard for the room, without tracking: http://%s:1314\n' "$address"
  fi
}

# Says which images are not on this laptop yet, before Compose pulls them: the pre-flight pulled every image, so a
# list here means a pin moved since (deploy/images.lock.env) or the pre-flight did not run, and the start is slower.
announce_downloads() {
  local image missing=()
  while IFS= read -r image; do
    [[ -n "$image" ]] || continue
    docker image inspect "$image" >/dev/null 2>&1 || missing+=("$image")
  done < <(compose config --images "$@" 2>/dev/null)
  [[ ${#missing[@]} -gt 0 ]] || return 0
  info "Downloading ${#missing[@]} image(s) the pre-flight did not pull, or that changed since:"
  printf '  %s\n' "${missing[@]}"
  info ""
}

main() {
  require docker
  prepare_env
  prepare_wizard

  # The room wizard is built at every start, so it always shows the pages of main.
  [[ "${WORKSHOP_ROOM:-off}" == on ]] && export COMPOSE_PROFILES=room
  announce_downloads "$@"
  compose up -d "$@"
  if [[ -n "$(compose ps -q postgres)" ]]; then
    wait_for_postgres
    run_init_scripts postgres /docker-entrypoint-initdb.d
  fi
  if [[ -n "$(compose ps -q influxdb)" ]]; then
    wait_for_influxdb
    run_init_scripts influxdb /docker-entrypoint-initdb.d
    env_set INFLUX_WORKSHOP_TOKEN "$(compose exec -T influxdb cat /etc/influxdb2/workshop-token </dev/null | tr -d '\r\n')"
    apply_qalipsis_dashboard
  fi
  [[ -n "$(compose ps -q qalipsis)" ]] && provision_qalipsis
  print_summary
}

main "$@"
