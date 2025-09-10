#!/bin/bash

################################################################################
# CHM Backup Script
# Performs complete system backup including database, configurations, and data
################################################################################

set -euo pipefail

# Configuration
BACKUP_DIR="${BACKUP_DIR:-/backup}"
RETENTION_DAYS="${RETENTION_DAYS:-30}"
TIMESTAMP=$(date +%Y%m%d_%H%M%S)
BACKUP_NAME="chm_backup_${TIMESTAMP}"
LOG_FILE="${BACKUP_DIR}/backup_${TIMESTAMP}.log"

# Database configuration
DB_HOST="${DB_HOST:-localhost}"
DB_PORT="${DB_PORT:-5432}"
DB_NAME="${DB_NAME:-chm}"
DB_USER="${DB_USER:-chm}"

# S3 configuration (optional)
S3_BUCKET="${S3_BUCKET:-}"
S3_REGION="${S3_REGION:-us-east-1}"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Logging function
log() {
    echo -e "${GREEN}[$(date +'%Y-%m-%d %H:%M:%S')]${NC} $1" | tee -a "${LOG_FILE}"
}

error() {
    echo -e "${RED}[$(date +'%Y-%m-%d %H:%M:%S')] ERROR:${NC} $1" | tee -a "${LOG_FILE}"
    exit 1
}

warn() {
    echo -e "${YELLOW}[$(date +'%Y-%m-%d %H:%M:%S')] WARNING:${NC} $1" | tee -a "${LOG_FILE}"
}

# Create backup directory if it doesn't exist
mkdir -p "${BACKUP_DIR}"
mkdir -p "${BACKUP_DIR}/${BACKUP_NAME}"

log "Starting CHM backup process..."

################################################################################
# Database Backup
################################################################################

log "Backing up PostgreSQL database..."

# Check if we can connect to the database
if ! PGPASSWORD="${DB_PASSWORD}" psql -h "${DB_HOST}" -p "${DB_PORT}" -U "${DB_USER}" -d "${DB_NAME}" -c "SELECT 1" > /dev/null 2>&1; then
    error "Failed to connect to database"
fi

# Perform database backup
PGPASSWORD="${DB_PASSWORD}" pg_dump \
    -h "${DB_HOST}" \
    -p "${DB_PORT}" \
    -U "${DB_USER}" \
    -d "${DB_NAME}" \
    --verbose \
    --format=custom \
    --blobs \
    --encoding=UTF8 \
    --no-privileges \
    --no-owner \
    --if-exists \
    --clean \
    --file="${BACKUP_DIR}/${BACKUP_NAME}/database.dump" \
    2>> "${LOG_FILE}"

if [ $? -eq 0 ]; then
    log "Database backup completed successfully"
else
    error "Database backup failed"
fi

# Also create SQL format backup for easier inspection
PGPASSWORD="${DB_PASSWORD}" pg_dump \
    -h "${DB_HOST}" \
    -p "${DB_PORT}" \
    -U "${DB_USER}" \
    -d "${DB_NAME}" \
    --verbose \
    --format=plain \
    --encoding=UTF8 \
    --no-privileges \
    --no-owner \
    --if-exists \
    --clean \
    | gzip > "${BACKUP_DIR}/${BACKUP_NAME}/database.sql.gz" \
    2>> "${LOG_FILE}"

################################################################################
# Configuration Backup
################################################################################

log "Backing up configuration files..."

# Backup environment configuration
if [ -f ".env" ]; then
    cp .env "${BACKUP_DIR}/${BACKUP_NAME}/env.backup"
    log "Environment configuration backed up"
fi

# Backup Docker configuration
if [ -f "docker-compose.yml" ]; then
    cp docker-compose.yml "${BACKUP_DIR}/${BACKUP_NAME}/docker-compose.backup"
    log "Docker compose configuration backed up"
fi

# Backup Kubernetes manifests
if [ -d "kubernetes" ]; then
    tar -czf "${BACKUP_DIR}/${BACKUP_NAME}/kubernetes.tar.gz" kubernetes/
    log "Kubernetes manifests backed up"
fi

# Backup Helm values
if [ -d "helm" ]; then
    tar -czf "${BACKUP_DIR}/${BACKUP_NAME}/helm.tar.gz" helm/
    log "Helm charts backed up"
fi

################################################################################
# Application Data Backup
################################################################################

log "Backing up application data..."

# Backup uploaded files
if [ -d "/app/data/uploads" ]; then
    tar -czf "${BACKUP_DIR}/${BACKUP_NAME}/uploads.tar.gz" /app/data/uploads/
    log "Uploaded files backed up"
fi

# Backup logs (last 7 days only)
if [ -d "/app/logs" ]; then
    find /app/logs -type f -mtime -7 -exec tar -czf "${BACKUP_DIR}/${BACKUP_NAME}/logs.tar.gz" {} +
    log "Recent logs backed up"
fi

################################################################################
# Redis Backup (if applicable)
################################################################################

if command -v redis-cli &> /dev/null; then
    log "Backing up Redis data..."
    
    if redis-cli -h "${REDIS_HOST:-localhost}" --rdb "${BACKUP_DIR}/${BACKUP_NAME}/redis.rdb" 2>> "${LOG_FILE}"; then
        log "Redis backup completed"
    else
        warn "Redis backup failed, continuing..."
    fi
