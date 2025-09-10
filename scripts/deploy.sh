#!/bin/bash

################################################################################
# CHM Automated Deployment Script
# Deploys CHM to various environments with safety checks
################################################################################

set -euo pipefail

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "${SCRIPT_DIR}")"
DEPLOYMENT_ENV="${1:-staging}"
VERSION="${2:-latest}"
DRY_RUN="${DRY_RUN:-false}"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# Logging functions
log() { echo -e "${GREEN}[$(date +'%Y-%m-%d %H:%M:%S')]${NC} $1"; }
error() { echo -e "${RED}[$(date +'%Y-%m-%d %H:%M:%S')] ERROR:${NC} $1" >&2; exit 1; }
warn() { echo -e "${YELLOW}[$(date +'%Y-%m-%d %H:%M:%S')] WARNING:${NC} $1"; }
info() { echo -e "${BLUE}[$(date +'%Y-%m-%d %H:%M:%S')] INFO:${NC} $1"; }

################################################################################
# Pre-deployment Checks
################################################################################

pre_deployment_checks() {
    log "Running pre-deployment checks..."
    
    # Check required tools
    local required_tools=("docker" "docker-compose" "git")
    for tool in "${required_tools[@]}"; do
        if ! command -v "$tool" &> /dev/null; then
            error "$tool is not installed"
        fi
    done
    
    # Check environment configuration
    local env_file="${PROJECT_ROOT}/.env.${DEPLOYMENT_ENV}"
    if [ ! -f "$env_file" ]; then
        error "Environment file not found: $env_file"
    fi
    
    # Validate environment variables
    source "$env_file"
    if [ -z "${DATABASE_URL:-}" ]; then
        error "DATABASE_URL not set in environment"
    fi
    
    # Check Docker daemon
    if ! docker info &> /dev/null; then
        error "Docker daemon is not running"
    fi
    
    # Check disk space
    local available_space=$(df -BG . | awk 'NR==2 {print $4}' | sed 's/G//')
    if [ "$available_space" -lt 5 ]; then
        error "Insufficient disk space (less than 5GB available)"
    fi
    
    log "Pre-deployment checks passed"
}

################################################################################
# Build Application
################################################################################

build_application() {
    log "Building application..."
    
    cd "$PROJECT_ROOT"
    
    # Run tests
    if [ "${SKIP_TESTS:-false}" != "true" ]; then
        log "Running tests..."
        docker-compose -f docker-compose.test.yml up --abort-on-container-exit
        docker-compose -f docker-compose.test.yml down
    fi
    
    # Build Docker image
    log "Building Docker image..."
    docker build \
        -t "chm:${VERSION}" \
        -t "chm:latest" \
        --build-arg VERSION="${VERSION}" \
        --build-arg BUILD_DATE="$(date -u +'%Y-%m-%dT%H:%M:%SZ')" \
        .
    
    # Tag for registry
    if [ -n "${DOCKER_REGISTRY:-}" ]; then
        docker tag "chm:${VERSION}" "${DOCKER_REGISTRY}/chm:${VERSION}"
        docker tag "chm:${VERSION}" "${DOCKER_REGISTRY}/chm:latest"
        
        # Push to registry
        if [ "${DRY_RUN}" != "true" ]; then
            log "Pushing to Docker registry..."
            docker push "${DOCKER_REGISTRY}/chm:${VERSION}"
            docker push "${DOCKER_REGISTRY}/chm:latest"
        fi
    fi
    
    log "Application built successfully"
}

################################################################################
# Deploy with Docker Compose
################################################################################

deploy_docker_compose() {
    log "Deploying with Docker Compose to ${DEPLOYMENT_ENV}..."
    
    cd "$PROJECT_ROOT"
    
    # Set environment
    export COMPOSE_PROJECT_NAME="chm_${DEPLOYMENT_ENV}"
    export ENV_FILE=".env.${DEPLOYMENT_ENV}"
    
    # Create backup
    if [ "${SKIP_BACKUP:-false}" != "true" ]; then
        log "Creating backup before deployment..."
        "${SCRIPT_DIR}/backup.sh"
    fi
    
    # Stop existing containers
    log "Stopping existing containers..."
    docker-compose down --remove-orphans
    
    # Deploy new version
    if [ "${DRY_RUN}" == "true" ]; then
        log "DRY RUN: Would deploy version ${VERSION}"
        docker-compose config
    else
        log "Starting new containers..."
        docker-compose up -d
        
        # Wait for health checks
        log "Waiting for services to be healthy..."
        local max_wait=300
        local waited=0
        while [ $waited -lt $max_wait ]; do
            if docker-compose ps | grep -q "unhealthy"; then
                sleep 5
                waited=$((waited + 5))
            else
                break
            fi
        done
        
        if [ $waited -ge $max_wait ]; then
            error "Services failed to become healthy within ${max_wait} seconds"
        fi
        
        # Run migrations
        log "Running database migrations..."
        docker-compose exec -T chm-app alembic upgrade head
    fi
    
    log "Docker Compose deployment completed"
}

