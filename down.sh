#!/usr/bin/env bash
# Stops the sandbox. The data is kept; ./reset.sh deletes it.
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "$0")/scripts/lib.sh"

require docker
COMPOSE_PROFILES=loadtest,room compose down --remove-orphans
info "Stopped. The data is kept. Use ./reset.sh to delete it."
