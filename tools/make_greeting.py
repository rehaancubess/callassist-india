#!/usr/bin/env python3
"""Records the greeting an unsold assistant number answers with.

Run on the PBX, where the worker's OpenAI key already lives, so the invitation
is spoken in the same voice the assistant uses on a real call:

    python3 make_greeting.py --root /home/astrisk/callassist-releases/<rel> \
                             --env  /home/astrisk/callcentral/.env \
                             --text greeting.txt

It writes an 8 kHz mono WAV -- the format Asterisk plays without transcoding --
and leaves installing it into the sounds directory to a separate root step, so
nothing here needs to run privileged.
"""
from __future__ import annotations

import argparse
import asyncio
import os
import shutil
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))


def load_env(path):
    """Reads KEY=VALUE lines without exporting or echoing any of them."""
    if not path:
        return
    with open(path) as handle:
        for line in handle:
            line = line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            key, value = line.split("=", 1)
            os.environ.setdefault(key.strip(), value.strip().strip('"').strip("'"))


async def render(text, voice, out):
    from audio_worker.tts import Speech
    speech = Speech()
    if not speech.configured:
        sys.exit("error: no OPENAI_API_KEY. Pass --env with the worker's env file.")
    # wav_for() sweeps its directory of anything older than ten minutes, so it
    # is handed a directory of its own. Pointing it at /tmp would delete other
    # people's files there.
    scratch = tempfile.mkdtemp(prefix="callassist-greeting.")
    try:
        stem = await speech.wav_for(text, voice=voice, directory=scratch)
        if not stem:
            sys.exit("error: speech synthesis failed (see stderr above).")
        shutil.copyfile(stem + ".wav", out)
    finally:
        shutil.rmtree(scratch, ignore_errors=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", default=os.path.join(HERE, "..", "backend"),
                        help="directory containing the audio_worker package")
    parser.add_argument("--env", default="", help="env file holding OPENAI_API_KEY")
    parser.add_argument("--text", default=os.path.join(HERE, "..", "backend", "deploy", "greeting.txt"))
    parser.add_argument("--voice", default="warmFemale", help="warmFemale, warmMale or neutral")
    parser.add_argument("--out", default="/tmp/callassist-available.wav")
    args = parser.parse_args()

    sys.path.insert(0, os.path.abspath(args.root))
    load_env(args.env)
    text = " ".join(open(args.text).read().split())
    if not text:
        sys.exit("error: the greeting file is empty.")
    asyncio.run(render(text, args.voice, args.out))

    import wave
    with wave.open(args.out) as wav:
        seconds = wav.getnframes() / float(wav.getframerate())
        print("wrote %s -- %d Hz, %d channel(s), %.1f s"
              % (args.out, wav.getframerate(), wav.getnchannels(), seconds))


if __name__ == "__main__":
    main()
