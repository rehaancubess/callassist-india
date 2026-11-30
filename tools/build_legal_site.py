#!/usr/bin/env python3
"""Builds the public legal and support pages for Firebase Hosting.

    python3 tools/build_legal_site.py        # writes hosting/public/

The privacy policy and terms are rendered from the same text files the app
shows (assets/legal/*.txt), so the store listing's links and the in-app copy
cannot drift apart. The support and account-deletion pages carry the store
requirements: a support contact, and a way to request deletion without the app.

Deploy with: firebase deploy --only hosting --project callcentral-5526c
"""

from __future__ import annotations

import html
import pathlib
import shutil

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "hosting" / "public"
CONTACT = "rehaancubes@gmail.com"

STYLE = """
:root { --bg:#faf7ef; --fg:#2c2a26; --muted:#666259; --primary:#476442;
  --border:#e6e1d2; --sage:#e6eee3; --peach:#fbeedc; --accent:#a45e23; }
@media (prefers-color-scheme: dark) {
  :root { --bg:#141712; --fg:#ecefe8; --muted:#b3b9ad; --primary:#9cc796;
    --border:#2c3229; --sage:#1f2a1e; --peach:#2e261c; --accent:#e0a063; } }
* { box-sizing:border-box; }
body { margin:0; background:var(--bg); color:var(--fg);
  font:17px/1.6 Arial, Helvetica, sans-serif; }
a { color:var(--primary); }
a:focus-visible { outline:3px solid var(--primary); outline-offset:2px; }
.skip { position:absolute; left:-999px; }
.skip:focus { left:16px; top:16px; background:var(--bg); padding:8px; }
header, main, footer { max-width:760px; margin:0 auto; padding:0 16px; }
header { display:flex; align-items:center; gap:12px; padding-top:20px;
  padding-bottom:16px; border-bottom:1px solid var(--border); }
header img { width:40px; height:40px; }
header a { color:var(--fg); text-decoration:none; font-weight:700;
  font-size:20px; }
header small { display:block; font-size:11px; letter-spacing:.2em;
  color:var(--muted); font-weight:400; }
main { padding-top:32px; padding-bottom:48px; }
h1 { font-family:Georgia, 'Times New Roman', serif; color:var(--primary);
  font-size:34px; line-height:1.2; margin:0 0 8px; }
h2 { font-size:20px; margin:32px 0 6px; }
.meta { color:var(--muted); margin:0 0 24px; }
.eyebrow { color:var(--accent); letter-spacing:.14em; font-size:13px;
  font-weight:700; margin:0 0 6px; }
.notice { background:var(--peach); border-radius:18px; padding:16px 18px;
  margin:24px 0; }
ol { padding-left:22px; }
footer { border-top:1px solid var(--border); padding-top:20px;
  padding-bottom:40px; color:var(--muted); font-size:15px; }
footer nav { display:flex; flex-wrap:wrap; gap:16px; margin-bottom:8px; }
"""


def page(title: str, body: str) -> str:
    return f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{html.escape(title)}</title>
<link rel="icon" href="/cove-idle.png">
<style>{STYLE}</style>
</head>
<body>
<a class="skip" href="#main">Skip to content</a>
<header>
  <img src="/cove-idle.png" alt="">
  <a href="/">CallAssist<small>INDIA</small></a>
</header>
<main id="main">
{body}
</main>
<footer>
  <nav aria-label="Support and legal">
    <a href="/support">Support</a>
    <a href="/privacy">Privacy</a>
    <a href="/terms">Terms</a>
    <a href="/delete-account">Delete account</a>
  </nav>
  <p>CallAssist India does not provide emergency calling.</p>
