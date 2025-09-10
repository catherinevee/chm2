# CHM Performance Tuning Guide

## 🚀 Overview

This guide provides comprehensive performance tuning recommendations for CHM to achieve optimal throughput, low latency, and efficient resource utilization in production environments.

## 📊 Performance Targets

- **Response Time**: < 200ms (p95), < 500ms (p99)
- **Throughput**: 10,000+ requests/second
- **Concurrent Users**: 5,000+
- **Device Monitoring**: 10,000+ devices
- **Metrics Collection**: 1M+ data points/minute
- **Alert Processing**: < 1 second latency

## 🔧 Application Tuning

### FastAPI Configuration

```python
# chm/core/performance.py
import uvloop
import asyncio

# Use uvloop for better async performance
asyncio.set_event_loop_policy(uvloop.EventLoopPolicy())

# Uvicorn configuration
UVICORN_CONFIG = {
    "host": "0.0.0.0",
    "port": 8000,
    "workers": 4,  # Number of CPU cores
    "loop": "uvloop",
    "http": "httptools",
    "backlog": 2048,
    "limit_concurrency": 1000,
    "limit_max_requests": 10000,
    "timeout_keep_alive": 5,
}
```

### Connection Pooling

```python
# chm/core/database.py
from sqlalchemy.ext.asyncio import create_async_engine, AsyncSession

# Optimized database engine
engine = create_async_engine(
    DATABASE_URL,
    pool_size=20,  # Base connection pool size
    max_overflow=10,  # Maximum overflow connections
    pool_pre_ping=True,  # Verify connections before use
    pool_recycle=3600,  # Recycle connections after 1 hour
    echo=False,  # Disable SQL logging in production
    connect_args={
        "server_settings": {
            "application_name": "chm",
            "jit": "off"
        },
        "command_timeout": 60,
        "prepared_statement_cache_size": 0,  # Disable for pgbouncer compatibility
        "prepared_statement_name_func": lambda: f"__asyncpg_{uuid.uuid4()}__",
    }
)
```

### Redis Optimization

```python
# chm/core/cache.py
import redis.asyncio as redis

# Redis connection pool
redis_pool = redis.ConnectionPool(
    host=REDIS_HOST,
    port=REDIS_PORT,
    password=REDIS_PASSWORD,
    db=0,
    max_connections=50,
    socket_connect_timeout=5,
    socket_timeout=5,
    socket_keepalive=True,
    socket_keepalive_options={
        1: 1,  # TCP_KEEPIDLE
        2: 1,  # TCP_KEEPINTVL
        3: 5,  # TCP_KEEPCNT
    },
    health_check_interval=30,
)

# Enable Redis pipelining for batch operations
async def batch_set(items: dict):
    async with redis.Redis(connection_pool=redis_pool) as r:
        pipe = r.pipeline()
        for key, value in items.items():
            pipe.set(key, value, ex=300)  # 5 minute expiry
        await pipe.execute()
```

## 🗄️ Database Optimization

### PostgreSQL Configuration

```ini
# postgresql.conf - Optimized for CHM workload

# Memory Configuration (for 32GB RAM server)
shared_buffers = 8GB              # 25% of RAM
effective_cache_size = 24GB       # 75% of RAM
maintenance_work_mem = 2GB        # For VACUUM, CREATE INDEX
work_mem = 32MB                   # Per sort/hash operation
wal_buffers = 64MB

# Connection Settings
max_connections = 200
superuser_reserved_connections = 3

# Checkpoint Settings
checkpoint_completion_target = 0.9
checkpoint_timeout = 15min
max_wal_size = 8GB
min_wal_size = 2GB

# Query Planning
random_page_cost = 1.1            # For SSD storage
effective_io_concurrency = 200    # For SSD storage
default_statistics_target = 100

# Parallel Query Execution
max_parallel_workers_per_gather = 4
max_parallel_workers = 8
max_parallel_maintenance_workers = 4

# Background Writer
bgwriter_delay = 200ms
bgwriter_lru_maxpages = 100
bgwriter_lru_multiplier = 2.0

# Statement Timeout
statement_timeout = 30s
idle_in_transaction_session_timeout = 60s

# Logging
log_min_duration_statement = 1000  # Log queries > 1 second
log_checkpoints = on
log_connections = off
log_disconnections = off
log_lock_waits = on
log_temp_files = 0
log_autovacuum_min_duration = 0

# Auto-vacuum tuning
autovacuum = on
autovacuum_max_workers = 4
autovacuum_naptime = 10s
autovacuum_vacuum_threshold = 50
autovacuum_analyze_threshold = 50
autovacuum_vacuum_scale_factor = 0.1
autovacuum_analyze_scale_factor = 0.05
```

