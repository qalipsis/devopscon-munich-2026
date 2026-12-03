#!/usr/bin/env bash
# Creates the workshop topics. Safe to run many times.
set -euo pipefail

BOOTSTRAP="${BOOTSTRAP:-kafka:9092}"
TOPICS=/opt/kafka/bin/kafka-topics.sh

create() {
  local name="$1" partitions="$2" retention="$3"
  "$TOPICS" --bootstrap-server "$BOOTSTRAP" --create --if-not-exists \
    --topic "$name" --partitions "$partitions" --replication-factor 1 \
    --config "retention.ms=${retention}"
  # --if-not-exists keeps old settings, so apply the retention again.
  /opt/kafka/bin/kafka-configs.sh --bootstrap-server "$BOOTSTRAP" --alter \
    --entity-type topics --entity-name "$name" --add-config "retention.ms=${retention}" >/dev/null
}

create orders 6 "${ORDERS_RETENTION_MS}"
create orders.persisted 6 "${RETENTION_MS}"
create orders.dlq 1 "${RETENTION_MS}"

"$TOPICS" --bootstrap-server "$BOOTSTRAP" --describe --topic 'orders.*' | grep -v '^\s*Topic: .*Partition:' || true
echo "Topics are ready."
