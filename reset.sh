#!/usr/bin/env bash
# Stops the sandbox and deletes its data: Kafka topics, the orders in PostgreSQL,
# the metrics in InfluxDB and the campaigns of the QALIPSIS interface.
# The next ./up.sh starts from an empty platform.
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "$0")/scripts/lib.sh"

require docker
COMPOSE_PROFILES=loadtest,room compose down --remove-orphans --volumes
rm -rf "$ROOT_DIR/reports"
info "The sandbox and its data are gone. Run ./up.sh to start again."
