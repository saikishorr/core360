#!/usr/bin/env bash
# Nightly logical backup of the Core360 database. Schedule with cron, e.g.:
#   15 2 * * * /opt/core360/deploy/backup.sh >> /var/log/core360-backup.log 2>&1
# Restore into an empty database:
#   gunzip -c core360-YYYYmmdd-HHMM.sql.gz | docker compose --env-file .env exec -T db sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB"'
set -euo pipefail
cd "$(dirname "$0")"

BACKUP_DIR="${BACKUP_DIR:-/var/backups/core360}"
RETENTION_DAYS="${RETENTION_DAYS:-14}"
mkdir -p "$BACKUP_DIR"

stamp=$(date +%Y%m%d-%H%M)
target="$BACKUP_DIR/core360-$stamp.sql.gz"
docker compose --env-file .env exec -T db sh -c 'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" --no-owner' | gzip > "$target"

# Uploaded documents (blob volume).
files="$BACKUP_DIR/core360-files-$stamp.tar.gz"
docker compose --env-file .env exec -T api tar -czf - -C /app/data blobs > "$files"

# Verify the archives are readable before pruning older backups.
gzip -t "$target"
gzip -t "$files"
find "$BACKUP_DIR" -maxdepth 1 -name 'core360-*.gz' -mtime +"$RETENTION_DAYS" -print -delete
echo "Backup written: $target"