### Database Indexes

```sql
-- Critical indexes for CHM performance

-- Devices table
CREATE INDEX idx_devices_status ON devices(status) WHERE deleted_at IS NULL;
CREATE INDEX idx_devices_type_vendor ON devices(device_type, vendor) WHERE deleted_at IS NULL;
CREATE INDEX idx_devices_last_seen ON devices(last_seen DESC) WHERE deleted_at IS NULL;

-- Metrics table
CREATE INDEX idx_metrics_device_timestamp ON metrics(device_id, timestamp DESC);
CREATE INDEX idx_metrics_metric_type ON metrics(metric_type, timestamp DESC);
CREATE INDEX idx_metrics_partition ON metrics(device_id, DATE(timestamp));

-- Alerts table
CREATE INDEX idx_alerts_device_status ON alerts(device_id, status) WHERE deleted_at IS NULL;
CREATE INDEX idx_alerts_severity_created ON alerts(severity, created_at DESC) WHERE status = 'active';
CREATE INDEX idx_alerts_acknowledged ON alerts(acknowledged_at) WHERE acknowledged_at IS NOT NULL;

-- Audit logs table
CREATE INDEX idx_audit_user_timestamp ON audit_logs(user_id, timestamp DESC);
CREATE INDEX idx_audit_action_type ON audit_logs(action_type, timestamp DESC);

-- Create partial indexes for common queries
CREATE INDEX idx_active_devices ON devices(id) WHERE status = 'active' AND deleted_at IS NULL;
CREATE INDEX idx_pending_alerts ON alerts(id) WHERE status = 'pending' AND deleted_at IS NULL;

-- Create composite indexes for complex queries
CREATE INDEX idx_device_metrics_composite ON metrics(device_id, metric_type, timestamp DESC);

-- Optimize JSONB queries
CREATE INDEX idx_devices_config_gin ON devices USING gin(configuration);
CREATE INDEX idx_metrics_tags_gin ON metrics USING gin(tags);
```

### Table Partitioning

```sql
-- Partition large tables for better performance

-- Partition metrics table by month
CREATE TABLE metrics_partitioned (
    LIKE metrics INCLUDING ALL
) PARTITION BY RANGE (timestamp);

-- Create monthly partitions
CREATE TABLE metrics_2024_01 PARTITION OF metrics_partitioned
    FOR VALUES FROM ('2024-01-01') TO ('2024-02-01');

CREATE TABLE metrics_2024_02 PARTITION OF metrics_partitioned
    FOR VALUES FROM ('2024-02-01') TO ('2024-03-01');

-- Automated partition creation
CREATE OR REPLACE FUNCTION create_monthly_partition()
RETURNS void AS $$
DECLARE
    partition_date DATE;
    partition_name TEXT;
    start_date DATE;
    end_date DATE;
BEGIN
    partition_date := DATE_TRUNC('month', CURRENT_DATE);
    partition_name := 'metrics_' || TO_CHAR(partition_date, 'YYYY_MM');
    start_date := partition_date;
    end_date := partition_date + INTERVAL '1 month';
    
    EXECUTE format('CREATE TABLE IF NOT EXISTS %I PARTITION OF metrics_partitioned FOR VALUES FROM (%L) TO (%L)',
        partition_name, start_date, end_date);
END;
$$ LANGUAGE plpgsql;

-- Schedule monthly partition creation
SELECT cron.schedule('create-partition', '0 0 1 * *', 'SELECT create_monthly_partition()');
```

## 🔥 Redis Optimization

### Redis Configuration

```conf
# redis.conf - Optimized for CHM

# Memory management
maxmemory 4gb
maxmemory-policy allkeys-lru
maxmemory-samples 5

# Persistence (disable for cache-only)
save ""
appendonly no

# Performance
tcp-keepalive 60
tcp-backlog 511
timeout 0

# Slow log
slowlog-log-slower-than 10000
slowlog-max-len 128

# Client output buffer limits
client-output-buffer-limit normal 0 0 0
client-output-buffer-limit replica 256mb 64mb 60
client-output-buffer-limit pubsub 32mb 8mb 60

# Threading (Redis 6+)
io-threads 4
io-threads-do-reads yes

# Active defragmentation
activedefrag yes
active-defrag-ignore-bytes 100mb
active-defrag-threshold-lower 10
active-defrag-threshold-upper 25
```

