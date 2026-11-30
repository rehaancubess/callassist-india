"""Opening a websocket, across the versions of the library in play.

The `websockets` package renamed the header argument in v14. The PBX ships 13.x
and development machines tend to have 15.x, so both spellings have to work —
pinning one version breaks the other machine, and this code has to run on both.
"""

from __future__ import annotations

import logging
from typing import Dict, Optional

log = logging.getLogger("audio_worker.ws")


def _header_kwarg() -> str:
    import websockets

    version = getattr(websockets, "__version__", "0")
    try:
        major = int(version.split(".")[0])
    except ValueError:
        major = 0
    return "additional_headers" if major >= 14 else "extra_headers"


async def connect(url: str, headers: Dict[str, str], timeout: int = 15):
    """Connects to [url], or returns None with the reason logged.

    Never raises. Every caller is on a live call, where losing the extra —
    captions, or the assistant's voice — must not take the call down with it.
    """
    try:
        import websockets
    except ImportError:
        log.error("websockets is not installed; run pip3 install websockets")
        return None

    preferred = _header_kwarg()
    other = "extra_headers" if preferred == "additional_headers" else "additional_headers"
    for kwarg in (preferred, other):
        try:
            return await websockets.connect(
                url, max_size=None, open_timeout=timeout, **{kwarg: headers}
            )
        except TypeError:
            # Wrong spelling for this version; try the other before giving up.
            continue
        except Exception as exc:
            log.warning("could not open %s: %s", url.split("?")[0], exc)
            return None
    log.error("neither header argument was accepted by this websockets version")
    return None
