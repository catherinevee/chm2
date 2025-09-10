#!/bin/bash

################################################################################
# CHM Restore Script
# Restores system from backup including database and configurations
################################################################################

set -euo pipefail

# Configuration
BACKUP_DIR="${BACKUP_DIR:-/backup}"
RESTORE_POINT="${1:-}"
LOG_FILE="${BACKUP_DIR}/restore_$(date +%Y%m%d_%H%M%S).log"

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
BLUE='\033[0;34m'
NC='\033[0m'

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

info() {
    echo -e "${BLUE}[$(date +'%Y-%m-%d %H:%M:%S')] INFO:${NC} $1" | tee -a "${LOG_FILE}"
}

################################################################################
# Validate Input
################################################################################

if [ -z "${RESTORE_POINT}" ]; then
    echo "Usage: $0 <backup_name|latest>"
    echo ""
    echo "Available backups:"
    ls -la "${BACKUP_DIR}"/chm_backup_*.tar.gz 2>/dev/null || echo "No local backups found"
    
    if [ -n "${S3_BUCKET}" ] && command -v aws &> /dev/null; then
        echo ""
        echo "S3 backups:"
        aws s3 ls "s3://${S3_BUCKET}/backups/" | grep "chm_backup_" || echo "No S3 backups found"
    fi
    
    exit 1
fi

################################################################################
# Determine Backup File
################################################################################

if [ "${RESTORE_POINT}" = "latest" ]; then
    log "Finding latest backup..."
    BACKUP_FILE=$(ls -t "${BACKUP_DIR}"/chm_backup_*.tar.gz 2>/dev/null | head -1)
    
    if [ -z "${BACKUP_FILE}" ]; then
        error "No backup files found in ${BACKUP_DIR}"
    fi
else
    BACKUP_FILE="${BACKUP_DIR}/${RESTORE_POINT}"
    
    # Add .tar.gz extension if not present
    if [[ ! "${BACKUP_FILE}" == *.tar.gz ]]; then
        BACKUP_FILE="${BACKUP_FILE}.tar.gz"
    fi
fi

################################################################################
# Download from S3 if needed
################################################################################

if [ ! -f "${BACKUP_FILE}" ] && [ -n "${S3_BUCKET}" ]; then
    log "Backup not found locally, checking S3..."
    
    S3_KEY="backups/$(basename "${BACKUP_FILE}")"
    
    if aws s3api head-object --bucket "${S3_BUCKET}" --key "${S3_KEY}" 2>/dev/null; then
        log "Downloading backup from S3..."
        aws s3 cp "s3://${S3_BUCKET}/${S3_KEY}" "${BACKUP_FILE}"
        
        if [ $? -ne 0 ]; then
            error "Failed to download backup from S3"
        fi
        
        log "Backup downloaded successfully"
    else
        error "Backup not found in S3: ${S3_KEY}"
    fi
fi

if [ ! -f "${BACKUP_FILE}" ]; then
    error "Backup file not found: ${BACKUP_FILE}"
fi

log "Using backup file: ${BACKUP_FILE}"

################################################################################
# Verify Backup Integrity
################################################################################

log "Verifying backup integrity..."

# Check if checksum file exists
if [ -f "${BACKUP_FILE}.sha256" ]; then
    if sha256sum -c "${BACKUP_FILE}.sha256" > /dev/null 2>&1; then
        log "Backup checksum verified"
    else
        error "Backup checksum verification failed"
    fi
else
    warn "No checksum file found, skipping verification"
fi

# Test archive integrity
if ! tar -tzf "${BACKUP_FILE}" > /dev/null 2>&1; then
    error "Backup archive is corrupted"
fi

log "Backup integrity verified"

################################################################################
# Create Restore Directory
################################################################################

RESTORE_DIR="${BACKUP_DIR}/restore_$(date +%Y%m%d_%H%M%S)"
mkdir -p "${RESTORE_DIR}"

log "Extracting backup to ${RESTORE_DIR}..."

tar -xzf "${BACKUP_FILE}" -C "${RESTORE_DIR}"

# Find the actual backup directory (it should be named chm_backup_*)
BACKUP_CONTENT_DIR=$(find "${RESTORE_DIR}" -maxdepth 1 -type d -name "chm_backup_*" | head -1)

if [ -z "${BACKUP_CONTENT_DIR}" ]; then
    error "Invalid backup structure"
fi

################################################################################
# Pre-Restore Safety Check
################################################################################

