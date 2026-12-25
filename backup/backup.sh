#!/bin/bash
# Usage: ./backup/backup.sh [database_name]
# Creates backup/dumps/<database>_<date>_<time>.dump in the pg_dump custom format.
set -e

DB_NAME="${1:-airline_db}"
DUMP_DIR="$(dirname "$0")/dumps"
DUMP_FILE="$DUMP_DIR/${DB_NAME}_$(date +%Y-%m-%d_%H-%M-%S).dump"

mkdir -p "$DUMP_DIR"
if ! pg_dump --format=custom --no-owner --file="$DUMP_FILE" "$DB_NAME"; then
    # Do not keep an empty file that looks like a real backup.
    rm -f "$DUMP_FILE"
    echo "Backup failed."
    exit 1
fi

echo "Backup created: $DUMP_FILE"
