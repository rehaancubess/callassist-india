#!/usr/bin/env python3
"""Runs the AudioSocket worker.

    python3 run_worker.py                 # echo mode, proves the media path
    python3 run_worker.py --port 9092

Echo mode plays the caller's own audio back through the worker. If the caller
hears themselves, audio both arrives from the call and can be injected into it
— everything captions and text-to-speech need.
"""

from __future__ import annotations

import argparse
import asyncio
import logging
import os
import sys
import uuid

from audio_worker.ami import Ami
from audio_worker.ari import Ari
from audio_worker.assistant import (
    AssistantHandler,
    Task,
    discard_voice,
    history_lines,
    missed_callback,
    prepare_voice,
)
from audio_worker.dialling import channel_for
from audio_worker.lines import Lines
from audio_worker.mute import PbxMute
from audio_worker import retry
from audio_worker.outcome import blames_the_trunk, explain, is_failure
from audio_worker.plan import Planner
from audio_worker.schedule import Schedule
from audio_worker.calls import CallWatcher
from audio_worker.cloud import Cloud
from audio_worker.privacy import PrivacyStore, AccountApi, PrivacyError
from audio_worker.account_bridge import PbxCommandWorker
from audio_worker.push import IncomingCalls
from audio_worker.control import ControlServer
from audio_worker.sign import SignReader
from audio_worker.suggest import Suggester
from audio_worker.translate import Translator, WaitingLanguages
from audio_worker.tts import Speech
from audio_worker.server import (
    AudioSocketServer,
    AudioLevelHandler,
    CallHandler,
    CaptionHandler,
    EchoHandler,
    RoutedHandler,
)


class ListenOnlyHandler(CallHandler):
    """Receives audio, sends nothing back. Where speech recognition will go."""


