# CHM Security Hardening Guide

## 🔒 Security Overview

This guide provides comprehensive security hardening instructions for deploying CHM in production environments. Follow these guidelines to ensure your CHM deployment meets enterprise security standards.

## 📋 Table of Contents

1. [Pre-Deployment Security Checklist](#pre-deployment-security-checklist)
2. [Infrastructure Security](#infrastructure-security)
3. [Application Security](#application-security)
4. [Database Security](#database-security)
5. [Network Security](#network-security)
6. [Authentication & Authorization](#authentication--authorization)
7. [Secrets Management](#secrets-management)
8. [Monitoring & Auditing](#monitoring--auditing)
9. [Incident Response](#incident-response)
10. [Compliance](#compliance)

## ✅ Pre-Deployment Security Checklist

### Critical Items (MUST complete before production)
- [ ] Change ALL default passwords and secrets
- [ ] Generate cryptographically secure keys
- [ ] Enable TLS/SSL for all connections
- [ ] Configure firewall rules
- [ ] Set up intrusion detection
- [ ] Enable audit logging
- [ ] Configure backup encryption
- [ ] Review and restrict permissions
- [ ] Set up vulnerability scanning
- [ ] Implement rate limiting

### Security Key Generation
```bash
# Generate secure SECRET_KEY (32+ characters)
openssl rand -hex 32

# Generate JWT_SECRET_KEY
openssl rand -hex 32

# Generate ENCRYPTION_KEY (Fernet)
python3 -c "from cryptography.fernet import Fernet; print(Fernet.generate_key().decode())"

# Generate database passwords
openssl rand -base64 32

# Generate Redis password
openssl rand -base64 32

# Generate API keys
uuidgen | tr -d '-' | tr '[:lower:]' '[:upper:]'
```

## 🏗️ Infrastructure Security

### Operating System Hardening

#### Linux Security Configuration
```bash
# Update system packages
apt-get update && apt-get upgrade -y

# Install security updates automatically
apt-get install unattended-upgrades
dpkg-reconfigure -plow unattended-upgrades

# Disable unnecessary services
systemctl disable bluetooth
systemctl disable cups
systemctl disable avahi-daemon

# Configure kernel parameters
cat >> /etc/sysctl.conf <<EOF
# IP Spoofing protection
net.ipv4.conf.all.rp_filter = 1
net.ipv4.conf.default.rp_filter = 1

# Ignore ICMP redirects
net.ipv4.conf.all.accept_redirects = 0
net.ipv6.conf.all.accept_redirects = 0

# Ignore send redirects
net.ipv4.conf.all.send_redirects = 0

# Disable source packet routing
net.ipv4.conf.all.accept_source_route = 0
net.ipv6.conf.all.accept_source_route = 0

# Log Martians
net.ipv4.conf.all.log_martians = 1

# Ignore ICMP ping requests
net.ipv4.icmp_echo_ignore_broadcasts = 1

# SYN flood protection
net.ipv4.tcp_syncookies = 1
net.ipv4.tcp_syn_retries = 2
net.ipv4.tcp_synack_retries = 2
net.ipv4.tcp_max_syn_backlog = 4096

# Increase system file descriptor limit
fs.file-max = 65535

# Increase ephemeral IP ports
net.ipv4.ip_local_port_range = 10000 65000

# Enable ExecShield (if available)
kernel.exec-shield = 1
kernel.randomize_va_space = 2
EOF

sysctl -p
```

### Container Security

#### Docker Security Configuration
```yaml
# docker-compose.security.yml
version: '3.8'

services:
  chm-app:
    security_opt:
      - no-new-privileges:true
      - apparmor:docker-default
    cap_drop:
      - ALL
    cap_add:
      - NET_BIND_SERVICE
    read_only: true
    tmpfs:
      - /tmp
      - /app/temp
    user: "1000:1000"
    environment:
      - DOCKER_CONTENT_TRUST=1
```

#### Kubernetes Security Policies
```yaml
# pod-security-policy.yaml
apiVersion: policy/v1beta1
kind: PodSecurityPolicy
metadata:
  name: chm-psp
spec:
  privileged: false
  allowPrivilegeEscalation: false
  requiredDropCapabilities:
    - ALL
  volumes:
    - 'configMap'
    - 'emptyDir'
    - 'projected'
    - 'secret'
    - 'downwardAPI'
    - 'persistentVolumeClaim'
  hostNetwork: false
  hostIPC: false
  hostPID: false
  runAsUser:
    rule: 'MustRunAsNonRoot'
  seLinux:
    rule: 'RunAsAny'
  supplementalGroups:
    rule: 'RunAsAny'
  fsGroup:
    rule: 'RunAsAny'
  readOnlyRootFilesystem: true
```

## 🔐 Application Security

### Security Headers Configuration
```python
# chm/core/security.py
from fastapi import FastAPI
from fastapi.middleware.trustedhost import TrustedHostMiddleware
from starlette.middleware.sessions import SessionMiddleware

def configure_security_headers(app: FastAPI):
    """Configure security headers for the application."""
    
    @app.middleware("http")
    async def add_security_headers(request, call_next):
        response = await call_next(request)
        
        # Security headers
        response.headers["X-Content-Type-Options"] = "nosniff"
        response.headers["X-Frame-Options"] = "DENY"
        response.headers["X-XSS-Protection"] = "1; mode=block"
        response.headers["Strict-Transport-Security"] = "max-age=31536000; includeSubDomains"
        response.headers["Content-Security-Policy"] = (
            "default-src 'self'; "
            "script-src 'self' 'unsafe-inline' 'unsafe-eval'; "
            "style-src 'self' 'unsafe-inline'; "
            "img-src 'self' data: https:; "
            "font-src 'self' data:; "
            "connect-src 'self' wss: https:;"
        )
        response.headers["Referrer-Policy"] = "strict-origin-when-cross-origin"
        response.headers["Permissions-Policy"] = (
            "geolocation=(), microphone=(), camera=(), "
            "magnetometer=(), gyroscope=(), payment=()"
        )
        
        return response
```

### Input Validation & Sanitization
```python
# chm/core/validation.py
import re
import bleach
from typing import Any
from pydantic import validator

class SecurityValidator:
    """Security-focused input validation."""
    
    @staticmethod
    def sanitize_html(value: str) -> str:
        """Remove potentially dangerous HTML."""
        return bleach.clean(value, tags=[], strip=True)
    
    @staticmethod
    def validate_no_sql_injection(value: str) -> str:
        """Check for SQL injection patterns."""
        sql_patterns = [
            r"(\b(SELECT|INSERT|UPDATE|DELETE|DROP|UNION|ALTER|CREATE)\b)",
            r"(--|\||;|\/\*|\*\/)",
            r"(xp_|sp_|0x)",
        ]
        
        for pattern in sql_patterns:
            if re.search(pattern, value, re.IGNORECASE):
                raise ValueError("Potentially malicious input detected")
        
        return value
    
    @staticmethod
    def validate_no_path_traversal(value: str) -> str:
        """Check for path traversal attempts."""
        if any(pattern in value for pattern in ['../', '..\\', '%2e%2e']):
            raise ValueError("Path traversal attempt detected")
        return value
```

### Rate Limiting Configuration
```python
# chm/middleware/rate_limit.py
from slowapi import Limiter, _rate_limit_exceeded_handler
from slowapi.util import get_remote_address
from slowapi.errors import RateLimitExceeded

# Create limiter
limiter = Limiter(
    key_func=get_remote_address,
    default_limits=["100 per minute"],
    storage_uri="redis://localhost:6379"
)

# Configure rate limits
auth_limits = "5 per minute"
api_limits = "100 per minute"
upload_limits = "10 per hour"

# Apply to endpoints
@app.post("/api/v1/auth/login")
@limiter.limit(auth_limits)
async def login(credentials: LoginCredentials):
    pass
```

## 🗄️ Database Security

### PostgreSQL Hardening
```sql
-- Create restricted database user
CREATE USER chm_app WITH PASSWORD 'strong_password_here';
GRANT CONNECT ON DATABASE chm TO chm_app;
GRANT USAGE ON SCHEMA public TO chm_app;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO chm_app;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO chm_app;

-- Revoke unnecessary permissions
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
REVOKE ALL ON DATABASE chm FROM PUBLIC;

-- Enable SSL connections only
ALTER SYSTEM SET ssl = on;
ALTER SYSTEM SET ssl_cert_file = '/etc/postgresql/server.crt';
ALTER SYSTEM SET ssl_key_file = '/etc/postgresql/server.key';

-- Configure connection limits
ALTER SYSTEM SET max_connections = 100;
ALTER SYSTEM SET superuser_reserved_connections = 3;

-- Enable logging
ALTER SYSTEM SET log_connections = on;
ALTER SYSTEM SET log_disconnections = on;
ALTER SYSTEM SET log_statement = 'all';
ALTER SYSTEM SET log_min_duration_statement = 1000;

-- Configure authentication
-- In pg_hba.conf:
# TYPE  DATABASE  USER      ADDRESS       METHOD
hostssl all       chm_app   10.0.0.0/8    scram-sha-256
hostssl all       all       127.0.0.1/32  reject
hostssl all       all       ::1/128       reject
```

### Data Encryption
```python
# chm/core/encryption.py
from cryptography.fernet import Fernet
from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.kdf.pbkdf2 import PBKDF2
import base64

class DataEncryption:
    """Encrypt sensitive data at rest."""
    
    def __init__(self, key: str):
        self.cipher = Fernet(key.encode())
    
    def encrypt_field(self, data: str) -> str:
        """Encrypt a field value."""
        return self.cipher.encrypt(data.encode()).decode()
    
    def decrypt_field(self, encrypted_data: str) -> str:
        """Decrypt a field value."""
        return self.cipher.decrypt(encrypted_data.encode()).decode()
    
    @staticmethod
    def derive_key(password: str, salt: bytes) -> bytes:
        """Derive encryption key from password."""
        kdf = PBKDF2(
            algorithm=hashes.SHA256(),
            length=32,
            salt=salt,
            iterations=100000,
        )
        return base64.urlsafe_b64encode(kdf.derive(password.encode()))
```

## 🌐 Network Security

### Firewall Configuration (UFW)
```bash
# Reset firewall
ufw --force reset

# Default policies
ufw default deny incoming
ufw default allow outgoing
ufw default deny routed

# Allow SSH (restrict source IPs)
ufw allow from 10.0.0.0/8 to any port 22 proto tcp

# Allow HTTPS
ufw allow 443/tcp

# Allow HTTP (redirect to HTTPS)
ufw allow 80/tcp

# PostgreSQL (internal only)
ufw allow from 10.0.0.0/8 to any port 5432 proto tcp

# Redis (internal only)
ufw allow from 10.0.0.0/8 to any port 6379 proto tcp

# Monitoring metrics (internal only)
ufw allow from 10.0.0.0/8 to any port 9090 proto tcp

# Enable firewall
ufw --force enable

# Enable logging
ufw logging on
ufw logging high
```

### TLS/SSL Configuration

#### Nginx SSL Configuration
```nginx
server {
    listen 443 ssl http2;
    server_name chm.yourdomain.com;

    # SSL Configuration
    ssl_certificate /etc/letsencrypt/live/chm.yourdomain.com/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/chm.yourdomain.com/privkey.pem;
    
    # Strong SSL Security
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers ECDHE-RSA-AES128-GCM-SHA256:ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES256-GCM-SHA384:ECDHE-ECDSA-AES256-GCM-SHA384;
    ssl_prefer_server_ciphers off;
    
    # SSL Session
    ssl_session_timeout 1d;
    ssl_session_cache shared:SSL:50m;
    ssl_session_tickets off;
    
    # OCSP Stapling
    ssl_stapling on;
    ssl_stapling_verify on;
    ssl_trusted_certificate /etc/letsencrypt/live/chm.yourdomain.com/chain.pem;
    
    # Security Headers
    add_header Strict-Transport-Security "max-age=63072000; includeSubDomains; preload" always;
    add_header X-Frame-Options "DENY" always;
    add_header X-Content-Type-Options "nosniff" always;
    add_header X-XSS-Protection "1; mode=block" always;
    add_header Referrer-Policy "strict-origin-when-cross-origin" always;
}
```

## 🔑 Authentication & Authorization

### Multi-Factor Authentication (MFA)
```python
# chm/services/mfa_enforcement.py
from typing import Optional
import pyotp

class MFAEnforcement:
    """Enforce MFA for sensitive operations."""
    
    REQUIRED_FOR_ROLES = ["admin", "superuser"]
    REQUIRED_FOR_ACTIONS = [
        "delete_device",
        "modify_credentials",
        "export_data",
        "change_security_settings"
    ]
    
    @staticmethod
    def is_mfa_required(user_role: str, action: str) -> bool:
        """Check if MFA is required."""
        return (
            user_role in MFAEnforcement.REQUIRED_FOR_ROLES or
            action in MFAEnforcement.REQUIRED_FOR_ACTIONS
        )
    
    @staticmethod
    def verify_mfa_token(secret: str, token: str) -> bool:
        """Verify TOTP token."""
        totp = pyotp.TOTP(secret)
        return totp.verify(token, valid_window=1)
```

### Password Policy
```python
# chm/core/password_policy.py
import re
from typing import List

class PasswordPolicy:
    """Enforce strong password requirements."""
    
    MIN_LENGTH = 12
    REQUIRE_UPPERCASE = True
    REQUIRE_LOWERCASE = True
    REQUIRE_NUMBERS = True
    REQUIRE_SPECIAL = True
    SPECIAL_CHARS = "!@#$%^&*()_+-=[]{}|;:,.<>?"
    
    @classmethod
    def validate(cls, password: str) -> List[str]:
        """Validate password against policy."""
        errors = []
        
        if len(password) < cls.MIN_LENGTH:
            errors.append(f"Password must be at least {cls.MIN_LENGTH} characters")
        
        if cls.REQUIRE_UPPERCASE and not re.search(r"[A-Z]", password):
            errors.append("Password must contain uppercase letters")
        
        if cls.REQUIRE_LOWERCASE and not re.search(r"[a-z]", password):
            errors.append("Password must contain lowercase letters")
        
        if cls.REQUIRE_NUMBERS and not re.search(r"\d", password):
            errors.append("Password must contain numbers")
        
        if cls.REQUIRE_SPECIAL and not any(c in cls.SPECIAL_CHARS for c in password):
            errors.append("Password must contain special characters")
        
        # Check for common patterns
        if re.search(r"(.)\1{2,}", password):
            errors.append("Password cannot contain repeated characters")
        
        if re.search(r"(012|123|234|345|456|567|678|789|890)", password):
            errors.append("Password cannot contain sequential numbers")
        
        return errors
```

### Session Security
```python
# chm/core/session_security.py
from datetime import datetime, timedelta
import secrets

class SessionSecurity:
    """Secure session management."""
    
    SESSION_TIMEOUT = timedelta(minutes=30)
    ABSOLUTE_TIMEOUT = timedelta(hours=8)
    CONCURRENT_SESSIONS = 3
    
    @staticmethod
    def generate_session_token() -> str:
        """Generate secure session token."""
        return secrets.token_urlsafe(32)
    
    @staticmethod
    def validate_session(session_data: dict) -> bool:
        """Validate session security."""
        now = datetime.utcnow()
        
        # Check session timeout
        last_activity = session_data.get("last_activity")
        if now - last_activity > SessionSecurity.SESSION_TIMEOUT:
            return False
        
        # Check absolute timeout
        created_at = session_data.get("created_at")
        if now - created_at > SessionSecurity.ABSOLUTE_TIMEOUT:
            return False
        
        # Check IP address binding
        current_ip = session_data.get("current_ip")
        original_ip = session_data.get("original_ip")
        if current_ip != original_ip:
            return False
        
        return True
```

## 🔐 Secrets Management

### Environment Variable Security
```bash
# .env.production (encrypted with git-crypt or sops)
SECRET_KEY=${SECRET_KEY}
JWT_SECRET_KEY=${JWT_SECRET_KEY}
ENCRYPTION_KEY=${ENCRYPTION_KEY}
DB_PASSWORD=${DB_PASSWORD}
REDIS_PASSWORD=${REDIS_PASSWORD}

# Never commit actual values!
```

### HashiCorp Vault Integration
```python
# chm/core/vault_client.py
import hvac

class VaultClient:
    """Integrate with HashiCorp Vault for secrets management."""
    
    def __init__(self, vault_url: str, vault_token: str):
        self.client = hvac.Client(url=vault_url, token=vault_token)
    
    def get_secret(self, path: str) -> dict:
        """Retrieve secret from Vault."""
        response = self.client.secrets.kv.v2.read_secret_version(path=path)
        return response['data']['data']
    
    def rotate_database_credentials(self):
        """Rotate database credentials."""
        self.client.secrets.database.rotate_root_credentials(name='chm-database')
```

### AWS Secrets Manager
```python
# chm/core/aws_secrets.py
import boto3
import json

class AWSSecretsManager:
    """AWS Secrets Manager integration."""
    
    def __init__(self, region: str = 'us-east-1'):
        self.client = boto3.client('secretsmanager', region_name=region)
    
    def get_secret(self, secret_name: str) -> dict:
        """Retrieve secret from AWS Secrets Manager."""
        response = self.client.get_secret_value(SecretId=secret_name)
        return json.loads(response['SecretString'])
    
    def rotate_secret(self, secret_name: str):
        """Trigger secret rotation."""
        self.client.rotate_secret(
            SecretId=secret_name,
            RotationRules={'AutomaticallyAfterDays': 30}
        )
```

## 📊 Monitoring & Auditing

### Security Event Monitoring
```yaml
# alerts/security.yml
groups:
- name: security_alerts
  rules:
  - alert: SuspiciousLoginActivity
    expr: rate(auth_failures_total[5m]) > 0.5
    for: 2m
    labels:
      severity: high
      category: security
    annotations:
      summary: "Suspicious login activity detected"
      description: "High rate of authentication failures from {{ $labels.source_ip }}"

  - alert: PrivilegeEscalation
    expr: security_privilege_escalation_attempts > 0
    for: 1m
    labels:
      severity: critical
      category: security
    annotations:
      summary: "Privilege escalation attempt detected"
      description: "User {{ $labels.user }} attempted privilege escalation"

  - alert: DataExfiltration
    expr: rate(data_export_bytes[5m]) > 100000000
    for: 5m
    labels:
      severity: high
      category: security
    annotations:
      summary: "Potential data exfiltration detected"
      description: "Large data export detected from {{ $labels.user }}"
```

### Audit Logging Configuration
```python
# chm/core/audit_logger.py
import json
from datetime import datetime
from typing import Any, Dict

class SecurityAuditLogger:
    """Enhanced security audit logging."""
    
    SECURITY_EVENTS = [
        "LOGIN_SUCCESS",
        "LOGIN_FAILURE",
        "LOGOUT",
        "PASSWORD_CHANGE",
        "PERMISSION_CHANGE",
        "DATA_ACCESS",
        "DATA_MODIFICATION",
        "DATA_DELETION",
        "CONFIGURATION_CHANGE",
        "PRIVILEGE_ESCALATION",
        "MFA_BYPASS",
        "API_KEY_GENERATION",
        "SUSPICIOUS_ACTIVITY"
    ]
    
    def log_security_event(
        self,
        event_type: str,
        user_id: str,
        ip_address: str,
        details: Dict[str, Any]
    ):
        """Log security-relevant events."""
        if event_type not in self.SECURITY_EVENTS:
            raise ValueError(f"Unknown security event type: {event_type}")
        
        event = {
            "timestamp": datetime.utcnow().isoformat(),
            "event_type": event_type,
            "user_id": user_id,
            "ip_address": ip_address,
            "user_agent": details.get("user_agent"),
            "session_id": details.get("session_id"),
            "resource": details.get("resource"),
            "action": details.get("action"),
            "result": details.get("result"),
            "metadata": details.get("metadata", {})
        }
        
        # Log to secure audit trail (immutable)
        self._write_to_audit_trail(event)
        
        # Send to SIEM if configured
        if self.siem_enabled:
            self._send_to_siem(event)
```

### Intrusion Detection
```bash
# Install and configure AIDE
apt-get install aide

# Initialize AIDE database
aideinit

# Configure AIDE (/etc/aide/aide.conf)
cat >> /etc/aide/aide.conf <<EOF
# CHM Application Files
/app/chm R+b+sha256
/app/chm/backend R+b+sha256
/app/chm/core R+b+sha256

# Configuration Files
/etc/chm R+b+sha256

# Log Files (monitor growth only)
/var/log/chm p+u+g+s+m+c+md5+sha256
EOF

# Create cron job for daily checks
echo "0 3 * * * /usr/bin/aide --check | mail -s 'AIDE Report' security@yourdomain.com" | crontab -
```

## 🚨 Incident Response

### Incident Response Plan
```markdown
## Security Incident Response Procedure

### 1. Detection & Analysis
- Monitor security alerts and logs
- Identify incident type and severity
- Document initial findings

### 2. Containment
- Isolate affected systems
- Disable compromised accounts
- Block malicious IPs

### 3. Eradication
- Remove malware/backdoors
- Patch vulnerabilities
- Reset compromised credentials

### 4. Recovery
- Restore from clean backups
- Monitor for reinfection
- Verify system integrity

### 5. Post-Incident
- Document lessons learned
- Update security controls
- Conduct security training
```

### Automated Response Scripts
```bash
#!/bin/bash
# emergency-lockdown.sh

echo "EMERGENCY LOCKDOWN INITIATED"

# Block all incoming traffic except SSH from admin network
iptables -P INPUT DROP
iptables -A INPUT -p tcp --dport 22 -s 10.0.0.0/8 -j ACCEPT
iptables -A INPUT -m state --state ESTABLISHED,RELATED -j ACCEPT

# Disable all user accounts except admins
for user in $(getent passwd | awk -F: '$3 >= 1000 {print $1}'); do
    if [[ ! "$user" =~ ^(admin|root)$ ]]; then
        usermod -L $user
    fi
done

# Stop application services
systemctl stop chm
docker-compose down

# Create forensic snapshot
dd if=/dev/sda of=/backup/forensic-$(date +%Y%m%d-%H%M%S).img

# Send alert
curl -X POST https://alerts.yourdomain.com/emergency \
  -H "Content-Type: application/json" \
  -d '{"message": "Emergency lockdown activated", "severity": "critical"}'

echo "LOCKDOWN COMPLETE - Await security team instructions"
```

## 📜 Compliance

### GDPR Compliance
```python
# chm/core/gdpr.py
class GDPRCompliance:
    """GDPR compliance utilities."""
    
    @staticmethod
    def anonymize_user_data(user_data: dict) -> dict:
        """Anonymize PII for GDPR compliance."""
        return {
            "id": user_data["id"],
            "email": "REDACTED",
            "name": "REDACTED",
            "ip_address": "REDACTED",
            "created_at": user_data["created_at"],
            "deleted_at": datetime.utcnow()
        }
    
    @staticmethod
    def export_user_data(user_id: str) -> dict:
        """Export all user data for GDPR data portability."""
        # Collect all user data from various sources
        pass
    
    @staticmethod
    def delete_user_data(user_id: str):
        """Complete user data deletion for GDPR right to be forgotten."""
        # Delete or anonymize all user data
        pass
```

### Security Compliance Checklist
- [ ] SOC 2 Type II controls implemented
- [ ] PCI DSS requirements met (if handling cards)
- [ ] HIPAA compliance (if handling health data)
- [ ] ISO 27001 controls in place
- [ ] NIST Cybersecurity Framework aligned
- [ ] CIS Controls implemented
- [ ] OWASP Top 10 mitigated

## 🔧 Security Tools Integration

### Vulnerability Scanning
```bash
# Run OWASP ZAP scan
docker run -t owasp/zap2docker-stable zap-baseline.py \
  -t https://chm.yourdomain.com \
  -r zap-report.html

# Run Nikto scan
nikto -h https://chm.yourdomain.com -output nikto-report.txt

# Run SQLMap for SQL injection testing
sqlmap -u "https://chm.yourdomain.com/api/v1/devices?id=1" \
  --batch --random-agent --level=5 --risk=3
```

### Security Headers Check
```bash
# Check security headers
curl -I https://chm.yourdomain.com | grep -E \
  "Strict-Transport-Security|X-Frame-Options|X-Content-Type-Options|Content-Security-Policy"

# Use securityheaders.com API
curl -X GET "https://securityheaders.com/?q=chm.yourdomain.com&followRedirects=on"
```

## 📝 Security Best Practices Summary

1. **Never use default credentials**
2. **Always encrypt data in transit and at rest**
3. **Implement defense in depth**
4. **Follow principle of least privilege**
5. **Regular security updates and patches**
6. **Continuous security monitoring**
7. **Regular security audits and penetration testing**
8. **Incident response plan and practice**
9. **Security awareness training**
10. **Document security procedures**

---

**Security Contact**: security@yourdomain.com  
**Security Bug Bounty**: https://bugbounty.yourdomain.com  
**Last Security Audit**: [DATE]  
**Next Scheduled Audit**: [DATE]

This security guide should be reviewed and updated regularly to address new threats and vulnerabilities.