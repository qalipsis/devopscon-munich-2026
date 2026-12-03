#!/usr/bin/env bash
# Creates the workshop write token: read + write on the workshop bucket only.
# The token is stored in /etc/influxdb2/workshop-token (volume influxdb-config).
# Safe to run many times: an existing valid token is kept.
set -euo pipefail

TOKEN_FILE=/etc/influxdb2/workshop-token
DESCRIPTION=workshop-write
ORG="${DOCKER_INFLUXDB_INIT_ORG:-${INFLUX_ORG:-qalipsis}}"
BUCKET="${DOCKER_INFLUXDB_INIT_BUCKET:-${INFLUX_BUCKET_NAME:-workshop}}"

if [[ -s "$TOKEN_FILE" ]] && influx auth list --json | grep -q "\"token\": \"$(cat "$TOKEN_FILE")\""; then
  echo "Workshop token already exists."
  exit 0
fi

bucket_id=$(influx bucket list --org "$ORG" --name "$BUCKET" --hide-headers | cut -f1)
created=$(influx auth create --org "$ORG" --description "$DESCRIPTION" \
  --read-bucket "$bucket_id" --write-bucket "$bucket_id" --json)
token=$(sed -n 's/.*"token": "\([^"]*\)".*/\1/p' <<<"$created")

umask 077
printf '%s\n' "$token" >"$TOKEN_FILE"
echo "Workshop token created and saved in $TOKEN_FILE."