info "========================================="
info "RESTORE CONFIRMATION"
info "========================================="
info "This will restore from: $(basename "${BACKUP_FILE}")"
info "This operation will:"
info "  - Stop the CHM application"
info "  - Replace the current database"
info "  - Restore configuration files"
info "  - Restore application data"
info "========================================="
read -p "Are you sure you want to continue? (yes/no): " CONFIRM

if [ "${CONFIRM}" != "yes" ]; then
    log "Restore cancelled by user"
    rm -rf "${RESTORE_DIR}"
    exit 0
fi

################################################################################
# Stop Application
################################################################################

log "Stopping CHM application..."

# Docker Compose
if [ -f "docker-compose.yml" ] && command -v docker-compose &> /dev/null; then
    docker-compose stop chm-app || warn "Failed to stop Docker container"
fi

# Systemd
if systemctl is-active --quiet chm; then
    sudo systemctl stop chm || warn "Failed to stop systemd service"
fi

# Kubernetes
if command -v kubectl &> /dev/null && kubectl get deployment chm-app -n chm 2>/dev/null; then
    kubectl scale deployment chm-app --replicas=0 -n chm || warn "Failed to scale down Kubernetes deployment"
fi

################################################################################
# Backup Current State
################################################################################

log "Creating safety backup of current state..."

SAFETY_BACKUP_DIR="${BACKUP_DIR}/pre_restore_$(date +%Y%m%d_%H%M%S)"
mkdir -p "${SAFETY_BACKUP_DIR}"

# Backup current database
PGPASSWORD="${DB_PASSWORD}" pg_dump \
    -h "${DB_HOST}" \
    -p "${DB_PORT}" \
    -U "${DB_USER}" \
    -d "${DB_NAME}" \
    --format=custom \
    --file="${SAFETY_BACKUP_DIR}/database_current.dump" \
    2>> "${LOG_FILE}" || warn "Failed to backup current database"

# Backup current configuration
[ -f ".env" ] && cp .env "${SAFETY_BACKUP_DIR}/env.current"

log "Safety backup created at ${SAFETY_BACKUP_DIR}"

################################################################################
# Restore Database
################################################################################

log "Restoring database..."

# Check if database dump exists
if [ -f "${BACKUP_CONTENT_DIR}/database.dump" ]; then
    # Drop and recreate database
    PGPASSWORD="${DB_PASSWORD}" psql \
        -h "${DB_HOST}" \
        -p "${DB_PORT}" \
        -U "${DB_USER}" \
        -d postgres \
        -c "DROP DATABASE IF EXISTS ${DB_NAME};" \
        2>> "${LOG_FILE}"
    
    PGPASSWORD="${DB_PASSWORD}" psql \
        -h "${DB_HOST}" \
        -p "${DB_PORT}" \
        -U "${DB_USER}" \
        -d postgres \
        -c "CREATE DATABASE ${DB_NAME} WITH ENCODING='UTF8' LC_COLLATE='C' LC_CTYPE='C';" \
        2>> "${LOG_FILE}"
    
    # Restore database
    PGPASSWORD="${DB_PASSWORD}" pg_restore \
        -h "${DB_HOST}" \
        -p "${DB_PORT}" \
        -U "${DB_USER}" \
        -d "${DB_NAME}" \
        --verbose \
        --no-owner \
        --no-privileges \
        --if-exists \
        --clean \
        "${BACKUP_CONTENT_DIR}/database.dump" \
        2>> "${LOG_FILE}"
    
    if [ $? -eq 0 ]; then
        log "Database restored successfully"
    else
        error "Database restore failed"
    fi
elif [ -f "${BACKUP_CONTENT_DIR}/database.sql.gz" ]; then
    # Restore from SQL format
    gunzip -c "${BACKUP_CONTENT_DIR}/database.sql.gz" | \
    PGPASSWORD="${DB_PASSWORD}" psql \
        -h "${DB_HOST}" \
        -p "${DB_PORT}" \
        -U "${DB_USER}" \
        -d "${DB_NAME}" \
        2>> "${LOG_FILE}"
    
    if [ $? -eq 0 ]; then
        log "Database restored successfully from SQL backup"
    else
        error "Database restore failed"
    fi
else
    error "No database backup found"
fi

################################################################################
# Restore Configuration Files
################################################################################

log "Restoring configuration files..."

# Restore environment configuration
if [ -f "${BACKUP_CONTENT_DIR}/env.backup" ]; then
    cp "${BACKUP_CONTENT_DIR}/env.backup" .env.restored
    log "Environment configuration restored to .env.restored"
    info "Please review .env.restored and update .env manually"
