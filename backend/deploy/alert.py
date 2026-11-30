#!/usr/bin/env python3
"""Prepared notification hook; installing/enabling it requires deployment approval."""
import json
import os
import urllib.request

url = os.environ.get('ALERT_WEBHOOK_URL', '')
if not url.startswith('https://'):
    raise SystemExit('Configure an HTTPS ALERT_WEBHOOK_URL before enabling alerts')
request = urllib.request.Request(url, method='POST',
    data=json.dumps({'text': 'CallAssist India backend readiness check failed. Inspect service status.'}).encode(),
    headers={'Content-Type':'application/json'})
with urllib.request.urlopen(request, timeout=10) as response:
    if response.status >= 300: raise SystemExit(1)
