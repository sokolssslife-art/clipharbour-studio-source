#!/bin/sh
# Runs once on first PostgreSQL init: creates the Temporal databases in the same PostgreSQL 16 instance.
set -e
for db in temporal temporal_visibility; do
  psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<-SQL
    SELECT 'CREATE DATABASE ' || quote_ident('$db') || ' OWNER ' || quote_ident('$POSTGRES_USER')
    WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = '$db')\gexec
SQL
done
