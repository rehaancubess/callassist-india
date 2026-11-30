#!/usr/bin/env python3
"""Read-only view of Asterisk media state over AMI, run on the PBX.

    python3 pbx_media_probe.py contacts     # where each phone registered from
    python3 pbx_media_probe.py watch 600    # RTCP reports for a CallAssist call

watch exits 5s after the CallAssist leg hangs up, or at the deadline.
AMI credentials are read from the worker's .env and never printed.
"""
import socket
import sys
import time

ENV = "/home/astrisk/callcentral/.env"
OURS = "80435138"
RTCP_KEYS = ("Channel", "From", "To", "SentPackets", "ReportCount",
             "Report0CumulativeLost", "Report0HighestSequence", "Report0IAJitter", "RTT")


def credentials():
    values = {}
    with open(ENV) as handle:
        for line in handle:
            key, _, value = line.strip().partition("=")
            if key and not key.startswith("#"):
                values[key] = value.strip().strip('"')
    return values.get("AMI_USERNAME", "backend"), values.get("AMI_SECRET", "")


class Ami:
    def __init__(self):
        self.sock = socket.create_connection(("127.0.0.1", 5038), timeout=15)
        self.buffer = b""
        self.count = 0
        self._line()
        user, secret = credentials()
        reply, _ = self.request("Login", Username=user, Secret=secret)
        if reply.get("response", "").lower() != "success":
            sys.exit("AMI login failed: " + reply.get("message", "?"))

    def _line(self):
        while b"\r\n" not in self.buffer:
            chunk = self.sock.recv(65536)
            if not chunk:
                raise EOFError("AMI closed the connection")
            self.buffer += chunk
        line, _, self.buffer = self.buffer.partition(b"\r\n")
        return line.decode("utf-8", "replace")

    def message(self):
        fields, lines = {}, []
        while True:
            line = self._line()
            if not line:
                if lines:
                    return fields, lines
                continue
            lines.append(line)
            key, _, value = line.partition(":")
            fields.setdefault(key.strip().lower(), value.strip())

    def request(self, name, **params):
        self.count += 1
        action_id = "probe-%d" % self.count
        out = ["Action: " + name, "ActionID: " + action_id]
        out += ["%s: %s" % item for item in params.items()]
        self.sock.sendall(("\r\n".join(out) + "\r\n\r\n").encode())
        items = []
        while True:
            fields, lines = self.message()
            if fields.get("actionid") != action_id:
                continue
            if "response" in fields:
                if fields["response"].lower() == "error" or fields.get("eventlist", "").lower() != "start":
                    return fields, lines if not items else items
                continue
            if fields.get("eventlist", "").lower() == "complete":
                return fields, items
            items.append(fields)


def contacts(ami):
    reply, items = ami.request("PJSIPShowContacts")
    print("### contacts (%s)" % reply.get("response", "?"))
    if reply.get("response", "").lower() == "error":
        print("  " + reply.get("message", ""))
    for item in items:
        if OURS in item.get("aor", "") or OURS in item.get("uri", ""):
            print("  aor=%s uri=%s via=%s status=%s rtt_us=%s" % (
                item.get("aor"), item.get("uri"), item.get("viaaddress"),
                item.get("status"), item.get("roundtripusec")))
    reply, items = ami.request("CoreShowChannels")
    print("### channels (%s)" % reply.get("response", "?"))
    for item in items:
        print("  %s state=%s app=%s bridge=%s" % (
            item.get("channel"), item.get("channelstatedesc"),
            item.get("application"), item.get("bridgeid")))


def watch(ami, seconds):
    ami.request("Events", EventMask="on")
    ami.sock.settimeout(1)
    deadline = time.time() + seconds
    hung_up_at = None
    seen_rtcp = 0
    print("watching for up to %ds; place the test call now" % seconds, flush=True)
    while time.time() < deadline:
        if hung_up_at and time.time() - hung_up_at > 5:
            break
        try:
            fields, lines = ami.message()
        except socket.timeout:
            continue
        event = fields.get("event", "")
        channel = fields.get("channel", "")
        if event in ("RTCPSent", "RTCPReceived"):
            seen_rtcp += 1
            detail = {}
            for line in lines:
                key, _, value = line.partition(":")
                if key.strip() in RTCP_KEYS:
                    detail[key.strip()] = value.strip()
            print(time.strftime("%H:%M:%S"), event, " ".join("%s=%s" % kv for kv in detail.items()), flush=True)
        elif event in ("Newchannel", "BridgeEnter", "BridgeLeave", "Hangup") and not channel.startswith(("Snoop/", "UnicastRTP/", "AudioSocket/")):
            print(time.strftime("%H:%M:%S"), event, channel, fields.get("cause-txt", ""), flush=True)
            if event == "Hangup" and OURS in channel:
                hung_up_at = time.time()
    print("done; %d RTCP reports seen" % seen_rtcp, flush=True)


def main():
    mode = sys.argv[1] if len(sys.argv) > 1 else "contacts"
    ami = Ami()
    if mode == "watch":
        watch(ami, int(sys.argv[2]) if len(sys.argv) > 2 else 600)
    else:
        contacts(ami)


if __name__ == "__main__":
    main()
