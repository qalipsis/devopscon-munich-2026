#!/usr/bin/env bash
# Creates the user "workshop" for QALIPSIS publishers that log in with user name + password.
# A password session gets the permissions of the user's own authorizations.
# So the user is NOT an org member and has one authorization: read + write on the workshop bucket.
# Safe to run many times: the password is set again from INFLUX_WORKSHOP_PASSWORD.
set -euo pipefail

USER_NAME=workshop
DESCRIPTION=workshop-user
ORG="${DOCKER_INFLUXDB_INIT_ORG:-${INFLUX_ORG:-qalipsis}}"
BUCKET="${DOCKER_INFLUXDB_INIT_BUCKET:-${INFLUX_BUCKET_NAME:-workshop}}"
PASSWORD="${INFLUX_WORKSHOP_PASSWORD:?INFLUX_WORKSHOP_PASSWORD is not set}"

user_id() { influx user list --name "$USER_NAME" --hide-headers 2>/dev/null | cut -f1; }

if [[ -z "$(user_id)" ]]; then
  influx user create --name "$USER_NAME" --password "$PASSWORD" --hide-headers >/dev/null
  echo "User $USER_NAME created."
else
  # The command asks for the password twice.
  printf '%s\n%s\n' "$PASSWORD" "$PASSWORD" | influx user password --name "$USER_NAME" >/dev/null
fi
uid="$(user_id)"

# The CLI adds new users to the active org. Membership gives read access to the whole org.
influx org members remove --name "$ORG" --member "$uid" >/dev/null 2>&1 || true

if ! influx auth list --user "$USER_NAME" --hide-headers | cut -f2 | grep -qx "$DESCRIPTION"; then
  bucket_id=$(influx bucket list --org "$ORG" --name "$BUCKET" --hide-headers | cut -f1)
  influx auth create --org "$ORG" --user "$USER_NAME" --description "$DESCRIPTION" \
    --read-bucket "$bucket_id" --write-bucket "$bucket_id" --hide-headers >/dev/null
  echo "Read + write on bucket $BUCKET granted to $USER_NAME."
fi
