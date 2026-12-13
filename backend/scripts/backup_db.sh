#!/usr/bin/env bash
# Daily automated PostgreSQL backup script for Pondy Tours & Travels
# Suggested cron (02:00 AM daily):
#   0 2 * * * /data/home/pondytourstravels/backend/scripts/backup_db.sh >> /data/home/pondytourstravels/backups/backup.log 2>&1

set -euo pipefail

BACKUP_DIR="${BACKUP_DIR:-/data/home/pondytourstravels/backups}"
DB_NAME="${DB_NAME:-pondy_db}"
DB_USER="${DB_USER:-pondy_user}"
RETENTION_DAYS="${RETENTION_DAYS:-14}"

mkdir -p "$BACKUP_DIR"
STAMP=$(date +"%Y-%m-%d_%H-%M-%S")
TARGET_FILE="$BACKUP_DIR/pondy_db_${STAMP}.sql.gz"

echo "[$(date -Iseconds)] Starting pg_dump for ${DB_NAME}..."
PGPASSWORD="${DB_PASSWORD:-}" pg_dump -h "${DB_HOST:-127.0.0.1}" -p "${DB_PORT:-5432}" -U "$DB_USER" "$DB_NAME" | gzip > "$TARGET_FILE"
echo "[$(date -Iseconds)] Backup saved to ${TARGET_FILE}"

# Prune backups older than RETENTION_DAYS
find "$BACKUP_DIR" -name "pondy_db_*.sql.gz" -type f -mtime +"$RETENTION_DAYS" -delete
echo "[$(date -Iseconds)] Pruned backups older than ${RETENTION_DAYS} days."
