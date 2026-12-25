#!/bin/bash
# Usage: ./backup/restore.sh <dump_file> [new_database_name]
# Restores a backup into a NEW database. The working database is not changed:
# createdb stops the script if a database with this name already exists.
set -e

if [ -z "$1" ]; then
    echo "Usage: $0 <dump_file> [new_database_name]"
    exit 1
fi

DUMP_FILE="$1"
NEW_DB="${2:-airline_restore_test}"

createdb "$NEW_DB"
pg_restore --no-owner --exit-on-error --dbname="$NEW_DB" "$DUMP_FILE"

echo "Backup restored into the database: $NEW_DB"
