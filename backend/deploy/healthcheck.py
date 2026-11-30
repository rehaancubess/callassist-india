#!/usr/bin/env python3
"""Read-only readiness check. Exit nonzero for a monitoring service."""
import json
import sys
import urllib.request

try:
    with urllib.request.urlopen('http://127.0.0.1:9094/healthz', timeout=10) as response:
        ready = json.load(response).get('ready') is True
except Exception:
    ready = False
print('ready' if ready else 'unhealthy')
sys.exit(0 if ready else 1)
