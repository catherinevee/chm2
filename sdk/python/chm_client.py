"""
CHM Python SDK - Client library for CHM API.

Example usage:
    from chm_client import CHMClient
    
    client = CHMClient("https://chm.yourdomain.com", username="admin", password="password")
    
    # Get all devices
    devices = client.devices.list()
    
    # Get specific device
    device = client.devices.get(device_id=1)
    
    # Create alert
    alert = client.alerts.create(
        device_id=1,
        severity="critical",
        message="CPU usage high"
    )
"""

import json
import time
from typing import Dict, List, Optional, Any, Union
from datetime import datetime, timedelta
import requests
from requests.adapters import HTTPAdapter
from urllib3.util.retry import Retry
import logging

logger = logging.getLogger(__name__)


class CHMException(Exception):
    """Base exception for CHM SDK."""
    pass


class AuthenticationError(CHMException):
    """Authentication failed."""
    pass


class APIError(CHMException):
    """API request failed."""
    pass


class RateLimitError(CHMException):
    """Rate limit exceeded."""
    pass


class BaseResource:
    """Base class for API resources."""
    
    def __init__(self, client: 'CHMClient'):
        self.client = client
    
    def _request(
        self,
        method: str,
        endpoint: str,
        params: Optional[Dict] = None,
        json_data: Optional[Dict] = None,
        **kwargs
    ) -> Union[Dict, List]:
        """Make API request."""
        return self.client.request(method, endpoint, params=params, json=json_data, **kwargs)


class DeviceResource(BaseResource):
    """Device management endpoints."""
    
    def list(
        self,
        page: int = 1,
        per_page: int = 100,
        status: Optional[str] = None,
        device_type: Optional[str] = None,
        vendor: Optional[str] = None
    ) -> List[Dict]:
        """List all devices."""
        params = {
            "page": page,
            "per_page": per_page
        }
        if status:
            params["status"] = status
        if device_type:
            params["device_type"] = device_type
        if vendor:
            params["vendor"] = vendor
        
        return self._request("GET", "/api/v1/devices", params=params)
    
    def get(self, device_id: int) -> Dict:
        """Get specific device."""
        return self._request("GET", f"/api/v1/devices/{device_id}")
    
    def create(
        self,
        hostname: str,
        ip_address: str,
        device_type: str,
        **kwargs
    ) -> Dict:
        """Create new device."""
        data = {
            "hostname": hostname,
            "ip_address": ip_address,
            "device_type": device_type,
            **kwargs
        }
        return self._request("POST", "/api/v1/devices", json_data=data)
    
    def update(self, device_id: int, **kwargs) -> Dict:
        """Update device."""
        return self._request("PUT", f"/api/v1/devices/{device_id}", json_data=kwargs)
    
    def delete(self, device_id: int) -> bool:
        """Delete device."""
        self._request("DELETE", f"/api/v1/devices/{device_id}")
        return True
    
    def get_metrics(
        self,
        device_id: int,
        metric_type: Optional[str] = None,
        start_time: Optional[datetime] = None,
        end_time: Optional[datetime] = None
    ) -> List[Dict]:
        """Get device metrics."""
        params = {}
        if metric_type:
            params["metric_type"] = metric_type
        if start_time:
            params["start_time"] = start_time.isoformat()
        if end_time:
            params["end_time"] = end_time.isoformat()
        
        return self._request("GET", f"/api/v1/devices/{device_id}/metrics", params=params)
    
    def execute_command(self, device_id: int, command: str) -> Dict:
        """Execute command on device."""
        data = {"command": command}
        return self._request("POST", f"/api/v1/devices/{device_id}/execute", json_data=data)