### Caching Strategy

```python
# chm/services/cache_service.py
from functools import wraps
import hashlib
import json

class CacheService:
    """Intelligent caching service."""
    
    # Cache TTLs
    TTL_SHORT = 60  # 1 minute
    TTL_MEDIUM = 300  # 5 minutes
    TTL_LONG = 3600  # 1 hour
    TTL_VERY_LONG = 86400  # 24 hours
    
    @staticmethod
    def cache_key(*args, **kwargs):
        """Generate cache key from arguments."""
        key_data = json.dumps({"args": args, "kwargs": kwargs}, sort_keys=True)
        return hashlib.md5(key_data.encode()).hexdigest()
    
    def cache_result(self, ttl=TTL_MEDIUM, prefix=""):
        """Decorator for caching function results."""
        def decorator(func):
            @wraps(func)
            async def wrapper(*args, **kwargs):
                # Generate cache key
                cache_key = f"{prefix}:{func.__name__}:{self.cache_key(*args, **kwargs)}"
                
                # Try to get from cache
                cached = await redis_client.get(cache_key)
                if cached:
                    return json.loads(cached)
                
                # Execute function
                result = await func(*args, **kwargs)
                
                # Store in cache
                await redis_client.setex(
                    cache_key,
                    ttl,
                    json.dumps(result)
                )
                
                return result
            return wrapper
        return decorator

# Usage example
@cache_service.cache_result(ttl=CacheService.TTL_LONG, prefix="devices")
async def get_device_metrics(device_id: int):
    # Expensive database query
    pass
```

## ⚡ Network Optimization

### Nginx Configuration

```nginx
# nginx.conf - Optimized for CHM

user nginx;
worker_processes auto;
worker_rlimit_nofile 65535;
error_log /var/log/nginx/error.log warn;
pid /var/run/nginx.pid;

events {
    worker_connections 4096;
    use epoll;
    multi_accept on;
}

http {
    include /etc/nginx/mime.types;
    default_type application/octet-stream;

    # Performance optimizations
    sendfile on;
    tcp_nopush on;
    tcp_nodelay on;
    keepalive_timeout 65;
    keepalive_requests 100;
    reset_timedout_connection on;
    client_body_timeout 10;
    client_header_timeout 10;
    send_timeout 10;

    # Buffer sizes
    client_body_buffer_size 128k;
    client_max_body_size 10m;
    client_header_buffer_size 1k;
    large_client_header_buffers 4 4k;
    output_buffers 1 32k;
    postpone_output 1460;

    # Gzip compression
    gzip on;
    gzip_vary on;
    gzip_proxied any;
    gzip_comp_level 6;
    gzip_types text/plain text/css text/xml text/javascript 
               application/json application/javascript application/xml+rss 
               application/rss+xml application/atom+xml image/svg+xml 
               text/x-js text/x-cross-domain-policy application/x-font-ttf 
               application/x-font-opentype application/vnd.ms-fontobject 
               image/x-icon;

    # Cache settings
    proxy_cache_path /var/cache/nginx levels=1:2 keys_zone=api_cache:10m 
                     max_size=1g inactive=60m use_temp_path=off;

    # Rate limiting
    limit_req_zone $binary_remote_addr zone=api:10m rate=10r/s;
    limit_req_zone $binary_remote_addr zone=auth:10m rate=5r/m;

    # Upstream configuration
    upstream chm_backend {
        least_conn;
        keepalive 32;
        
        server chm-app-1:8000 max_fails=3 fail_timeout=30s;
        server chm-app-2:8000 max_fails=3 fail_timeout=30s;
        server chm-app-3:8000 max_fails=3 fail_timeout=30s;
    }

    server {
        listen 80;
        listen [::]:80;
        server_name chm.yourdomain.com;
        return 301 https://$server_name$request_uri;
    }

    server {
        listen 443 ssl http2;
        listen [::]:443 ssl http2;
        server_name chm.yourdomain.com;

        # SSL configuration
        ssl_certificate /etc/nginx/ssl/cert.pem;
        ssl_certificate_key /etc/nginx/ssl/key.pem;
        ssl_session_timeout 1d;
        ssl_session_cache shared:SSL:50m;
        ssl_session_tickets off;
        ssl_protocols TLSv1.2 TLSv1.3;
        ssl_ciphers ECDHE-RSA-AES128-GCM-SHA256:ECDHE-ECDSA-AES128-GCM-SHA256;
        ssl_prefer_server_ciphers off;

        # OCSP stapling
        ssl_stapling on;
        ssl_stapling_verify on;

        # Security headers
        add_header Strict-Transport-Security "max-age=63072000" always;
        add_header X-Frame-Options "DENY" always;
        add_header X-Content-Type-Options "nosniff" always;

        # API endpoints
        location /api {
            limit_req zone=api burst=20 nodelay;
            
            proxy_pass http://chm_backend;
            proxy_http_version 1.1;
            proxy_set_header Upgrade $http_upgrade;
            proxy_set_header Connection "upgrade";
            proxy_set_header Host $host;
            proxy_set_header X-Real-IP $remote_addr;
            proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
            proxy_set_header X-Forwarded-Proto $scheme;
            
            # Caching for GET requests
            proxy_cache api_cache;
            proxy_cache_valid 200 1m;
            proxy_cache_use_stale error timeout http_500 http_502 http_503 http_504;
            proxy_cache_bypass $http_cache_control;
            add_header X-Cache-Status $upstream_cache_status;
            
            # Timeouts
            proxy_connect_timeout 5s;
            proxy_send_timeout 10s;
            proxy_read_timeout 10s;
        }

        # WebSocket endpoints
        location /ws {
            proxy_pass http://chm_backend;
            proxy_http_version 1.1;
            proxy_set_header Upgrade $http_upgrade;
            proxy_set_header Connection "upgrade";
            proxy_set_header Host $host;
            proxy_set_header X-Real-IP $remote_addr;
            proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
            proxy_read_timeout 86400;
        }

        # Static files
        location /static {
            alias /app/static;
            expires 30d;
            add_header Cache-Control "public, immutable";
        }

        # Health check
        location /health {
            access_log off;
            proxy_pass http://chm_backend;
        }
    }
}
```