def main() -> int:
    parser = argparse.ArgumentParser(description="CallCentral audio worker")
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=9092)
    parser.add_argument(
        "--mode",
        choices=("echo", "listen", "captions"),
        default="captions",
        help=(
            "captions transcribes the call; echo plays audio back to prove the "
            "media path; listen only receives"
        ),
    )
    parser.add_argument(
        "--extensions",
        default=os.environ.get("CALLASSIST_EXTENSIONS", "8043513852,8043513853"),
        help=(
            "comma separated CallCentral extensions to caption. Only these are "
            "tapped; other projects on this PBX are left alone."
        ),
    )
    parser.add_argument(
        "--language",
        default=None,
        help="ISO code to bias recognition, e.g. en, hi, kn. Omit to auto-detect.",
    )
    parser.add_argument(
        "--trunk",
        default=os.environ.get("TRUNK", "airtel"),
        help="the PJSIP trunk the assistant places calls through",
    )
    parser.add_argument(
        "--schedule",
        default=os.environ.get(
            "SCHEDULE_FILE", "/home/astrisk/callcentral/scheduled.json"
        ),
        help="where calls booked for later are kept across restarts",
    )
    parser.add_argument("--verbose", action="store_true")
    args = parser.parse_args()

    logging.basicConfig(
        level=logging.DEBUG if args.verbose else logging.INFO,
        format="%(asctime)s %(levelname)-7s %(message)s",
        datefmt="%H:%M:%S",
    )

    if args.mode == "echo":
        factory = EchoHandler
    elif args.mode == "listen":
        factory = ListenOnlyHandler
    else:
        ami = Ami()
        speech = Speech()
        signs = SignReader()
        planner = Planner()
        suggester = Suggester()
        translator = Translator()
        cloud = Cloud()
        cloud.start()
        # extension -> the handler for that user's live call, so a typed
        # sentence can be routed into the right conversation.
        live = {}
        # extension -> the languages its phone named for a call that has not
        # connected yet.
        waiting_languages = WaitingLanguages()
        # Filled in below once the watcher exists; a handler only ever calls it
        # while a call is up, which is long after startup.
        play = {"into_call": None}

        async def play_into_call(extension, stem):
            fn = play["into_call"]
            return await fn(extension, stem) if fn else False

        # AudioSocket UUID -> the task the assistant is calling about. A call
        # we placed identifies itself by the UUID we gave it when dialling.
        assistant_calls = {}
        active_assistants = {}
        report = {"finished": None}

        async def finished(task):
            fn = report["finished"]
            if fn:
                await fn(task)

        async def hangup_assistant(task):
            # OriginateResponse supplies the exact trunk channel name. A
            # successful AMI Hangup sends the termination towards the carrier.
            for _ in range(20):
                if task.channel:
                    break
                await asyncio.sleep(0.1)
            if task.channel:
                try:
                    result = await ami._action("Hangup", Channel=task.channel)
                    if result.get("response", "").lower() == "success":
                        return
                except Exception:
                    logging.error("Assistant trunk hangup could not be confirmed")
            # The server closes AudioSocket as a fallback. The originated
            # trunk runs AudioSocket as its application, so its exit ends it.

        # Filled in below once the watcher exists, like [play].
        recover = {"tap": None}

        async def stream_ended(handler):
            """A captions stream closed — usually, but not always, with its call.

            The languages go back on the shelf either way: if the call is still
            up, whatever replaces this stream needs them, and if it is not,
            the note lapses on its own.
            """
            extension = handler.extension
            if not extension:
                return
            their, reading = handler.languages
            if their:
                waiting_languages.note(extension, their, reading)
            fn = recover["tap"]
            if fn:
                asyncio.ensure_future(fn(extension))

        def choose(call_id):
            """Which kind of call just connected."""
            if call_id == "00000000-0000-0000-0000-999999999999":
                return AudioLevelHandler()
            task = assistant_calls.pop(call_id, None)
            if task is not None:
                return AssistantHandler(task, on_finished=finished, on_hangup=hangup_assistant)
            return CaptionHandler(
                language=args.language,
                ami=ami,
                registry=live,
                speech=speech,
                play=play_into_call,
                language_for=cloud.reading_language if cloud.available else None,
                suggester=suggester if suggester.configured else None,
                translator=translator if translator.configured else None,
                their_language_for=waiting_languages.take,
                on_stream_end=stream_ended,
            )

        factory = lambda: RoutedHandler(choose)

    if args.mode == "captions" and not os.environ.get("OPENAI_API_KEY"):
        logging.warning("OPENAI_API_KEY is not set — captions will be skipped")
    server = AudioSocketServer(args.host, args.port, handler_factory=factory)

    loop = asyncio.get_event_loop()
    tasks = [server.serve_forever()]

    if args.mode == "captions":
        # AMI notices a call; ARI attaches the tap that copies the far end.
        # Extension 601 keeps working through the dialplan either way.
        extensions = {e.strip() for e in args.extensions.split(",") if e.strip()}
        ari = Ari(audiosocket_host="{}:{}".format(args.host, args.port))
        watcher = CallWatcher(ari, extensions)
        ami.on_event(watcher.on_ami_event)

        async def into_call(extension, stem):
            """Speaks synthesised audio to the person who was called.

            Into their leg, not the user's. A whisper only reaches the handset
            the audio is already flowing towards, and the user should not hear
            a sentence they typed and can read on screen.
            """
            channel_id = watcher.own.get(extension)
            if not channel_id:
                logging.warning("%s is not on a call — nothing to speak into", extension)
                return False
            return await ari.speak_into(
                extension, channel_id, stem, watcher.peers.get(extension)
            )

        play["into_call"] = into_call
        pbx_mute = PbxMute(ami, watcher.own_names.get)
        watcher.on_call_up = pbx_mute.call_is_up
        # extension -> (the call's channel, a handler that can only speak), for
        # calls whose captions stream is down.
        speech_only = {}

        async def speak(extension, text, voice=None, to=None):
            handler = live.get(extension)
            channel_id = watcher.own.get(extension)
            if handler is None and channel_id:
                # On a call, with no captions stream. It used to be refused as
                # "not on a call", so the one call in twenty whose tap Asterisk
                # dropped lost every typed reply along with its captions.
                known = speech_only.get(extension)
                if known is None or known[0] != channel_id:
                    noted = waiting_languages.take(extension) or {}
                    if noted.get("their"):
                        # Left for the tap that replaces the dead one.
                        waiting_languages.note(
                            extension, noted["their"], noted.get("reading")
                        )
                    reading = noted.get("reading")
                    if not reading and cloud.available:
                        reading = await asyncio.to_thread(cloud.reading_language, extension)
                    known = (channel_id, CaptionHandler.for_speech_only(
                        extension,
                        their=noted.get("their"),
                        reading=reading,
                        speech=speech,
                        play=play_into_call,
                        translator=translator if translator.configured else None,
                    ))
                    speech_only[extension] = known
                    logging.warning(
                        "%s has no captions stream; speaking into the call without it",
                        extension,
                    )
                handler = known[1]
            if handler is None:
                logging.warning("nothing to say into — %s is not on a call", extension)
                return False
            return await handler.say(text, voice, to)

        # channel -> how many times its tap has been put back.
        retapped = {}

        async def recover_tap(extension):
            """Puts a tap back if its stream died and the call did not."""
            # A call that has really ended says so well within this.
            await asyncio.sleep(1.0)
            channel_id = watcher.own.get(extension)
            if not channel_id or live.get(extension) is not None:
                return
            tries = retapped.get(channel_id, 0)
            if tries >= 3:
                logging.error(
                    "the captions stream for %s keeps dying; leaving this call "
                    "without captions", extension,
                )
                return
            if len(retapped) > 200:
                retapped.clear()
            retapped[channel_id] = tries + 1
            logging.warning(
                "the captions stream for %s died while the call is still up; "
                "tapping it again (%d of 3)", extension, tries + 1,
            )
            if not await watcher.retap(extension):
                logging.warning("could not tap %s's call again", extension)

        recover["tap"] = recover_tap

        async def set_languages(extension, their, reading=None):
            """Notes which languages the two people on a call use.

            The phone says so as it dials, when there is no call yet, and again
            once it connects or the user changes their mind.
            """
            handler = live.get(extension)
            if handler is None:
                waiting_languages.note(extension, their, reading)
                return
            await handler.set_languages(their, reading)

        async def interpret(extension, gloss, language=None):
            """Reads signs into a sentence and sends it back to the phone.

            Back to the phone, not into the call: the user reads it and decides
            whether that is what they meant before anyone hears it.
            """
            sentence = await signs.sentence_for(gloss, language)
            if sentence:
                try:
                    await ami.send_caption(
                        extension, {"type": "sign", "text": sentence}
                    )
                except Exception:
                    logging.debug("could not deliver the sentence", exc_info=True)
            return sentence

        lines = Lines(cloud)

        async def permitted(extension):
            try:
                return await asyncio.to_thread(lines.for_call, extension, assistant=True)
            except PrivacyError as refusal:
                # The reason is the entire diagnostic value. "An active paid
                # assistant subscription is required" and "dedicated number is
                # not ready" are different problems with different fixes, and
                # swallowing both left a refused call with no trace anywhere —
                # the request arrived, nothing happened, nothing was logged.
                logging.warning("assistant call refused for %s: %s (%s)",
                                extension, refusal, refusal.status)
                return None
            except Exception:
                logging.warning("could not check the line for %s", extension, exc_info=True)
                return None

        async def start_task(extension, payload):
            """Accepts a call request — now, or at the time the user asked for."""
            if not await permitted(extension):
                return None
            details = dict(payload)
            details["from"] = extension

            when = str(details.get("when") or "now").strip()
            if when and when != "now":
                task = Task.from_payload(details)
                if task is None:
                    logging.warning("not enough detail to schedule a call")
                    return None
                if not channel_for(task.phone, args.trunk):
                    logging.warning("refusing to schedule %r — not a number", task.phone)
                    return None
                details["id"] = task.id
                return task.id if schedule.add(when, details) else None

            return await place_now(details)

        async def place_now(details):
            """Rings the number, now."""
            extension = details.get("from", "")
            assigned_line = await permitted(extension)
            if not assigned_line:
                return None
            task = Task.from_payload(details)
            if task is None:
                logging.warning("not enough detail to place a call for %s", extension)
                return None
            # What was said last time with this number, so a follow-up sounds
            # like one.
            if cloud.available:
                task.history = history_lines(
                    await asyncio.to_thread(cloud.recent_calls, extension, task.phone)
                )

            channel = channel_for(task.phone, args.trunk)
            if not channel:
                logging.warning("refusing to dial %r — not a number", task.phone)
                return None

            call_id = str(uuid.uuid4())
            assistant_calls[call_id] = task
            active_assistants[task.id] = task
            # A booked call or a retry going out: the card on the phone still
            # says when it was due, and should say it is ringing now.
            if str(details.get("when") or "now").strip() != "now" and cloud.available:
                await asyncio.to_thread(
                    cloud.mark_task, extension, task.id,
                    {"status": "calling", "whenLabel": "Now"},
                )
            # Opened before it rings, so the first thing the person hears when
            # they pick up is the assistant, not a second of silence.
            if not await prepare_voice(task):
                logging.warning(
                    "could not open the assistant's session before dialling %s",
                    task.phone,
                )
            try:
                placed = await ami.originate(
                    channel=channel,
                    application="AudioSocket",
                    data="{},{}:{}".format(call_id, args.host, args.port),
                    caller_id=assigned_line["publicNumber"],
                    timeout_ms=45000,
                )
            except Exception:
                assistant_calls.pop(call_id, None)
                active_assistants.pop(task.id, None)
                await discard_voice(task)
                logging.exception("could not place the call for task %s", task.id)
                return None
            # Originate is asynchronous: this only means Asterisk accepted the
            # request. Whether it became a call arrives later, as an event.
            action_id = (placed or {}).get("actionid")
            if action_id:
                attempts[action_id] = (call_id, task, dict(details, id=task.id))
            logging.info("assistant is calling %s for %s", channel, extension)
            return task.id

        # AMI ActionID -> the call we are waiting to hear about.
        attempts = {}

        async def on_originate_result(event):
            """Reports a call that never happened, instead of leaving it hanging."""
            if event.get("event", "") != "OriginateResponse":
                return
            waiting = attempts.pop(event.get("actionid", ""), None)
            if waiting is None:
                return
            call_id, task, details = waiting
            reason, response = event.get("reason", ""), event.get("response", "")
            if not is_failure(response, reason):
                task.channel = event.get("channel", "")
                return

            assistant_calls.pop(call_id, None)
            # Nobody answered, so the session opened while it rang has no call
            # to join. Left open it would sit there until the model times it
            # out, on the meter.
            await discard_voice(task)
            active_assistants.pop(task.id, None)
            why = explain(reason, response)
            task.end_reason = retry.end_reason(reason)
            logging.warning(
                "call to %s never connected (response %s, reason %s)%s",
                task.phone,
                response or "?",
                reason or "?",
                " — this looks like the trunk, not the number"
                if blames_the_trunk(reason)
                else "",
            )

            # Nobody picked up, it was busy, or it would not connect: ring
            # again later if the user asked for that and tries are left.
            again = retry.next_try(details)
            if again is not None:
                at, queued = again
                if schedule.add(queued["when"], queued):
                    await tell_the_user_retrying(task, why, at, queued["attempt"])
                    return
                logging.warning("could not queue a retry for task %s", task.id)

            task.outcome = {
                "done": False,
                "summary": retry.final_summary(why, task.attempt),
                "facts": [],
                "next": "",
            }
            await tell_the_user(task)

        ami.on_event(on_originate_result)

        async def tell_the_user_retrying(task, why, at, attempt):
            """Reports a call that did not connect and is booked to go again.

            The request goes back to waiting rather than failing: the user
            asked for it to be tried again, and "failed" followed by a call
            ringing out twenty minutes later reads as a bug. The thread with
            this number gets a "missed" entry, so if they ring back before the
            retry the assistant can say why it rang.
            """
            summary = retry.waiting_summary(why, at, attempt)
            label = retry.when_label(at)
            if cloud.available:
                await asyncio.to_thread(
                    cloud.save_result,
                    task.extension, task.id,
                    {"done": False, "summary": summary, "facts": [], "next": ""},
                    [],
                    {
                        "status": "scheduled",
                        "whenLabel": label,
                        "attempt": attempt,
                        "endReason": task.end_reason,
                    },
                )
                await asyncio.to_thread(
                    cloud.remember_call,
                    task.extension,
                    task.phone,
                    {
                        "direction": "out",
                        "request": task.request[:300],
                        "summary": "",
                        "done": False,
                        "missed": True,
                        "task": task.id,
                    },
                )
            logging.info("task %s will try again at %s (retry %d of %d)",
                         task.id, at.strftime("%H:%M"), attempt, retry.MAX_RETRIES)
            try:
                await ami.send_caption(
                    task.extension,
                    {
                        "type": "task",
                        "id": task.id,
                        "done": False,
                        "summary": summary,
                        "retryingAt": label,
                        "attempt": attempt,
                        "endReason": task.end_reason,
                    },
                )
            except Exception:
                logging.warning("could not deliver the retry notice", exc_info=True)

        async def place_booked(details):
            """Places a booked call or a retry, and says so if it cannot.

            A booked call that is refused when it comes due — the plan lapsed,
            the number was bad — otherwise leaves its card saying "booked"
            forever.
            """
            if await place_now(details):
                return
            await give_up_on_booked(
                details, "The call booked for this time could not be placed. "
                "Check that your assistant plan is active, then try again.")

        async def give_up_on_booked(details, summary):
            task = Task.from_payload(details)
            if task is None:
                return
            task.end_reason = "failed"
            task.outcome = {"done": False, "summary": summary, "facts": [], "next": ""}
            await tell_the_user(task)

        async def tell_the_user(task):
            """Sends the result of an assistant call back to the phone.

            Without the transcript. AMI carries the whole payload on one line
            and rejects it outright past a limit — "Failed to parse message:
            line too long" — so a good long call used to produce a perfect
            result that never reached anybody. The summary and the facts are
            what the user reads; the transcript is already on the task.
            """
            active_assistants.pop(task.id, None)
            outcome = task.outcome or {}

            # The cloud first: it is the copy that survives the app being shut,
            # and a scheduled call's whole point is that nobody has to be
            # watching. The SIP message below is the fast path for a phone that
            # happens to be listening right now.
            metadata = None
            if getattr(task, "end_reason", ""):
                # Never connected: the app says "No answer", "Busy" or "Failed"
                # in the call list rather than a length it never had.
                metadata = {"endReason": task.end_reason}
            if task.inbound:
                # The app renders a task from fields it wrote when the user
                # created it. Nobody created this one — a caller rang and the
                # assistant picked up — so without these it shows as a bare
                # "Call" with no number. And an answered, handled call is done,
                # not "could not finish": failed is for a call that never
                # connected, which cannot be the case if there is a summary.
                metadata = {
                    "title": "Incoming call from " + task.phone,
                    "phone": task.phone,
                    "target": task.phone,
                    "request": task.request,
                    "whenLabel": "Incoming",
                    "kind": "inbound",
                    "status": "done" if outcome.get("summary") else "failed",
                }
            if cloud.available:
                await asyncio.get_event_loop().run_in_executor(
                    None,
                    lambda: cloud.save_result(
                        task.extension, task.id, outcome, task.transcript,
                        metadata,
                    ),
                )
                # The thread with this number, for whoever picks up next time.
                # A call of ours nobody answered is kept too, marked missed:
                # it is what lets the assistant say why it rang when they ring
                # back. Retries of one request share an entry.
                missed = bool(getattr(task, "end_reason", ""))
                if not (missed and task.inbound):
                    await asyncio.to_thread(
                        cloud.remember_call,
                        task.extension,
                        task.phone,
                        {
                            "direction": "in" if task.inbound else "out",
                            "request": task.request[:300],
                            "summary": "" if missed else str(outcome.get("summary", ""))[:300],
                            "done": bool(outcome.get("done")),
                            "missed": missed,
                            "task": task.id,
                        },
                    )

            summary = str(outcome.get("summary", ""))
            if len(summary) > 600:
                summary = summary[:597].rstrip() + "..."
            try:
                await ami.send_caption(
                    task.extension,
                    {
                        "type": "task",
                        "id": task.id,
                        "done": bool(outcome.get("done")),
                        "summary": summary,
                        "facts": (outcome.get("facts") or [])[:6],
                        "next": str(outcome.get("next", ""))[:300],
                        "endReason": getattr(task, "end_reason", "") or None,
                    },
                )
            except Exception:
                logging.warning("could not deliver the result", exc_info=True)

        report["finished"] = tell_the_user

        async def answer_incoming(extension, caller):
            """Picks up an assistant number on the owner's behalf.

            Nothing rings. The PBX answers and the assistant talks, which is
            what makes an assistant number reachable when the owner's phone is
            closed, switched off, or has not been opened all day — no push, no
            registration, no handset involved at all.

            The result lands in the cloud like any other assistant call, so the
            owner reads who rang and what they wanted when they next look.
            """
            name = ""
            if cloud.available:
                name = await asyncio.to_thread(cloud.display_name_of, extension)
            task = Task(
                task_id="in" + uuid.uuid4().hex[:16],
                phone=caller,
                request="Answer this call and take a message.",
                extension=extension,
                caller_name=name,
                inbound=True,
            )
            # Somebody ringing back a call of ours they missed should not have
            # to explain who they are. Nothing else from the thread is given:
            # a caller who has already spoken to the assistant was otherwise
            # told the old reason we rang on every call back.
            if cloud.available:
                task.missed_request = missed_callback(
                    await asyncio.to_thread(cloud.recent_calls, extension, caller)
                )
            call_id = str(uuid.uuid4())
            assistant_calls[call_id] = task
            active_assistants[task.id] = task
            logging.info("assistant is answering %s on %s", caller, extension)
            return call_id

        async def read_request(extension, payload):
            """Reads a request into a plan, and sends it back to be checked.

            To the phone, not to the dialler. Nobody is called until the user
            has seen who we think they meant.
            """
            plan = await planner.plan(
                str(payload.get("request") or ""),
                contacts=payload.get("contacts") or [],
            )
            if plan:
                delivered = dict(plan)
                delivered["type"] = "plan"
                try:
                    await ami.send_caption(extension, delivered)
                except Exception:
                    logging.debug("could not deliver the plan", exc_info=True)
            return plan

        schedule = Schedule(
            place_booked,
            path=args.schedule,
            on_dropped=lambda job: give_up_on_booked(
                job["task"],
                "This call was due while the calling server was offline, and "
                "it was too late to place it. Book it again if you still need it.",
            ),
        )
        incoming = IncomingCalls(cloud, ami, lines)
        ami.on_event(incoming.on_event)
        privacy = PrivacyStore(cloud)
        # Active assistants remain tracked until their completion callback.
        def busy(extension):
            return extension in live or extension in watcher.own or any(
                t.extension == extension for t in active_assistants.values())
        api = AccountApi(privacy, schedule, busy,
                         lambda: cloud.available and ami.connected, incoming, lines,
                         answer=answer_incoming)
        tasks.extend([api.serve(), privacy.sweep(), incoming.reap()])
        if os.environ.get("CLOUD_ACCOUNT_MAILBOX") == "true":
            # Assistant requests over HTTPS rather than the handset's SIP
            # registration: a call the user asked for should not depend on
            # their phone being online, and an HTTPS body has no 1024-byte cap.
            assistant_ops = {
                "plan": lambda payload: planner.plan(
                    str(payload.get("request") or ""),
                    contacts=payload.get("contacts") or [],
                ),
                "place": start_task,
            }
            tasks.append(PbxCommandWorker(privacy, schedule, busy, incoming,
                                          assistant_ops).run())

        tasks.append(ami.run_forever())
        tasks.append(ari.run())
        tasks.append(schedule.run())
        tasks.append(
            ControlServer(
                speak, interpret, start_task, read_request, set_languages,
                pbx_mute.set,
            ).serve_forever()
        )
        logging.info("captioning calls for %s", ", ".join(sorted(extensions)))

    try:
        loop.run_until_complete(asyncio.gather(*tasks))
    except KeyboardInterrupt:
        print()
        return 0
    return 0


if __name__ == "__main__":
    sys.exit(main())