fi

################################################################################
# Create Backup Archive
################################################################################

log "Creating backup archive..."

cd "${BACKUP_DIR}"
tar -czf "${BACKUP_NAME}.tar.gz" "${BACKUP_NAME}/"

if [ $? -eq 0 ]; then
    log "Backup archive created: ${BACKUP_NAME}.tar.gz"
    
    # Calculate size
    BACKUP_SIZE=$(du -h "${BACKUP_NAME}.tar.gz" | cut -f1)
    log "Backup size: ${BACKUP_SIZE}"
    
    # Remove temporary directory
    rm -rf "${BACKUP_NAME}"
else
    error "Failed to create backup archive"
fi

################################################################################
# Upload to S3 (if configured)
################################################################################

if [ -n "${S3_BUCKET}" ]; then
    log "Uploading backup to S3..."
    
    if command -v aws &> /dev/null; then
        aws s3 cp \
            "${BACKUP_DIR}/${BACKUP_NAME}.tar.gz" \
            "s3://${S3_BUCKET}/backups/${BACKUP_NAME}.tar.gz" \
            --region "${S3_REGION}" \
            --storage-class STANDARD_IA \
            --metadata "timestamp=${TIMESTAMP},hostname=$(hostname)" \
            2>> "${LOG_FILE}"
        
        if [ $? -eq 0 ]; then
            log "Backup uploaded to S3 successfully"
            
            # Optionally remove local backup after successful upload
            if [ "${DELETE_LOCAL_AFTER_S3:-false}" = "true" ]; then
                rm -f "${BACKUP_DIR}/${BACKUP_NAME}.tar.gz"
                log "Local backup removed after S3 upload"
            fi
        else
            warn "Failed to upload backup to S3"
        fi
    else
        warn "AWS CLI not installed, skipping S3 upload"
    fi
fi

################################################################################
# Cleanup Old Backups
################################################################################

log "Cleaning up old backups..."

# Remove local backups older than retention period
find "${BACKUP_DIR}" -name "chm_backup_*.tar.gz" -mtime +${RETENTION_DAYS} -delete
DELETED_COUNT=$(find "${BACKUP_DIR}" -name "chm_backup_*.tar.gz" -mtime +${RETENTION_DAYS} | wc -l)

if [ ${DELETED_COUNT} -gt 0 ]; then
    log "Removed ${DELETED_COUNT} old backup(s)"
fi

# Clean up old S3 backups if configured
if [ -n "${S3_BUCKET}" ] && command -v aws &> /dev/null; then
    log "Cleaning up old S3 backups..."
    
    CUTOFF_DATE=$(date -d "${RETENTION_DAYS} days ago" +%Y-%m-%d)
    
    aws s3api list-objects-v2 \
        --bucket "${S3_BUCKET}" \
        --prefix "backups/chm_backup_" \
        --query "Contents[?LastModified<='${CUTOFF_DATE}'].Key" \
        --output text | \
    while read -r key; do
        if [ -n "${key}" ]; then
            aws s3 rm "s3://${S3_BUCKET}/${key}"
            log "Removed old S3 backup: ${key}"
        fi
    done
fi

################################################################################
# Backup Verification
################################################################################

log "Verifying backup integrity..."

# Test archive integrity
if tar -tzf "${BACKUP_DIR}/${BACKUP_NAME}.tar.gz" > /dev/null 2>&1; then
    log "Backup archive integrity verified"
else
    error "Backup archive is corrupted"
fi

# Generate checksum
sha256sum "${BACKUP_DIR}/${BACKUP_NAME}.tar.gz" > "${BACKUP_DIR}/${BACKUP_NAME}.tar.gz.sha256"
log "Backup checksum generated"

################################################################################
# Send Notification
################################################################################

# Send success notification (implement your notification method)
if [ -n "${SLACK_WEBHOOK_URL:-}" ]; then
    curl -X POST "${SLACK_WEBHOOK_URL}" \
        -H 'Content-Type: application/json' \
        -d "{
            \"text\": \"CHM Backup Completed\",
            \"attachments\": [{
                \"color\": \"good\",
                \"fields\": [
                    {\"title\": \"Backup Name\", \"value\": \"${BACKUP_NAME}\", \"short\": true},
                    {\"title\": \"Size\", \"value\": \"${BACKUP_SIZE}\", \"short\": true},
                    {\"title\": \"Location\", \"value\": \"${BACKUP_DIR}\", \"short\": true},
                    {\"title\": \"S3 Upload\", \"value\": \"${S3_BUCKET:-Not configured}\", \"short\": true}
                ]
            }]
        }" 2>> "${LOG_FILE}"
fi

################################################################################
# Final Report
################################################################################

log "========================================="
log "Backup completed successfully!"
log "Backup name: ${BACKUP_NAME}.tar.gz"
log "Backup location: ${BACKUP_DIR}"
log "Backup size: ${BACKUP_SIZE}"
log "Retention: ${RETENTION_DAYS} days"
if [ -n "${S3_BUCKET}" ]; then
    log "S3 bucket: ${S3_BUCKET}"
fi
log "========================================="

exit 0