class MetricResource(BaseResource):
    """Metrics management endpoints."""
    
    def list(
        self,
        device_id: Optional[int] = None,
        metric_type: Optional[str] = None,
        start_time: Optional[datetime] = None,
        end_time: Optional[datetime] = None,
        page: int = 1,
        per_page: int = 1000
    ) -> List[Dict]:
        """List metrics."""
        params = {
            "page": page,
            "per_page": per_page
        }
        if device_id:
            params["device_id"] = device_id
        if metric_type:
            params["metric_type"] = metric_type
        if start_time:
            params["start_time"] = start_time.isoformat()
        if end_time:
            params["end_time"] = end_time.isoformat()
        
        return self._request("GET", "/api/v1/metrics", params=params)
    
    def create(
        self,
        device_id: int,
        metric_type: str,
        value: float,
        timestamp: Optional[datetime] = None,
        tags: Optional[Dict] = None
    ) -> Dict:
        """Create metric."""
        data = {
            "device_id": device_id,
            "metric_type": metric_type,
            "value": value,
            "timestamp": (timestamp or datetime.utcnow()).isoformat(),
            "tags": tags or {}
        }
        return self._request("POST", "/api/v1/metrics", json_data=data)
    
    def aggregate(
        self,
        device_id: int,
        metric_type: str,
        aggregation: str = "avg",
        interval: str = "1h",
        start_time: Optional[datetime] = None,
        end_time: Optional[datetime] = None
    ) -> List[Dict]:
        """Get aggregated metrics."""
        params = {
            "device_id": device_id,
            "metric_type": metric_type,
            "aggregation": aggregation,
            "interval": interval
        }
        if start_time:
            params["start_time"] = start_time.isoformat()
        if end_time:
            params["end_time"] = end_time.isoformat()
        
        return self._request("GET", "/api/v1/metrics/aggregate", params=params)


class AlertResource(BaseResource):
    """Alert management endpoints."""
    
    def list(
        self,
        status: Optional[str] = None,
        severity: Optional[str] = None,
        device_id: Optional[int] = None,
        page: int = 1,
        per_page: int = 100
    ) -> List[Dict]:
        """List alerts."""
        params = {
            "page": page,
            "per_page": per_page
        }
        if status:
            params["status"] = status
        if severity:
            params["severity"] = severity
        if device_id:
            params["device_id"] = device_id
        
        return self._request("GET", "/api/v1/alerts", params=params)
    
    def get(self, alert_id: int) -> Dict:
        """Get specific alert."""
        return self._request("GET", f"/api/v1/alerts/{alert_id}")
    
    def create(
        self,
        device_id: int,
        severity: str,
        title: str,
        message: str,
        **kwargs
    ) -> Dict:
        """Create alert."""
        data = {
            "device_id": device_id,
            "severity": severity,
            "title": title,
            "message": message,
            **kwargs
        }
        return self._request("POST", "/api/v1/alerts", json_data=data)
    
    def acknowledge(self, alert_id: int, notes: Optional[str] = None) -> Dict:
        """Acknowledge alert."""
        data = {"notes": notes} if notes else {}
        return self._request("POST", f"/api/v1/alerts/{alert_id}/acknowledge", json_data=data)
    
    def resolve(self, alert_id: int, resolution: str) -> Dict:
        """Resolve alert."""
        data = {"resolution": resolution}
        return self._request("POST", f"/api/v1/alerts/{alert_id}/resolve", json_data=data)


class UserResource(BaseResource):
    """User management endpoints."""
    
    def list(self, page: int = 1, per_page: int = 100) -> List[Dict]:
        """List users."""
        params = {"page": page, "per_page": per_page}
        return self._request("GET", "/api/v1/users", params=params)
    
    def get(self, user_id: int) -> Dict:
        """Get specific user."""
        return self._request("GET", f"/api/v1/users/{user_id}")
    
    def create(
        self,
        username: str,
        email: str,
        password: str,
        role: str = "user",
        **kwargs
    ) -> Dict:
        """Create user."""
        data = {
            "username": username,
            "email": email,
            "password": password,
            "role": role,
            **kwargs
        }
        return self._request("POST", "/api/v1/users", json_data=data)
    
    def update(self, user_id: int, **kwargs) -> Dict:
        """Update user."""
        return self._request("PUT", f"/api/v1/users/{user_id}", json_data=kwargs)
    
    def delete(self, user_id: int) -> bool:
        """Delete user."""
        self._request("DELETE", f"/api/v1/users/{user_id}")
        return True
    
    def get_current(self) -> Dict:
        """Get current authenticated user."""
        return self._request("GET", "/api/v1/users/me")