fi

# Restore Docker configuration
if [ -f "${BACKUP_CONTENT_DIR}/docker-compose.backup" ]; then
    cp "${BACKUP_CONTENT_DIR}/docker-compose.backup" docker-compose.yml.restored
    log "Docker compose configuration restored to docker-compose.yml.restored"
fi

# Restore Kubernetes manifests
if [ -f "${BACKUP_CONTENT_DIR}/kubernetes.tar.gz" ]; then
    tar -xzf "${BACKUP_CONTENT_DIR}/kubernetes.tar.gz" -C .
    log "Kubernetes manifests restored"
fi

# Restore Helm values
if [ -f "${BACKUP_CONTENT_DIR}/helm.tar.gz" ]; then
    tar -xzf "${BACKUP_CONTENT_DIR}/helm.tar.gz" -C .
    log "Helm charts restored"
fi

################################################################################
# Restore Application Data
################################################################################

log "Restoring application data..."

# Restore uploaded files
if [ -f "${BACKUP_CONTENT_DIR}/uploads.tar.gz" ]; then
    tar -xzf "${BACKUP_CONTENT_DIR}/uploads.tar.gz" -C /
    log "Uploaded files restored"
fi

# Restore Redis data
if [ -f "${BACKUP_CONTENT_DIR}/redis.rdb" ] && command -v redis-cli &> /dev/null; then
    log "Restoring Redis data..."
    
    # Stop Redis
    redis-cli SHUTDOWN NOSAVE
    sleep 2
    
    # Copy backup file
    cp "${BACKUP_CONTENT_DIR}/redis.rdb" /var/lib/redis/dump.rdb
    
    # Start Redis
    redis-server --daemonize yes
    
    log "Redis data restored"
fi

################################################################################
# Post-Restore Tasks
################################################################################

log "Running post-restore tasks..."

# Run database migrations
if command -v alembic &> /dev/null; then
    log "Running database migrations..."
    alembic upgrade head 2>> "${LOG_FILE}" || warn "Failed to run migrations"
fi

################################################################################
# Start Application
################################################################################

log "Starting CHM application..."

# Docker Compose
if [ -f "docker-compose.yml" ] && command -v docker-compose &> /dev/null; then
    docker-compose start chm-app || warn "Failed to start Docker container"
fi

# Systemd
if systemctl is-enabled --quiet chm; then
    sudo systemctl start chm || warn "Failed to start systemd service"
fi

# Kubernetes
if command -v kubectl &> /dev/null && kubectl get deployment chm-app -n chm 2>/dev/null; then
    kubectl scale deployment chm-app --replicas=3 -n chm || warn "Failed to scale up Kubernetes deployment"
fi

################################################################################
# Verify Restoration
################################################################################

log "Verifying restoration..."

# Wait for application to start
sleep 10

# Check application health
if curl -f http://localhost:8000/health > /dev/null 2>&1; then
    log "Application health check passed"
else
    warn "Application health check failed"
fi

# Check database connectivity
if PGPASSWORD="${DB_PASSWORD}" psql -h "${DB_HOST}" -p "${DB_PORT}" -U "${DB_USER}" -d "${DB_NAME}" -c "SELECT 1" > /dev/null 2>&1; then
    log "Database connectivity verified"
else
    warn "Database connectivity check failed"
fi

################################################################################
# Cleanup
################################################################################

log "Cleaning up temporary files..."
rm -rf "${RESTORE_DIR}"

################################################################################
# Send Notification
################################################################################

if [ -n "${SLACK_WEBHOOK_URL:-}" ]; then
    curl -X POST "${SLACK_WEBHOOK_URL}" \
        -H 'Content-Type: application/json' \
        -d "{
            \"text\": \"CHM Restore Completed\",
            \"attachments\": [{
                \"color\": \"good\",
                \"fields\": [
                    {\"title\": \"Backup File\", \"value\": \"$(basename "${BACKUP_FILE}")\", \"short\": true},
                    {\"title\": \"Safety Backup\", \"value\": \"${SAFETY_BACKUP_DIR}\", \"short\": true}
                ]
            }]
        }" 2>> "${LOG_FILE}"
fi

################################################################################
# Final Report
################################################################################

log "========================================="
log "Restore completed successfully!"
log "Restored from: $(basename "${BACKUP_FILE}")"
log "Safety backup: ${SAFETY_BACKUP_DIR}"
log "========================================="
info "Please verify all systems are functioning correctly"
info "If issues occur, you can restore from: ${SAFETY_BACKUP_DIR}"

exit 0