## 🐳 Container Optimization

### Docker Resource Limits

```yaml
# docker-compose.yml
services:
  chm-app:
    image: chm:latest
    deploy:
      resources:
        limits:
          cpus: '2.0'
          memory: 2G
        reservations:
          cpus: '1.0'
          memory: 1G
    environment:
      - PYTHONUNBUFFERED=1
      - PYTHONDONTWRITEBYTECODE=1
      - MALLOC_ARENA_MAX=2
      - PYTHONMAXFD=1048576
    ulimits:
      nofile:
        soft: 65535
        hard: 65535
      nproc:
        soft: 32768
        hard: 32768
```

### Kubernetes Resource Management

```yaml
apiVersion: v1
kind: ResourceQuota
metadata:
  name: chm-quota
  namespace: chm
spec:
  hard:
    requests.cpu: "20"
    requests.memory: 40Gi
    limits.cpu: "40"
    limits.memory: 80Gi
    persistentvolumeclaims: "10"
    services.loadbalancers: "2"

---
apiVersion: v1
kind: LimitRange
metadata:
  name: chm-limits
  namespace: chm
spec:
  limits:
  - max:
      cpu: "4"
      memory: 8Gi
    min:
      cpu: 100m
      memory: 128Mi
    default:
      cpu: "1"
      memory: 1Gi
    defaultRequest:
      cpu: 500m
      memory: 512Mi
    type: Container
```

## 📈 Monitoring & Profiling

### Application Profiling

```python
# chm/core/profiling.py
import cProfile
import pstats
from io import StringIO
import asyncio
from pyinstrument import Profiler

class PerformanceProfiler:
    """Performance profiling utilities."""
    
    @staticmethod
    def profile_sync(func):
        """Profile synchronous function."""
        def wrapper(*args, **kwargs):
            profiler = cProfile.Profile()
            profiler.enable()
            
            result = func(*args, **kwargs)
            
            profiler.disable()
            
            # Print stats
            s = StringIO()
            ps = pstats.Stats(profiler, stream=s).sort_stats('cumulative')
            ps.print_stats(20)
            
            logger.debug(f"Profile for {func.__name__}:\n{s.getvalue()}")
            
            return result
        return wrapper
    
    @staticmethod
    def profile_async(func):
        """Profile async function."""
        async def wrapper(*args, **kwargs):
            profiler = Profiler()
            profiler.start()
            
            result = await func(*args, **kwargs)
            
            profiler.stop()
            
            logger.debug(f"Profile for {func.__name__}:\n{profiler.output_text()}")
            
            return result
        return wrapper

# Usage
@PerformanceProfiler.profile_async
async def expensive_operation():
    # Your code here
    pass
```