################################################################################
# Deploy to Kubernetes
################################################################################

deploy_kubernetes() {
    log "Deploying to Kubernetes (${DEPLOYMENT_ENV})..."
    
    # Check kubectl
    if ! command -v kubectl &> /dev/null; then
        error "kubectl is not installed"
    fi
    
    # Set namespace
    local namespace="chm-${DEPLOYMENT_ENV}"
    
    # Create namespace if not exists
    kubectl create namespace "$namespace" --dry-run=client -o yaml | kubectl apply -f -
    
    # Apply configurations
    cd "$PROJECT_ROOT/kubernetes"
    
    # Update image tag in deployment
    sed -i "s|image: chm:.*|image: ${DOCKER_REGISTRY}/chm:${VERSION}|g" deployment.yaml
    
    if [ "${DRY_RUN}" == "true" ]; then
        log "DRY RUN: Would apply Kubernetes manifests"
        kubectl apply -f . --namespace="$namespace" --dry-run=client
    else
        # Apply manifests
        kubectl apply -f . --namespace="$namespace"
        
        # Wait for rollout
        log "Waiting for deployment rollout..."
        kubectl rollout status deployment/chm-app --namespace="$namespace" --timeout=600s
        
        # Run migrations
        log "Running database migrations..."
        kubectl exec -n "$namespace" deployment/chm-app -- alembic upgrade head
    fi
    
    # Get service URL
    local service_url=$(kubectl get ingress chm-ingress -n "$namespace" -o jsonpath='{.spec.rules[0].host}')
    info "Application deployed to: https://${service_url}"
    
    log "Kubernetes deployment completed"
}

################################################################################
# Deploy with Helm
################################################################################

deploy_helm() {
    log "Deploying with Helm to ${DEPLOYMENT_ENV}..."
    
    # Check helm
    if ! command -v helm &> /dev/null; then
        error "Helm is not installed"
    fi
    
    local namespace="chm-${DEPLOYMENT_ENV}"
    local release_name="chm-${DEPLOYMENT_ENV}"
    
    # Prepare values file
    local values_file="${PROJECT_ROOT}/helm/values-${DEPLOYMENT_ENV}.yaml"
    if [ ! -f "$values_file" ]; then
        warn "Environment-specific values file not found, using defaults"
        values_file="${PROJECT_ROOT}/helm/chm/values.yaml"
    fi
    
    # Update dependencies
    helm dependency update "${PROJECT_ROOT}/helm/chm"
    
    if [ "${DRY_RUN}" == "true" ]; then
        log "DRY RUN: Would deploy Helm chart"
        helm upgrade --install "$release_name" "${PROJECT_ROOT}/helm/chm" \
            --namespace "$namespace" \
            --create-namespace \
            --values "$values_file" \
            --set image.tag="${VERSION}" \
            --dry-run --debug
    else
        # Deploy
        helm upgrade --install "$release_name" "${PROJECT_ROOT}/helm/chm" \
            --namespace "$namespace" \
            --create-namespace \
            --values "$values_file" \
            --set image.tag="${VERSION}" \
            --wait \
            --timeout 10m
        
        # Get status
        helm status "$release_name" --namespace "$namespace"
    fi
    
    log "Helm deployment completed"
}

################################################################################
# Health Check
################################################################################

health_check() {
    local url="${1}"
    log "Running health check on ${url}..."
    
    local max_attempts=30
    local attempt=0
    
    while [ $attempt -lt $max_attempts ]; do
        if curl -sf "${url}/health" > /dev/null; then
            log "Health check passed"
            return 0
        fi
        
        attempt=$((attempt + 1))
        sleep 10
    done
    
    error "Health check failed after ${max_attempts} attempts"
}