class ReportResource(BaseResource):
    """Reporting endpoints."""
    
    def availability(
        self,
        device_id: Optional[int] = None,
        start_date: Optional[datetime] = None,
        end_date: Optional[datetime] = None
    ) -> Dict:
        """Get availability report."""
        params = {}
        if device_id:
            params["device_id"] = device_id
        if start_date:
            params["start_date"] = start_date.isoformat()
        if end_date:
            params["end_date"] = end_date.isoformat()
        
        return self._request("GET", "/api/v1/reports/availability", params=params)
    
    def performance(
        self,
        device_id: Optional[int] = None,
        metric_type: Optional[str] = None,
        period: str = "24h"
    ) -> Dict:
        """Get performance report."""
        params = {"period": period}
        if device_id:
            params["device_id"] = device_id
        if metric_type:
            params["metric_type"] = metric_type
        
        return self._request("GET", "/api/v1/reports/performance", params=params)
    
    def sla(
        self,
        start_date: Optional[datetime] = None,
        end_date: Optional[datetime] = None
    ) -> Dict:
        """Get SLA compliance report."""
        params = {}
        if start_date:
            params["start_date"] = start_date.isoformat()
        if end_date:
            params["end_date"] = end_date.isoformat()
        
        return self._request("GET", "/api/v1/reports/sla", params=params)
    
    def export(
        self,
        report_type: str,
        format: str = "pdf",
        **params
    ) -> bytes:
        """Export report."""
        params["format"] = format
        response = self._request(
            "GET",
            f"/api/v1/reports/{report_type}/export",
            params=params,
            stream=True
        )
        return response.content


