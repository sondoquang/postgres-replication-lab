#!/bin/bash
set -e

DATA_DIR="/var/lib/postgresql/data"

if [ -z "$(ls -A "$DATA_DIR" 2>/dev/null)" ]; then
  echo "Data directory rong, cho primary san sang..."
  until pg_isready -h primary -p 5432 -U postgres > /dev/null 2>&1; do
    sleep 1
  done

  echo "Primary da san sang, dang lay base backup..."
  PGPASSWORD=repl_pass pg_basebackup \
    -h primary -p 5432 -U repl_user \
    -D "$DATA_DIR" \
    -P -R -X stream \
    -S standby1_slot

  chmod 0700 "$DATA_DIR"
  echo "Base backup xong. standby.signal va primary_conninfo da duoc pg_basebackup tao tu dong (nho co -R)."
fi

exec docker-entrypoint.sh postgres
