"""A tiny local HTTP endpoint for "say this into the call".

The app has one connection to the PBX — SIP — so a typed sentence travels as a
SIP MESSAGE. Asterisk's message context hands it to this endpoint with `CURL()`,
and the worker speaks it into the matching call.

Bound to loopback only. It never faces the network, and it carries no
authentication precisely because nothing outside the box can reach it.
"""

from __future__ import annotations

import asyncio
import base64
import gzip
import json
import logging
import urllib.parse
from typing import Callable, Dict, Optional

log = logging.getLogger("audio_worker.control")


def _uncompressed(raw: bytes) -> bytes:
    """The payload, whether or not it arrived compressed.

    Asterisk drops any SIP MESSAGE body over 1024 bytes and still answers
    202 Accepted, so a long request used to disappear without a trace. The app
    now gzips before encoding, which more than halves it. Falling back to the
    raw bytes keeps older builds working — they are still out on real phones.
    """
    if raw[:2] != b"\x1f\x8b":
        return raw
    try:
        return gzip.decompress(raw)
    except Exception:
        log.warning("payload looked gzipped but would not decompress")
        return raw


class ControlServer:
    """Accepts a request from the dialplan, in either of two forms.

        POST /say            {"type":"say","from":"804...","text":"I am here."}
        GET  /say?b64=<...>  the same JSON, base64 encoded

    The payload's "type" says what to do with it — "say" to speak a typed
    sentence into the call, "sign" to read a sequence of recognised signs into
    a sentence, "language" to name the languages the two people on the call
    use, "mute" to silence the user's microphone on the PBX rather than on the
    phone. All arrive the same way because the app has exactly one connection to
    the PBX, and everything it sends rides on it.

    The second exists because Asterisk splits dialplan function arguments on
    commas, and JSON is full of them — CURL(url,{"type":"say","text":...})
    hands the function three arguments and throws two away. Base64's alphabet
    contains no comma, so the encoded form survives the dialplan intact.
    """

    def __init__(
        self,
        speak: Callable,
        interpret: Optional[Callable] = None,
        start_task: Optional[Callable] = None,
        plan: Optional[Callable] = None,
        set_languages: Optional[Callable] = None,
        set_mute: Optional[Callable] = None,
        host: str = "127.0.0.1",
        port: int = 9093,
    ) -> None:
        self._speak = speak
        self._interpret = interpret
        self._start_task = start_task
        self._plan = plan
        self._set_languages = set_languages
        self._set_mute = set_mute
        self.host = host
        self.port = port

    async def start(self):
        """Binds the endpoint and returns the server, without blocking.

        Split out from [serve_forever] so a test can drive the real socket:
        every other test calls the dispatch layer directly, which is how a
        broken HTTP reader once went unnoticed while every unit test passed.
        """
        server = await asyncio.start_server(self._handle, self.host, self.port)
        log.info("control endpoint on http://%s:%d", self.host, self.port)
        return server

    async def serve_forever(self) -> None:
        server = await self.start()
        async with server:
            await server.serve_forever()

    async def _handle(
        self, reader: asyncio.StreamReader, writer: asyncio.StreamWriter
    ) -> None:
        try:
            request = await asyncio.wait_for(self._read_request(reader), timeout=10)
            # The length of the encoded payload, not just the truncated path.
            # An empty one is a real failure mode — the app sent a message
            # whose body never made it through the dialplan — and it is
            # indistinguishable from a healthy request in a truncated log line.
            encoded = urllib.parse.parse_qs(
                urllib.parse.urlparse(request["path"]).query
            ).get("b64", [""])[0]
            log.info(
                "control %s %s (b64 %d chars, body %d bytes)",
                request["method"],
                request["path"].split("?")[0],
                len(encoded),
                len(request["body"]),
            )
            if not encoded and not request["body"]:
                log.warning(
                    "empty payload — the app sent a message with no body, or "
                    "the dialplan dropped it before CURL"
                )
            status, payload = await self._dispatch(request)
        except Exception:
            # A warning, not a debug line. This is the app asking the server to
            # do something and being told no, with the reason thrown away —
            # which from the phone looks exactly like the feature not working.
            log.warning("control request failed", exc_info=True)
            status, payload = 400, {"ok": False}

        body = json.dumps(payload).encode()
        writer.write(
            (
                "HTTP/1.1 {} OK\r\n"
                "Content-Type: application/json\r\n"
                "Content-Length: {}\r\n"
                "Connection: close\r\n\r\n"
            ).format(status, len(body)).encode()
            + body
        )
        try:
            await writer.drain()
        except Exception:
            pass
        writer.close()

    async def _read_request(self, reader: asyncio.StreamReader) -> Dict:
        start = (await reader.readline()).decode("utf-8", "replace").split()
        headers: Dict[str, str] = {}
        while True:
            line = (await reader.readline()).decode("utf-8", "replace").strip()
            if not line:
                break
            key, _, value = line.partition(":")
            headers[key.strip().lower()] = value.strip()

        length = int(headers.get("content-length", "0") or 0)
        raw = await reader.readexactly(length) if length else b""
        return {
            "method": start[0] if start else "",
            "path": start[1] if len(start) > 1 else "",
            "body": raw.decode("utf-8", "replace"),
        }

    def _payload(self, request: Dict) -> str:
        """The JSON for this request, from the query string or the body."""
        query = urllib.parse.urlparse(request["path"]).query
        encoded = urllib.parse.parse_qs(query).get("b64", [""])[0]
        if encoded:
            # Accept every spelling of base64 that can reach us: the app sends
            # the URL-safe alphabet, and a '+' in a query string arrives as a
            # space — base64 has no space of its own, so that mapping is exact.
            encoded = encoded.replace(" ", "+").replace("-", "+").replace("_", "/")
            try:
                raw = base64.b64decode(encoded + "=" * (-len(encoded) % 4))
            except Exception:
                log.warning("could not decode b64 payload of %d chars", len(encoded))
                return ""
            return _uncompressed(raw).decode("utf-8", "replace")
        return request["body"].strip()

    async def _dispatch(self, request: Dict):
        path = request["path"]
        if not (path.startswith("/say") or path.startswith("/sign")):
            return 404, {"ok": False}

        body = self._payload(request)
        try:
            data = json.loads(body)
        except ValueError:
            # The dialplan may deliver a bare sentence rather than JSON.
            data = {"text": body}

        extension = (data.get("from") or data.get("extension") or "").strip()
        kind = data.get("type") or "say"
        if kind == "sign":
            return await self._read_signs(extension, data)
        if kind == "task":
            return await self._place_call(extension, data)
        if kind == "plan":
            return await self._plan_the_call(extension, data)
        if kind == "language":
            return await self._name_the_languages(extension, data)
        if kind == "mute":
            if not (self._set_mute and extension and isinstance(data.get("on"), bool)):
                return 400, {"ok": False, "error": "need from and on"}
            muted = await self._set_mute(extension, data["on"])
            return (200 if muted else 409), {"ok": bool(muted)}

        text = (data.get("text") or "").strip()
        if not (text and extension):
            return 400, {"ok": False, "error": "need from and text"}

        to = (data.get("to") or "").strip()
        if to:
            spoken = await self._speak(extension, text, data.get("voice"), to)
        else:
            spoken = await self._speak(extension, text, data.get("voice"))
        return (200 if spoken else 409), {"ok": bool(spoken)}

    async def _name_the_languages(self, extension: str, data: Dict):
        """Notes what the other person speaks and what the user reads.

        Never refused for arriving early. The phone sends this as it dials,
        before there is a call to apply it to, and a phone told "no" would have
        nothing useful to do about it.
        """
        their = (data.get("their") or "").strip()
        if not (self._set_languages and extension and their):
            return 400, {"ok": False, "error": "need from and their"}
        await self._set_languages(extension, their, (data.get("reading") or "").strip())
        return 200, {"ok": True}

    async def _place_call(self, extension: str, data: Dict):
        """Starts an assistant call — CallCentral rings someone on request."""
        if not (self._start_task and extension):
            return 400, {"ok": False, "error": "need from"}
        task_id = await self._start_task(extension, data)
        return (
            (202, {"ok": True, "id": task_id})
            if task_id
            else (400, {"ok": False, "error": "could not place the call"})
        )

    async def _plan_the_call(self, extension: str, data: Dict):
        """Works out who to call, when, and what to say — but calls nobody.

        The plan goes back to the user to confirm. A misheard name paired with a
        confident number is a stranger's phone ringing.
        """
        if not (self._plan and extension):
            return 400, {"ok": False, "error": "need from"}
        plan = await self._plan(extension, data)
        return (200, {"ok": True, "plan": plan}) if plan else (
            400,
            {"ok": False, "error": "could not read that request"},
        )

    async def _read_signs(self, extension: str, data: Dict):
        """Turns recognised signs into a sentence and sends it to the app.

        The sentence goes back to the phone rather than being spoken: the user
        confirms it first. Nothing is ever said on their behalf that they have
        not seen.
        """
        gloss = data.get("gloss")
        if isinstance(gloss, str):
            gloss = gloss.split()
        if not (self._interpret and extension and isinstance(gloss, list) and gloss):
            return 400, {"ok": False, "error": "need from and gloss"}

        sentence = await self._interpret(extension, gloss, data.get("language"))
        return (200 if sentence else 409), {"ok": bool(sentence), "text": sentence}
