"""A small Asterisk Manager Interface client.

Three things need it:

  * captions — delivered to the app as SIP MESSAGE over the WebSocket the phone
    already has open, so no extra port and no second connection.
  * call detection — an event tells us a call went up, which is when the far
    end starts being captioned.
  * the assistant — Originate places an outbound call the AI then conducts.

AMI is line-oriented: `Key: value` lines, blank line ends a message. Replies and
unsolicited events share one stream, so a single reader task fans them out —
matching replies to their ActionID and passing everything else to listeners.
Reading replies inline instead would drop every event that arrived mid-action.
"""

from __future__ import annotations

import asyncio
import json
import logging
import os
from typing import Awaitable, Callable, Dict, List, Optional

log = logging.getLogger("audio_worker.ami")

EventHandler = Callable[[Dict[str, str]], Awaitable[None]]


class AmiError(RuntimeError):
    pass


class Ami:
    def __init__(
        self,
        host: str = "127.0.0.1",
        port: int = 5038,
        username: Optional[str] = None,
        secret: Optional[str] = None,
    ) -> None:
        self.host = host
        self.port = port
        self._username = username or os.environ.get("AMI_USERNAME", "backend")
        self._secret = secret or os.environ.get("AMI_SECRET", "")
        self._reader: Optional[asyncio.StreamReader] = None
        self._writer: Optional[asyncio.StreamWriter] = None
        self._pump: Optional[asyncio.Future] = None
        self._waiting: Dict[str, asyncio.Future] = {}
        self._handlers: List[EventHandler] = []
        self._action_id = 0
        self._connect_lock = asyncio.Lock()

    @property
    def configured(self) -> bool:
        return bool(self._secret)

    @property
    def connected(self) -> bool:
        return self._writer is not None and not self._writer.is_closing()

    def on_event(self, handler: EventHandler) -> None:
        self._handlers.append(handler)

    async def connect(self) -> bool:
        async with self._connect_lock:
            if self.connected:
                return True
            if not self.configured:
                log.warning("no AMI_SECRET — captions cannot reach the app")
                return False
            try:
                self._reader, self._writer = await asyncio.open_connection(
                    self.host, self.port
                )
                await self._reader.readline()  # greeting banner
                self._pump = asyncio.ensure_future(self._reader_loop())
                reply = await self._action(
                    "Login", Username=self._username, Secret=self._secret
                )
                if reply.get("response", "").lower() != "success":
                    raise AmiError(reply.get("message", "login rejected"))
                log.info("AMI connected as %s", self._username)
                return True
            except Exception as exc:
                log.error("AMI connection failed: %s", exc)
                await self.close()
                return False

    async def run_forever(self) -> None:
        """Keeps the connection up so call events keep arriving."""
        while True:
            if not self.connected:
                if not await self.connect():
                    await asyncio.sleep(5)
                    continue
            await asyncio.sleep(2)

    async def close(self) -> None:
        if self._pump:
            self._pump.cancel()
            self._pump = None
        if self._writer is not None:
            try:
                self._writer.close()
            except Exception:
                pass
        self._reader = None
        self._writer = None
        for future in self._waiting.values():
            if not future.done():
                future.cancel()
        self._waiting.clear()

    # --- Plumbing -----------------------------------------------------------

    async def _reader_loop(self) -> None:
        assert self._reader is not None
        try:
            while True:
                message: Dict[str, str] = {}
                while True:
                    raw = await self._reader.readline()
                    if not raw:
                        raise AmiError("connection closed")
                    line = raw.decode("utf-8", "replace").rstrip("\r\n")
                    if not line:
                        break
                    if ":" in line:
                        key, _, value = line.partition(":")
                        message[key.strip().lower()] = value.strip()
                if not message:
                    continue

                action_id = message.get("actionid")
                waiter = self._waiting.pop(action_id, None) if action_id else None
                if waiter is not None and not waiter.done():
                    waiter.set_result(message)
                elif "event" in message:
                    for handler in self._handlers:
                        try:
                            await handler(message)
                        except Exception:
                            log.debug("AMI event handler failed", exc_info=True)
        except asyncio.CancelledError:
            raise
        except Exception as exc:
            log.info("AMI stream closed (%s)", exc)
            self._writer = None

    async def _action(self, action: str, **fields) -> Dict[str, str]:
        if self._writer is None:
            raise AmiError("not connected")

        self._action_id += 1
        action_id = str(self._action_id)
        future: asyncio.Future = asyncio.get_event_loop().create_future()
        self._waiting[action_id] = future

        lines = ["Action: " + action, "ActionID: " + action_id]
        for key, value in fields.items():
            if value is None:
                continue
            if isinstance(value, (list, tuple)):
                lines.extend("{}: {}".format(key, v) for v in value)
            else:
                lines.append("{}: {}".format(key, value))

        self._writer.write(("\r\n".join(lines) + "\r\n\r\n").encode())
        await self._writer.drain()
        try:
            return await asyncio.wait_for(future, timeout=10)
        except asyncio.TimeoutError:
            self._waiting.pop(action_id, None)
            raise AmiError("timed out waiting for a reply to " + action)

    # --- Actions ------------------------------------------------------------

    async def send_message(self, extension: str, body: str) -> bool:
        """Delivers a SIP MESSAGE to a registered endpoint."""
        if not self.connected and not await self.connect():
            return False
        try:
            reply = await self._action(
                "MessageSend",
                To="pjsip:" + extension,
                From="<sip:callcentral@callcentral>",
                Body=body,
            )
        except Exception as exc:
            log.warning("MessageSend failed: %s", exc)
            return False
        if reply.get("response", "").lower() != "success":
            log.warning("MessageSend rejected: %s", reply.get("message"))
            return False
        return True

    async def send_caption(self, extension: str, payload: dict) -> bool:
        """Sends one caption as JSON, so the app can tell partial from final."""
        return await self.send_message(
            extension, json.dumps(payload, ensure_ascii=False)
        )

    async def originate(
        self,
        channel: str,
        context: Optional[str] = None,
        extension: Optional[str] = None,
        caller_id: Optional[str] = None,
        variables=None,
        timeout_ms: int = 30000,
        application: Optional[str] = None,
        data: Optional[str] = None,
    ) -> Dict[str, str]:
        """Places a call. The assistant uses this to dial on the user's behalf.

        Either into the dialplan (context + extension) or straight into an
        application. The assistant uses the second form to connect the answered
        call directly to AudioSocket, which needs no dialplan entry at all — one
        less thing to keep in step on a PBX shared with another project.
        """
        if not self.connected and not await self.connect():
            raise AmiError("not connected")
        fields = {
            "Channel": channel,
            "CallerID": caller_id,
            "Timeout": timeout_ms,
            "Async": "true",
            "Variable": variables,
        }
        if application:
            fields["Application"] = application
            fields["Data"] = data
        else:
            fields["Context"] = context
            fields["Exten"] = extension
            fields["Priority"] = 1
        return await self._action("Originate", **fields)