### Performance Metrics

```python
# chm/metrics/performance.py
from prometheus_client import Histogram, Counter, Gauge

# Define metrics
request_duration = Histogram(
    'http_request_duration_seconds',
    'HTTP request latency',
    ['method', 'endpoint', 'status']
)

db_query_duration = Histogram(
    'db_query_duration_seconds',
    'Database query latency',
    ['query_type', 'table']
)

cache_hits = Counter(
    'cache_hits_total',
    'Total cache hits',
    ['cache_type']
)

cache_misses = Counter(
    'cache_misses_total',
    'Total cache misses',
    ['cache_type']
)

active_connections = Gauge(
    'active_connections',
    'Number of active connections',
    ['connection_type']
)

# Middleware to track metrics
@app.middleware("http")
async def track_metrics(request: Request, call_next):
    start_time = time.time()
    
    response = await call_next(request)
    
    duration = time.time() - start_time
    request_duration.labels(
        method=request.method,
        endpoint=request.url.path,
        status=response.status_code
    ).observe(duration)
    
    return response
```

## 🎯 Performance Benchmarks

### Load Testing Script

```bash
#!/bin/bash
# load-test.sh

# Install k6
wget https://github.com/grafana/k6/releases/download/v0.45.0/k6-v0.45.0-linux-amd64.tar.gz
tar -xzf k6-v0.45.0-linux-amd64.tar.gz
sudo mv k6-v0.45.0-linux-amd64/k6 /usr/local/bin/

# Run load test
k6 run --vus 100 --duration 30s load-test.js
```

```javascript
// load-test.js
import http from 'k6/http';
import { check, sleep } from 'k6';

export let options = {
  stages: [
    { duration: '2m', target: 100 },  // Ramp up
    { duration: '5m', target: 100 },  // Stay at 100 users
    { duration: '2m', target: 200 },  // Ramp up
    { duration: '5m', target: 200 },  // Stay at 200 users
    { duration: '2m', target: 0 },    // Ramp down
  ],
  thresholds: {
    http_req_duration: ['p(95)<500', 'p(99)<1000'],
    http_req_failed: ['rate<0.1'],
  },
};

const BASE_URL = 'https://chm.yourdomain.com';

export default function () {
  // Test various endpoints
  let responses = http.batch([
    ['GET', `${BASE_URL}/api/v1/devices`],
    ['GET', `${BASE_URL}/api/v1/metrics/latest`],
    ['GET', `${BASE_URL}/api/v1/alerts/active`],
  ]);

  for (let response of responses) {
    check(response, {
      'status is 200': (r) => r.status === 200,
      'response time < 500ms': (r) => r.timings.duration < 500,
    });
  }

  sleep(1);
}
```

## 📊 Performance Checklist

### Application Level
- [ ] Enable uvloop for async operations
- [ ] Configure appropriate worker count
- [ ] Implement connection pooling
- [ ] Enable response compression
- [ ] Implement caching strategy
- [ ] Optimize database queries
- [ ] Use batch operations where possible
- [ ] Implement pagination for large datasets

### Database Level
- [ ] Tune PostgreSQL configuration
- [ ] Create appropriate indexes
- [ ] Implement table partitioning
- [ ] Regular VACUUM and ANALYZE
- [ ] Monitor slow queries
- [ ] Use prepared statements
- [ ] Optimize connection pool settings

### Infrastructure Level
- [ ] Configure Nginx caching
- [ ] Enable HTTP/2
- [ ] Implement CDN for static assets
- [ ] Configure rate limiting
- [ ] Optimize container resources
- [ ] Enable horizontal scaling
- [ ] Configure load balancing

### Monitoring
- [ ] Set up performance metrics
- [ ] Configure alerting thresholds
- [ ] Implement distributed tracing
- [ ] Regular load testing
- [ ] Monitor resource utilization
- [ ] Track error rates
- [ ] Analyze slow transactions

---

This performance tuning guide should be regularly reviewed and updated based on actual production metrics and changing requirements.