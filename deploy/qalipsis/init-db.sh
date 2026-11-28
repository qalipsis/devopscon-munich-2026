#!/usr/bin/env bash
# Creates the database of QALIPSIS (started with --persistent): role "qalipsis", database "qalipsis",
# schemas "qalipsis" and "qalipsis_liquibase" (QALIPSIS head), "meters" and "events" (TimescaleDB plugin,
# also on plain PostgreSQL). Run by the one-shot service qalipsis-db-init on every start, so the
# password follows deploy/.env. Safe to run many times.
set -euo pipefail

export PGOPTIONS="-c client_min_messages=warning"

psql -v ON_ERROR_STOP=1 -q \
  -v qalipsis_pw="${QALIPSIS_PG_PASSWORD:?QALIPSIS_PG_PASSWORD is not set}" \
  --dbname workshop <<'SQL'
SELECT 'CREATE ROLE qalipsis' WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'qalipsis') \gexec
ALTER ROLE qalipsis LOGIN PASSWORD :'qalipsis_pw' CONNECTION LIMIT 30;
SELECT 'CREATE DATABASE qalipsis OWNER qalipsis' WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'qalipsis') \gexec
SQL

psql -v ON_ERROR_STOP=1 -q --dbname qalipsis <<'SQL'
CREATE SCHEMA IF NOT EXISTS qalipsis AUTHORIZATION qalipsis;
CREATE SCHEMA IF NOT EXISTS qalipsis_liquibase AUTHORIZATION qalipsis;
CREATE SCHEMA IF NOT EXISTS meters AUTHORIZATION qalipsis;
CREATE SCHEMA IF NOT EXISTS events AUTHORIZATION qalipsis;
SQL
echo "Database qalipsis ready."
