#!/usr/bin/env bash
# Applies the QALIPSIS campaign dashboard as a stack of its own, next to the dashboards of the platform.
# Runs inside the influxdb container (./up.sh copies it there). Safe to run many times.
set -euo pipefail

TEMPLATE=/tmp/qalipsis-campaign.yml
STACK_FILE=/etc/influxdb2/qalipsis-stack-id
ORG="${DOCKER_INFLUXDB_INIT_ORG:-${INFLUX_ORG:-qalipsis}}"

stack_id=$(cat "$STACK_FILE" 2>/dev/null || true)
if [[ -z "$stack_id" ]] || ! influx stacks --org "$ORG" --stack-id "$stack_id" --hide-headers | grep -q .; then
  stack_id=$(influx stacks init --org "$ORG" --stack-name qalipsis-dashboard --hide-headers | cut -f1)
  printf '%s\n' "$stack_id" >"$STACK_FILE"
fi

# influx apply also reads a template from stdin when stdin is not a terminal, so close it.
influx apply --org "$ORG" --stack-id "$stack_id" --force yes --quiet --file "$TEMPLATE" </dev/null
