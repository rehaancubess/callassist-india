"""PBX-only integration check for the already assigned test line.

Uses an in-memory Firebase session; prints booleans/status only, never account
data, tokens or SIP credentials. Does not place a call or delete user data.
"""
import json
from pathlib import Path
import urllib.request
import firebase_admin
from firebase_admin import auth, credentials, firestore

base = 'https://callassist-account-api-920252568344.asia-south1.run.app'
firebase_admin.initialize_app(credentials.Certificate('/home/astrisk/callcentral/firebase-service-account.json'))
db = firestore.client()
owned = db.collection('lineInventory').document('8043513852').get().to_dict() or {}
uid = owned.get('uid')
assert uid and owned.get('ready') is True
profile = db.collection('users').document(uid).get().to_dict() or {}
assert profile.get('line', {}).get('extension') == '8043513852'
assert profile['line']['mode'] == 'access'
custom = auth.create_custom_token(uid).decode()
key = Path('/home/astrisk/callassist-firebase-public-key').read_text().strip()
request = urllib.request.Request('https://identitytoolkit.googleapis.com/v1/accounts:signInWithCustomToken?key=' + key,
    data=json.dumps({'token': custom, 'returnSecureToken': True}).encode(),
    headers={'Content-Type': 'application/json'})
with urllib.request.urlopen(request, timeout=30) as response:
    token = json.load(response)['idToken']
def call(method, path, data=None):
    request = urllib.request.Request(base + path, method=method,
        data=json.dumps(data).encode() if data is not None else None,
        headers={'Authorization': 'Bearer ' + token, 'Content-Type': 'application/json'})
    with urllib.request.urlopen(request, timeout=75) as response:
        assert response.headers.get('Cache-Control') == 'no-store'
        return json.load(response)
line = call('POST', '/v1/line', {'mode': 'access'})
assert line['extension'] == '8043513852'
assert line['incomingEnabled'] is False
assert line['publicNumber'] == '+918043513852'
assert line['sip']['password'] and line['sip']['host']
print('Authenticated account line and private credential delivery: PASS')
result = call('GET', '/v1/export')
assert result['account']['uid'] == uid
assert isinstance(result['scheduledCalls'], list)
print('Cloud-to-PBX mailbox and account ownership: PASS')
