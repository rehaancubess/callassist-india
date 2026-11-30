"""PBX-only migration; preserves originals for rollback and refuses active calls."""
from pathlib import Path
import shutil
import subprocess
import tarfile

def run(*args):
    return subprocess.check_output(args, text=True)

calls = run('asterisk', '-rx', 'core show channels count')
if '0 active calls' not in calls:
    raise SystemExit('Wait for active calls to finish before migration')
release = Path('/home/astrisk/callassist-releases/20260907-review')
backup = Path('/home/astrisk/callassist-backups/cloud-account')
backup.mkdir(parents=True, exist_ok=True)
for path in [release / 'run_worker.py', Path('/etc/asterisk/extensions.conf')]:
    target = backup / path.name
    if not target.exists():
        shutil.copy2(path, target)
with tarfile.open('/home/astrisk/callassist-cloud-worker.tgz') as bundle:
    assert set(bundle.getnames()) == {'run_worker.py', 'audio_worker/account_bridge.py'}
    bundle.extractall(release, filter='data')
subprocess.check_call([str(release / '.venv/bin/python'), '-m', 'py_compile',
                       str(release / 'run_worker.py'), str(release / 'audio_worker/account_bridge.py')])
dropin = Path('/etc/systemd/system/callcentral-audio.service.d/cloud-account.conf')
dropin.write_text('[Service]\nEnvironment=CLOUD_ACCOUNT_MAILBOX=true\n')
conf = Path('/etc/asterisk/extensions.conf')
text = conf.read_text()
start = text.index('[outbound-cli]')
end = text.index('\n[', start + 1)
block = text[start:end]
guard = ' same => n,ExecIf($["${EP}" = "8043513852"]?Gosub(callassist-authorize-outgoing,s,1))\n'
if 'callassist-authorize-outgoing' not in block:
    import re
    block, count = re.subn(r'(?m)^(\s*same\s*=>\s*n,Return\(\))', lambda m: guard + m[0], block)
    assert count == 1
    text = text[:start] + block + text[end:]
for context in ('inbound-did', 'from-internal'):
    marker = '[' + context + ']'
    deny = '\nexten => 8043513852,1,Hangup(21) ; shared outgoing-only number\n'
    if deny not in text[text.index(marker):text.index(marker) + 160]:
        text = text.replace(marker, marker + deny, 1)
include = '#include "callassist-outgoing.conf"'
if include not in text:
    text += '\n' + include + '\n'
conf.write_text(text)
subprocess.check_call(['systemctl', 'daemon-reload'])
subprocess.check_call(['systemctl', 'restart', 'callcentral-audio'])
print(run('asterisk', '-rx', 'dialplan reload'))
print('Cloud mailbox enabled; shared-number guard installed')
