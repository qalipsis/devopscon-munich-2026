#!/usr/bin/env bash
# Shows the logs of the sandbox.
#
#   ./logs.sh                     everything, following
#   ./logs.sh persister-service   one service
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "$0")/scripts/lib.sh"

require docker
compose logs -f --tail 100 "$@"
