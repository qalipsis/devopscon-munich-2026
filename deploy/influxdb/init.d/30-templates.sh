#!/usr/bin/env bash
# Applies all dashboard templates as one stack.
# Run it again to restore dashboards that were changed by mistake.
set -euo pipefail

TEMPLATES_DIR=/workshop/templates
STACK_FILE=/etc/influxdb2/workshop-stack-id
ORG="${DOCKER_INFLUXDB_INIT_ORG:-${INFLUX_ORG:-qalipsis}}"

stack_id=$(cat "$STACK_FILE" 2>/dev/null || true)
if [[ -z "$stack_id" ]] || ! influx stacks --org "$ORG" --stack-id "$stack_id" --hide-headers | grep -q .; then
  stack_id=$(influx stacks init --org "$ORG" --stack-name workshop-dashboards --hide-headers | cut -f1)
  printf '%s\n' "$stack_id" >"$STACK_FILE"
fi

args=()
count=0
for template in "$TEMPLATES_DIR"/*.yml; do
  args+=(--file "$template")
  count=$((count + 1))
done

# influx apply also reads a template from stdin when stdin is not a terminal, so close it.
influx apply --org "$ORG" --stack-id "$stack_id" --force yes --quiet "${args[@]}" </dev/null
echo "Applied $count templates to stack $stack_id."
