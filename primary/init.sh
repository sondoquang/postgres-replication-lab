#!/bin/bash
set -e

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<-EOSQL
  CREATE ROLE repl_user WITH REPLICATION LOGIN PASSWORD 'repl_pass';
  SELECT pg_create_physical_replication_slot('standby1_slot');
EOSQL

echo "Da tao repl_user va replication slot 'standby1_slot' tren primary."
