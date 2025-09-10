# CHM - Deployment Guide

## 📋 Table of Contents
1. [System Requirements](#system-requirements)
2. [Quick Start](#quick-start)
3. [Development Setup](#development-setup)
4. [Production Deployment](#production-deployment)
5. [Configuration](#configuration)
6. [Monitoring & Maintenance](#monitoring--maintenance)
7. [Troubleshooting](#troubleshooting)
8. [Security Checklist](#security-checklist)

## 🖥️ System Requirements

### Minimum Requirements
- **CPU**: 2 cores
- **RAM**: 4GB
- **Storage**: 20GB SSD
- **OS**: Ubuntu 20.04+, RHEL 8+, or Windows Server 2019+
- **Docker**: 20.10+ (if using containers)
- **Python**: 3.11+ (if running natively)

### Recommended Production Requirements
- **CPU**: 4+ cores
- **RAM**: 8GB+
- **Storage**: 100GB SSD (for metrics retention)
- **Network**: 1Gbps connection
- **Database**: PostgreSQL 15+ (dedicated instance)
- **Cache**: Redis 7+ (dedicated instance)

## 🚀 Quick Start

### Using Docker Compose (Recommended)
```bash
# Clone the repository
git clone https://github.com/your-org/chm.git
cd chm

# Copy environment template
cp .env.example .env

# Edit configuration (IMPORTANT: Change all default passwords!)
nano .env

# Start all services
docker-compose up -d

# Check service health
docker-compose ps
docker-compose logs -f chm-app

# Access the application
# API: http://localhost:8000
# Docs: http://localhost:8000/docs
```

### Manual Installation
```bash
# Install system dependencies
sudo apt-get update
sudo apt-get install -y python3.11 python3-pip postgresql-15 redis-server

# Create virtual environment
python3 -m venv venv
source venv/bin/activate

# Install Python dependencies
pip install -r requirements.txt

# Set up database
sudo -u postgres createdb chm
sudo -u postgres createuser chm -P

# Run migrations
alembic upgrade head

# Start the application
uvicorn chm.main:app --host 0.0.0.0 --port 8000
```

## 💻 Development Setup

### Local Development Environment
```bash
# Clone repository
git clone https://github.com/your-org/chm.git
cd chm

# Create virtual environment
python3 -m venv venv
source venv/bin/activate  # On Windows: venv\Scripts\activate

# Install dependencies
pip install -r requirements.txt
pip install -r requirements-dev.txt

# Set up pre-commit hooks
pre-commit install

# Copy environment template
cp .env.example .env.development

# Start development services
docker-compose -f docker-compose.dev.yml up -d postgres redis

# Run application with hot reload
uvicorn chm.main:app --reload --host 127.0.0.1 --port 8000

# Run tests
pytest tests/ -v --cov=chm

# Run linters
black chm/
flake8 chm/
mypy chm/
bandit -r chm/
```

### Development Tools
```bash
# Format code
black chm/ tests/

# Type checking
mypy chm/

# Security scanning
bandit -r chm/

# Generate test coverage report
pytest --cov=chm --cov-report=html
open htmlcov/index.html
```

## 🏭 Production Deployment

### Docker Production Deployment
```bash
# Build production image
docker build -t chm:latest .

# Tag for registry
docker tag chm:latest your-registry.com/chm:v1.0.0

# Push to registry
docker push your-registry.com/chm:v1.0.0

# Deploy with production compose
docker-compose -f docker-compose.yml -f docker-compose.prod.yml up -d
```

### Kubernetes Deployment
```yaml
# chm-deployment.yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: chm-app
  namespace: chm
spec:
  replicas: 3
  selector:
    matchLabels:
      app: chm
  template:
    metadata:
      labels:
        app: chm
    spec:
      containers:
      - name: chm
        image: your-registry.com/chm:v1.0.0
        ports:
        - containerPort: 8000
        env:
        - name: DATABASE_URL
          valueFrom:
            secretKeyRef:
              name: chm-secrets
              key: database-url
        - name: SECRET_KEY
          valueFrom:
            secretKeyRef:
              name: chm-secrets
              key: secret-key
        resources:
          requests:
            memory: "512Mi"
            cpu: "500m"
          limits:
            memory: "2Gi"
            cpu: "2000m"
        livenessProbe:
          httpGet:
            path: /health
            port: 8000
          initialDelaySeconds: 30
          periodSeconds: 10
        readinessProbe:
          httpGet:
            path: /health
            port: 8000
          initialDelaySeconds: 5
          periodSeconds: 5
```

```bash
# Deploy to Kubernetes
kubectl create namespace chm
kubectl create secret generic chm-secrets --from-env-file=.env -n chm
kubectl apply -f chm-deployment.yaml
kubectl apply -f chm-service.yaml
kubectl apply -f chm-ingress.yaml
```

### Systemd Service (Linux)
```ini
# /etc/systemd/system/chm.service
[Unit]
Description=CHM - Catalyst Health Monitor
After=network.target postgresql.service redis.service

[Service]
Type=exec
User=chm
Group=chm
WorkingDirectory=/opt/chm
Environment="PATH=/opt/chm/venv/bin"
ExecStart=/opt/chm/venv/bin/uvicorn chm.main:app --host 0.0.0.0 --port 8000 --workers 4
Restart=always
RestartSec=10

[Install]
WantedBy=multi-user.target
```

```bash
# Enable and start service
sudo systemctl daemon-reload
sudo systemctl enable chm
sudo systemctl start chm
sudo systemctl status chm
```

### Nginx Reverse Proxy
```nginx
# /etc/nginx/sites-available/chm
server {
    listen 80;
    server_name chm.yourdomain.com;
    return 301 https://$server_name$request_uri;
}

server {
    listen 443 ssl http2;
    server_name chm.yourdomain.com;

    ssl_certificate /etc/letsencrypt/live/chm.yourdomain.com/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/chm.yourdomain.com/privkey.pem;
    
    # Security headers
    add_header X-Frame-Options "SAMEORIGIN" always;
    add_header X-XSS-Protection "1; mode=block" always;
    add_header X-Content-Type-Options "nosniff" always;
    add_header Referrer-Policy "strict-origin-when-cross-origin" always;
    add_header Content-Security-Policy "default-src 'self' http: https: data: blob: 'unsafe-inline'" always;
    
    location / {
        proxy_pass http://127.0.0.1:8000;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection 'upgrade';
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_cache_bypass $http_upgrade;
        proxy_read_timeout 86400;
    }
    
    location /ws {
        proxy_pass http://127.0.0.1:8000;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_read_timeout 86400;
    }
}
```

## ⚙️ Configuration

### Environment Variables

#### Critical Security Settings (MUST CHANGE)
```bash
# These MUST be changed from defaults in production!
SECRET_KEY="generate-with-openssl-rand-hex-32"
JWT_SECRET_KEY="generate-with-openssl-rand-hex-32"
ENCRYPTION_KEY="generate-with-fernet-generate-key"
DB_PASSWORD="use-strong-unique-password"
REDIS_PASSWORD="use-strong-unique-password"
```

#### Database Configuration
```bash
# PostgreSQL connection
DATABASE_URL="postgresql+asyncpg://chm:password@localhost:5432/chm"
DB_POOL_SIZE="20"
DB_MAX_OVERFLOW="10"
DB_POOL_TIMEOUT="30"
DB_POOL_RECYCLE="3600"
```

#### Redis Configuration
```bash
# Redis cache and sessions
REDIS_URL="redis://default:password@localhost:6379/0"
REDIS_POOL_SIZE="10"
SESSION_EXPIRE_SECONDS="3600"
```

#### Monitoring Configuration
```bash
# SNMP settings
SNMP_DEFAULT_COMMUNITY="public"
SNMP_DEFAULT_VERSION="2c"
SNMP_TIMEOUT="5"
SNMP_RETRIES="3"

# SSH settings
SSH_DEFAULT_PORT="22"
SSH_TIMEOUT="30"
SSH_MAX_CONNECTIONS="100"

# Monitoring intervals
MONITORING_DEFAULT_INTERVAL="300"
MONITORING_MAX_CONCURRENT_TASKS="100"
```

#### Alert Configuration
```bash
# Alert thresholds
MAX_ALERTS_PER_DEVICE="100"
ALERT_DEDUPLICATION_WINDOW="300"
ALERT_CORRELATION_WINDOW="600"
ALERT_ESCALATION_TIMEOUT="900"
```

### Database Setup

#### PostgreSQL Optimization
```sql
-- Optimize PostgreSQL for CHM
ALTER SYSTEM SET shared_buffers = '256MB';
ALTER SYSTEM SET effective_cache_size = '1GB';
ALTER SYSTEM SET maintenance_work_mem = '64MB';
ALTER SYSTEM SET checkpoint_completion_target = 0.9;
ALTER SYSTEM SET wal_buffers = '16MB';
ALTER SYSTEM SET default_statistics_target = 100;
ALTER SYSTEM SET random_page_cost = 1.1;
ALTER SYSTEM SET max_connections = 200;

-- Create indexes for performance
CREATE INDEX idx_metrics_device_timestamp ON metrics(device_id, timestamp DESC);
CREATE INDEX idx_alerts_device_status ON alerts(device_id, status);
CREATE INDEX idx_audit_user_timestamp ON audit_logs(user_id, timestamp DESC);

-- Reload configuration
SELECT pg_reload_conf();
```

#### Database Migrations
```bash
# Create new migration
alembic revision --autogenerate -m "Add new feature"

# Apply migrations
alembic upgrade head

# Rollback one version
alembic downgrade -1

# View migration history
alembic history
```

## 📊 Monitoring & Maintenance

### Health Monitoring
```bash
# Check application health
curl http://localhost:8000/health

# Check database connectivity
docker exec chm-postgres pg_isready

# Check Redis connectivity
docker exec chm-redis redis-cli ping

# View application metrics
curl http://localhost:8000/metrics
```

### Log Management
```bash
# View application logs
docker-compose logs -f chm-app

# View specific service logs
docker-compose logs -f postgres
docker-compose logs -f redis

# Export logs
docker-compose logs > chm-logs-$(date +%Y%m%d).txt

# Log rotation configuration
cat > /etc/logrotate.d/chm <<EOF
/app/logs/*.log {
    daily
    rotate 30
    compress
    delaycompress
    missingok
    notifempty
    create 644 chm chm
}
EOF
```

### Backup & Recovery

#### Database Backup
```bash
# Manual backup
pg_dump -h localhost -U chm -d chm > backup-$(date +%Y%m%d).sql

# Scheduled backup (crontab)
0 2 * * * pg_dump -h localhost -U chm -d chm | gzip > /backups/chm-$(date +\%Y\%m\%d).sql.gz

# Restore from backup
psql -h localhost -U chm -d chm < backup-20240101.sql

# Docker backup
docker exec chm-postgres pg_dump -U chm chm | gzip > backup-$(date +%Y%m%d).sql.gz
```

#### Application Backup
```bash
# Backup configuration and data
tar -czf chm-backup-$(date +%Y%m%d).tar.gz \
  .env \
  chm/data/ \
  backups/

# Backup Docker volumes
docker run --rm -v chm_app_data:/data -v $(pwd):/backup \
  alpine tar czf /backup/app-data-$(date +%Y%m%d).tar.gz -C /data .
```

### Performance Monitoring

#### Prometheus Configuration
```yaml
# prometheus.yml
global:
  scrape_interval: 15s

scrape_configs:
  - job_name: 'chm'
    static_configs:
      - targets: ['chm-app:8000']
    metrics_path: /metrics
```

#### Grafana Dashboard
```json
{
  "dashboard": {
    "title": "CHM Monitoring",
    "panels": [
      {
        "title": "Request Rate",
        "targets": [
          {
            "expr": "rate(http_requests_total[5m])"
          }
        ]
      },
      {
        "title": "Response Time",
        "targets": [
          {
            "expr": "http_request_duration_seconds"
          }
        ]
      },
      {
        "title": "Active Devices",
        "targets": [
          {
            "expr": "chm_active_devices_total"
          }
        ]
      }
    ]
  }
}
```

## 🔧 Troubleshooting

### Common Issues

#### Database Connection Issues
```bash
# Check PostgreSQL status
sudo systemctl status postgresql

# Test connection
psql -h localhost -U chm -d chm -c "SELECT 1"

# Check connection pool
SELECT count(*) FROM pg_stat_activity WHERE datname = 'chm';

# Reset connections
SELECT pg_terminate_backend(pid) 
FROM pg_stat_activity 
WHERE datname = 'chm' AND pid <> pg_backend_pid();
```

#### High Memory Usage
```bash
# Check memory usage
docker stats chm-app

# Limit memory in docker-compose
services:
  chm-app:
    mem_limit: 2g
    mem_reservation: 1g

# Adjust worker processes
WORKERS=2  # Reduce from 4
```

#### Performance Issues
```bash
# Enable query logging
ALTER SYSTEM SET log_statement = 'all';
ALTER SYSTEM SET log_duration = on;
SELECT pg_reload_conf();

# Analyze slow queries
SELECT query, calls, mean_exec_time 
FROM pg_stat_statements 
ORDER BY mean_exec_time DESC 
LIMIT 10;

# Update statistics
ANALYZE;
VACUUM ANALYZE;
```

### Debug Mode
```bash
# Enable debug logging
DEBUG=true
LOG_LEVEL=DEBUG

# Run with verbose output
uvicorn chm.main:app --log-level debug

# Enable SQL echo
SQL_ECHO=true

# Profile requests
PROFILE_REQUESTS=true
```

## 🔒 Security Checklist

### Pre-Deployment Security
- [ ] Change all default passwords in .env
- [ ] Generate new SECRET_KEY and JWT_SECRET_KEY
- [ ] Configure firewall rules
- [ ] Enable SSL/TLS certificates
- [ ] Set up fail2ban for brute force protection
- [ ] Configure rate limiting
- [ ] Enable audit logging
- [ ] Review and restrict CORS origins
- [ ] Implement network segmentation
- [ ] Set up intrusion detection

### Production Security Configuration
```bash
# Generate secure keys
openssl rand -hex 32  # For SECRET_KEY
python -c "from cryptography.fernet import Fernet; print(Fernet.generate_key().decode())"  # For ENCRYPTION_KEY

# Firewall rules (ufw)
sudo ufw default deny incoming
sudo ufw default allow outgoing
sudo ufw allow 22/tcp  # SSH
sudo ufw allow 443/tcp  # HTTPS
sudo ufw allow from 10.0.0.0/8 to any port 5432  # PostgreSQL (internal)
sudo ufw allow from 10.0.0.0/8 to any port 6379  # Redis (internal)
sudo ufw enable

# Fail2ban configuration
cat > /etc/fail2ban/jail.local <<EOF
[chm-auth]
enabled = true
port = 443
filter = chm-auth
logpath = /app/logs/chm.log
maxretry = 5
bantime = 3600
EOF

# SSL configuration
certbot certonly --standalone -d chm.yourdomain.com
```

### Security Monitoring
```bash
# Monitor authentication failures
grep "Authentication failed" /app/logs/chm.log | tail -20

# Check for suspicious activity
grep "SQL injection" /app/logs/security.log

# Audit user actions
SELECT * FROM audit_logs 
WHERE action_type = 'DELETE' 
ORDER BY timestamp DESC 
LIMIT 100;
```

## 📝 Maintenance Tasks

### Daily Tasks
- Monitor application health endpoints
- Check error logs for issues
- Review alert notifications
- Verify backup completion

### Weekly Tasks
- Review performance metrics
- Analyze slow queries
- Update device inventory
- Test disaster recovery procedure

### Monthly Tasks
- Apply security patches
- Review and rotate logs
- Update documentation
- Performance tuning review
- Security audit

### Quarterly Tasks
- Full system backup and restore test
- Load testing and capacity planning
- Security penetration testing
- Dependency updates

## 🆘 Support

### Getting Help
- **Documentation**: Check this guide and README.md
- **API Docs**: Access /docs endpoint for interactive API documentation
- **Logs**: Review application and service logs
- **Community**: Join our Discord/Slack channel
- **Issues**: Report bugs on GitHub Issues

### Emergency Contacts
- **On-Call Engineer**: Define rotation schedule
- **Database Admin**: Contact for database issues
- **Security Team**: For security incidents
- **Network Team**: For connectivity issues

## 📚 Additional Resources

- [FastAPI Documentation](https://fastapi.tiangolo.com/)
- [PostgreSQL Documentation](https://www.postgresql.org/docs/)
- [Redis Documentation](https://redis.io/documentation)
- [Docker Documentation](https://docs.docker.com/)
- [Kubernetes Documentation](https://kubernetes.io/docs/)
- [Prometheus Monitoring](https://prometheus.io/docs/)
- [Grafana Dashboards](https://grafana.com/docs/)

---

**Last Updated**: December 2024  
**Version**: 1.0.0  
**Status**: Production Ready

This deployment guide provides comprehensive instructions for deploying CHM in various environments. Always follow security best practices and test thoroughly before deploying to production.