class CHMClient:
    """Main CHM API client."""
    
    def __init__(
        self,
        base_url: str,
        username: Optional[str] = None,
        password: Optional[str] = None,
        api_key: Optional[str] = None,
        timeout: int = 30,
        verify_ssl: bool = True,
        max_retries: int = 3
    ):
        """
        Initialize CHM client.
        
        Args:
            base_url: CHM API base URL
            username: Username for authentication
            password: Password for authentication
            api_key: API key for authentication (alternative to username/password)
            timeout: Request timeout in seconds
            verify_ssl: Verify SSL certificates
            max_retries: Maximum number of retries for failed requests
        """
        self.base_url = base_url.rstrip("/")
        self.timeout = timeout
        self.verify_ssl = verify_ssl
        
        # Set up session with retry strategy
        self.session = requests.Session()
        retry_strategy = Retry(
            total=max_retries,
            backoff_factor=1,
            status_forcelist=[429, 500, 502, 503, 504],
        )
        adapter = HTTPAdapter(max_retries=retry_strategy)
        self.session.mount("http://", adapter)
        self.session.mount("https://", adapter)
        
        # Authentication
        self.access_token = None
        self.refresh_token = None
        self.token_expiry = None
        
        if api_key:
            self.session.headers["X-API-Key"] = api_key
        elif username and password:
            self._authenticate(username, password)
        
        # Initialize resources
        self.devices = DeviceResource(self)
        self.metrics = MetricResource(self)
        self.alerts = AlertResource(self)
        self.users = UserResource(self)
        self.reports = ReportResource(self)
    
    def _authenticate(self, username: str, password: str):
        """Authenticate with username and password."""
        response = self.session.post(
            f"{self.base_url}/api/v1/auth/login",
            json={"username": username, "password": password},
            timeout=self.timeout,
            verify=self.verify_ssl
        )
        
        if response.status_code != 200:
            raise AuthenticationError(f"Authentication failed: {response.text}")
        
        data = response.json()
        self.access_token = data["access_token"]
        self.refresh_token = data.get("refresh_token")
        self.token_expiry = datetime.utcnow() + timedelta(seconds=data.get("expires_in", 1800))
        
        self.session.headers["Authorization"] = f"Bearer {self.access_token}"
    
    def _refresh_access_token(self):
        """Refresh access token using refresh token."""
        if not self.refresh_token:
            raise AuthenticationError("No refresh token available")
        
        response = self.session.post(
            f"{self.base_url}/api/v1/auth/refresh",
            json={"refresh_token": self.refresh_token},
            timeout=self.timeout,
            verify=self.verify_ssl
        )
        
        if response.status_code != 200:
            raise AuthenticationError(f"Token refresh failed: {response.text}")
        
        data = response.json()
        self.access_token = data["access_token"]
        self.token_expiry = datetime.utcnow() + timedelta(seconds=data.get("expires_in", 1800))
        
        self.session.headers["Authorization"] = f"Bearer {self.access_token}"
    
    def _ensure_authenticated(self):
        """Ensure client is authenticated."""
        if self.access_token and self.token_expiry:
            if datetime.utcnow() >= self.token_expiry - timedelta(seconds=60):
                self._refresh_access_token()
    
    def request(
        self,
        method: str,
        endpoint: str,
        params: Optional[Dict] = None,
        json: Optional[Dict] = None,
        **kwargs
    ) -> Union[Dict, List, requests.Response]:
        """
        Make API request.
        
        Args:
            method: HTTP method
            endpoint: API endpoint
            params: Query parameters
            json: JSON body
            **kwargs: Additional arguments for requests
        
        Returns:
            Parsed JSON response or raw response for streams
        """
        self._ensure_authenticated()
        
        url = f"{self.base_url}{endpoint}"
        
        response = self.session.request(
            method=method,
            url=url,
            params=params,
            json=json,
            timeout=self.timeout,
            verify=self.verify_ssl,
            **kwargs
        )
        
        # Handle rate limiting
        if response.status_code == 429:
            retry_after = int(response.headers.get("Retry-After", 60))
            raise RateLimitError(f"Rate limit exceeded. Retry after {retry_after} seconds")
        
        # Handle errors
        if response.status_code >= 400:
            try:
                error_data = response.json()
                error_message = error_data.get("detail", response.text)
            except:
                error_message = response.text
            
            raise APIError(f"API request failed ({response.status_code}): {error_message}")
        
        # Return raw response for streams
        if kwargs.get("stream"):
            return response
        
        # Parse JSON response
        try:
            return response.json()
        except json.JSONDecodeError:
            return response.text
    
    def health_check(self) -> Dict:
        """Check API health."""
        return self.request("GET", "/health")
    
    def get_status(self) -> Dict:
        """Get system status."""
        return self.request("GET", "/api/v1/system/status")
    
    def close(self):
        """Close client session."""
        self.session.close()
    
    def __enter__(self):
        """Context manager entry."""
        return self
    
    def __exit__(self, exc_type, exc_val, exc_tb):
        """Context manager exit."""
        self.close()


# Convenience functions
def create_client(
    base_url: str,
    username: Optional[str] = None,
    password: Optional[str] = None,
    api_key: Optional[str] = None,
    **kwargs
) -> CHMClient:
    """Create CHM client instance."""
    return CHMClient(base_url, username, password, api_key, **kwargs)


if __name__ == "__main__":
    # Example usage
    with create_client(
        "https://chm.yourdomain.com",
        username="admin",
        password="password"
    ) as client:
        # Check health
        health = client.health_check()
        print(f"Health: {health}")
        
        # List devices
        devices = client.devices.list()
        print(f"Found {len(devices)} devices")
        
        # Get device metrics
        if devices:
            metrics = client.devices.get_metrics(devices[0]["id"])
            print(f"Device metrics: {metrics}")
        
        # Get active alerts
        alerts = client.alerts.list(status="active")
        print(f"Active alerts: {len(alerts)}")