</footer>
</body>
</html>
"""


def legal(path: pathlib.Path) -> tuple[str, str]:
    """Renders one of the app's plain-text legal documents as HTML.

    The first line is the title and the next two are the byline and contact.
    After that, blank lines separate blocks; a block whose first line has no
    closing punctuation and is followed by more text is a heading.
    """
    lines = path.read_text(encoding="utf-8").strip().split("\n")
    title, byline, contact = lines[0], lines[1], lines[2]
    parts = [f"<h1>{html.escape(title)}</h1>",
             f'<p class="meta">{html.escape(byline)}<br>{html.escape(contact)}</p>']
    blocks = "\n".join(lines[3:]).strip().split("\n\n")
    for block in blocks:
        rows = [r.strip() for r in block.split("\n") if r.strip()]
        if len(rows) > 1 and not rows[0].endswith((".", ":", "!", "?")):
            parts.append(f"<h2>{html.escape(rows[0])}</h2>")
            rows = rows[1:]
        for row in rows:
            parts.append(f"<p>{html.escape(row)}</p>")
    return title, "\n".join(parts)


SUPPORT = f"""
<p class="eyebrow">SUPPORT</p>
<h1>How can we help?</h1>
<p>For help with CallAssist India, email
<a href="mailto:{CONTACT}?subject=CallAssist%20India%20support">{CONTACT}</a>.</p>
<p>Tell us your device model, app version, what you tried and what happened.
Include the approximate time if a call failed. Please leave out private
conversations, passwords and verification codes.</p>
<h2>A call will not connect</h2>
<p>Check your internet connection and microphone permission. Reopen the app and
retry when connected. If the problem continues, contact support.</p>
<h2>Incoming calls do not ring</h2>
<p>Check notification permissions, Focus or Do Not Disturb settings, and whether
your device allows incoming-call alerts. Reopen the app after changing
permissions.</p>
<h2>Subscriptions and purchases</h2>
<p>Use Restore purchases in the app with the store account that made the
purchase. Manage cancellation through
<a href="https://apps.apple.com/account/subscriptions">Apple</a> or
<a href="https://play.google.com/store/account/subscriptions">Google Play</a>.</p>
<h2>Privacy and account deletion</h2>
<p>Use You → Privacy in the app to export data and manage transcripts, or follow
the <a href="/delete-account">account deletion instructions</a>.</p>
<div class="notice">CallAssist India does not provide emergency calling. Use your
phone’s native emergency calling for emergencies.</div>
"""

DELETE = f"""
<p class="eyebrow">ACCOUNT DELETION</p>
<h1>Delete your account</h1>
<p>You can delete your CallAssist India account in the app, or request deletion
by email if you no longer have the app.</p>
<h2>In the app</h2>
<ol>
  <li>End any active calls.</li>
  <li>Open <strong>You → Privacy → Transcripts and data → Delete my account</strong>.</li>
  <li>Read the confirmation and verify your phone number.</li>
</ol>
<h2>Without the app</h2>
<p>Email <a href="mailto:{CONTACT}?subject=CallAssist%20India%20account%20deletion">{CONTACT}</a>
with the subject <strong>CallAssist India account deletion</strong>. Include the
phone number associated with your account. We will verify ownership before
removing data. Never email an SMS verification code, password or payment
details.</p>
<div class="notice"><strong>Subscriptions are separate.</strong> Deleting an
account does not stop store billing. Cancel your subscription in
<a href="https://apps.apple.com/account/subscriptions">Apple subscription settings</a>
or <a href="https://play.google.com/store/account/subscriptions">Google Play</a>.</div>
<h2>What is removed</h2>
<p>Your account, contacts, stored requests, results, transcripts, call history,
device tokens and RevenueCat customer record. Scheduled assistant calls are
cancelled. A deletion marker is retained for seven days to prevent data from
being recreated by interrupted operations. Store transaction records and
provider records follow their own retention rules.</p>
<p>Offline devices may retain local data until they reconnect. Clear app storage
or uninstall the app on those devices to remove its local copy. See the
<a href="/privacy">privacy policy</a> for details about backups and support
correspondence.</p>
<h2 id="delete-data">Delete some data and keep your account</h2>
<p>Call transcripts can be deleted without deleting your account. Open
<strong>You → Privacy → Transcripts and data</strong>, then:</p>
<ol>
  <li>Tap <strong>Delete all transcripts</strong> to permanently remove every
  saved transcript now, or</li>
  <li>Under <strong>Delete transcripts automatically</strong>, choose
  <strong>Right after the call</strong>, <strong>After 24 hours</strong> or
  <strong>After 7 days</strong> so future transcripts are removed for you.</li>
</ol>
<p>This removes full transcripts only. Your account, contacts, call history,
requests and summaries remain until you delete your account. Expired
transcripts are normally cleared by the server within a minute. To ask for
other data to be deleted, email
<a href="mailto:{CONTACT}?subject=CallAssist%20India%20data%20deletion">{CONTACT}</a>
with the phone number on your account.</p>
"""

HOME = """
<h1>CallAssist India</h1>
<p class="meta">Calls, with a little help.</p>
<p>Make everyday phone calls with assistance that fits the way you communicate:
read live captions and type replies that are spoken aloud, or ask an AI
assistant to make a call on your behalf and read the result afterwards.</p>
<p>Published on Google Play by Mobil80 and on the Apple App Store by XcelAudit
Technologies LLP.</p>
<p><a href="/support">Support</a> · <a href="/privacy">Privacy policy</a> ·
<a href="/terms">Terms of use</a> · <a href="/delete-account">Delete your account</a></p>
"""


def main() -> None:
    if OUT.exists():
        shutil.rmtree(OUT)
    OUT.mkdir(parents=True)
    shutil.copy(ROOT / "review-site" / "public" / "cove-idle.png", OUT / "cove-idle.png")
    pages = {
        "index.html": ("CallAssist India", HOME),
        "support.html": ("Support — CallAssist India", SUPPORT),
        "delete-account.html": ("Delete your account — CallAssist India", DELETE),
    }
    for name, source in (("privacy.html", "privacy.txt"), ("terms.html", "terms.txt")):
        title, body = legal(ROOT / "assets" / "legal" / source)
        pages[name] = (title, body)
    for name, (title, body) in pages.items():
        (OUT / name).write_text(page(title, body), encoding="utf-8")
    print("wrote", ", ".join(sorted(pages)), "to", OUT.relative_to(ROOT))


if __name__ == "__main__":
    main()