################################################################################
# Smoke Tests
################################################################################

run_smoke_tests() {
    local base_url="${1}"
    log "Running smoke tests..."
    
    # Test endpoints
    local endpoints=(
        "/health"
        "/api/v1/status"
        "/docs"
    )
    
    for endpoint in "${endpoints[@]}"; do
        if ! curl -sf "${base_url}${endpoint}" > /dev/null; then
            error "Smoke test failed for endpoint: ${endpoint}"
        fi
        log "✓ ${endpoint}"
    done
    
    # Test authentication
    local auth_response=$(curl -s -X POST "${base_url}/api/v1/auth/login" \
        -H "Content-Type: application/json" \
        -d '{"username":"admin","password":"admin"}')
    
    if ! echo "$auth_response" | grep -q "access_token"; then
        warn "Authentication test failed"
    else
        log "✓ Authentication"
    fi
    
    log "Smoke tests completed"
}

################################################################################
# Rollback
################################################################################

rollback() {
    log "Rolling back deployment..."
    
    case "${DEPLOYMENT_METHOD}" in
        docker-compose)
            cd "$PROJECT_ROOT"
            docker-compose down
            # Restore from backup
            "${SCRIPT_DIR}/restore.sh" latest
            docker-compose up -d
            ;;
        kubernetes)
            kubectl rollout undo deployment/chm-app --namespace="chm-${DEPLOYMENT_ENV}"
            ;;
        helm)
            helm rollback "chm-${DEPLOYMENT_ENV}" --namespace="chm-${DEPLOYMENT_ENV}"
            ;;
        *)
            error "Unknown deployment method for rollback"
            ;;
    esac
    
    log "Rollback completed"
}

################################################################################
# Main Deployment Flow
################################################################################

main() {
    log "========================================="
    log "CHM Deployment Script"
    log "Environment: ${DEPLOYMENT_ENV}"
    log "Version: ${VERSION}"
    log "Dry Run: ${DRY_RUN}"
    log "========================================="
    
    # Validate environment
    case "${DEPLOYMENT_ENV}" in
        development|staging|production)
            ;;
        *)
            error "Invalid environment: ${DEPLOYMENT_ENV}"
            ;;
    esac
    
    # Run pre-deployment checks
    pre_deployment_checks
    
    # Build application
    build_application
    
    # Determine deployment method
    DEPLOYMENT_METHOD="${DEPLOYMENT_METHOD:-docker-compose}"
    
    # Deploy based on method
    case "${DEPLOYMENT_METHOD}" in
        docker-compose)
            deploy_docker_compose
            APP_URL="http://localhost:8000"
            ;;
        kubernetes)
            deploy_kubernetes
            APP_URL="https://chm-${DEPLOYMENT_ENV}.yourdomain.com"
            ;;
        helm)
            deploy_helm
            APP_URL="https://chm-${DEPLOYMENT_ENV}.yourdomain.com"
            ;;
        *)
            error "Unknown deployment method: ${DEPLOYMENT_METHOD}"
            ;;
    esac
    
    # Health check
    if [ "${SKIP_HEALTH_CHECK:-false}" != "true" ]; then
        health_check "${APP_URL}"
    fi
    
    # Run smoke tests
    if [ "${SKIP_SMOKE_TESTS:-false}" != "true" ]; then
        run_smoke_tests "${APP_URL}"
    fi
    
    # Send notification
    if [ -n "${SLACK_WEBHOOK_URL:-}" ]; then
        curl -X POST "${SLACK_WEBHOOK_URL}" \
            -H 'Content-Type: application/json' \
            -d "{
                \"text\": \"CHM Deployment Successful\",
                \"attachments\": [{
                    \"color\": \"good\",
                    \"fields\": [
                        {\"title\": \"Environment\", \"value\": \"${DEPLOYMENT_ENV}\", \"short\": true},
                        {\"title\": \"Version\", \"value\": \"${VERSION}\", \"short\": true},
                        {\"title\": \"URL\", \"value\": \"${APP_URL}\", \"short\": false}
                    ]
                }]
            }"
    fi
    
    log "========================================="
    log "Deployment completed successfully!"
    log "Application URL: ${APP_URL}"
    log "========================================="
}

# Handle errors
trap 'if [ $? -ne 0 ]; then rollback; fi' EXIT

# Run main function
main "$@"