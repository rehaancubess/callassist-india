"""Run on the PBX only. Never prints credential values."""
import os
from pathlib import Path
import re

import firebase_admin
from firebase_admin import credentials, firestore

os.umask(0o077)
values = {}
for line in Path('/home/astrisk/callcentral/.env').read_text().splitlines():
    key, sep, value = line.partition('=')
    if sep:
        values[key.strip()] = value.strip().strip('\"').strip("'")
secret = values.get('REVENUECAT_SECRET_API_KEY', '')
if not secret:
    raise SystemExit('RevenueCat secret is missing')
transfer = Path('/home/astrisk/callassist-revenuecat-transfer')
transfer.write_text(secret)
transfer.chmod(0o600)

firebase_admin.initialize_app(credentials.Certificate('/home/astrisk/callcentral/firebase-service-account.json'))
db = firestore.client()
config = Path('/etc/asterisk/pjsip_endpoints.conf').read_text()
sections = re.split(r'(?m)^\[([^\]]+)\][^\n]*\n', config)
passwords = {}
for i in range(1, len(sections), 2):
    if not sections[i].startswith('auth_'):
        continue
    match = re.search(r'(?m)^\s*password\s*=\s*([^;\r\n]+)', sections[i + 1])
    if match:
        passwords[sections[i][5:]] = match.group(1).strip()
count = 0
for endpoint in db.collection('lineInventory').stream():
    item = endpoint.to_dict() or {}
    if item.get('ready') is not True or item.get('quarantined'):
        continue
    if not re.fullmatch(r'804351385[2-9]', endpoint.id):
        continue
    password = passwords.get(endpoint.id)
    if not password:
        raise SystemExit('An inventoried endpoint has no configured SIP password')
    db.collection('sipCredentials').document(endpoint.id).set({'password': password})
    count += 1
print('Provisioned credential records:', count)
print('RevenueCat transfer prepared; values were not logged')
