#!/usr/bin/env bash
# Creates pg_stat_statements and two read-only roles:
#   telegraf         statistics views only (pg_monitor)
#   workshop_reader  SELECT on the tables of the owner in schema public (orders, ...)
# PostgreSQL runs it on the first start. scripts/up.sh runs it again on every start,
# so passwords follow deploy/.env. Safe to run many times.
set -euo pipefail

# Hide NOTICE lines such as "already exists, skipping" on repeated runs.
export PGOPTIONS="-c client_min_messages=warning"

psql -v ON_ERROR_STOP=1 -q \
  -v owner="${POSTGRES_USER}" \
  -v telegraf_pw="${TELEGRAF_PG_PASSWORD:?TELEGRAF_PG_PASSWORD is not set}" \
  -v reader_pw="${POSTGRES_READER_PASSWORD:?POSTGRES_READER_PASSWORD is not set}" \
  --username "${POSTGRES_USER}" --dbname workshop <<'SQL'
CREATE EXTENSION IF NOT EXISTS pg_stat_statements;

SELECT 'CREATE ROLE telegraf' WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'telegraf') \gexec
ALTER ROLE telegraf LOGIN PASSWORD :'telegraf_pw' CONNECTION LIMIT 5;
ALTER ROLE telegraf SET default_transaction_read_only = on;
GRANT pg_monitor TO telegraf;
GRANT CONNECT ON DATABASE workshop TO telegraf;

SELECT 'CREATE ROLE workshop_reader' WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'workshop_reader') \gexec
ALTER ROLE workshop_reader LOGIN PASSWORD :'reader_pw' CONNECTION LIMIT 10;
ALTER ROLE workshop_reader SET default_transaction_read_only = on;
GRANT CONNECT ON DATABASE workshop TO workshop_reader;
GRANT USAGE ON SCHEMA public TO workshop_reader;
-- Flyway creates the tables later, as the owner. Grant SELECT on them in advance.
ALTER DEFAULT PRIVILEGES FOR ROLE :"owner" IN SCHEMA public GRANT SELECT ON TABLES TO workshop_reader;
-- For tables that already exist when this runs again.
GRANT SELECT ON ALL TABLES IN SCHEMA public TO workshop_reader;
SQL
