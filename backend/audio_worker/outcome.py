"""Why a call the assistant placed never happened.

Originate runs asynchronously: Asterisk accepts the request and reports what
became of it later, in an OriginateResponse event. Nothing was listening for
that, so a call that failed the instant it was tried — wrong number, trunk down,
nobody home — looked from the phone exactly like a call still in progress. The
user waits for a result that is never coming.

Every reason below ends up in front of someone who cannot use a phone and has
just asked for help with one. "Reason: 3" is not an answer; "That number rang
out" is.
"""

from __future__ import annotations

# Asterisk's AST_CONTROL / cause codes as they arrive on OriginateResponse.
REASONS = {
    "0": "The call could not be started.",
    "1": "That number rang out — nobody answered.",
    "2": "That number is not reachable right now.",
    # Still ringing when the timeout fired: the same thing to the user as 1.
    "3": "That number rang, but nobody answered.",
    "4": "",  # Answered. Not a failure.
    "5": "That number was busy.",
    "8": "The network could not put the call through.",
}

# When the trunk itself is the problem, the number is not worth blaming.
TRUNK_TROUBLE = {"0", "8"}


def explain(reason: str, response: str = "") -> str:
    """One sentence for the user about a call that did not happen."""
    code = str(reason or "").strip()
    said = REASONS.get(code)
    if said:
        return said
    if (response or "").strip().lower() == "failure":
        return "The call could not be placed. Check the number and try again."
    return "The call did not go through."


def is_failure(response: str, reason: str) -> bool:
    """True when the call never got anywhere.

    Reason 4 is answered, which is the one case that is not a failure however
    the response field reads.
    """
    if str(reason or "").strip() == "4":
        return False
    return (response or "").strip().lower() != "success"


def blames_the_trunk(reason: str) -> bool:
    """Whether this looks like our telephony rather than their number.

    Worth separating: a user retyping a number that was never the problem is a
    waste of their time, and repeated trunk failures are something we should be
    fixing rather than asking them to work around.
    """
    return str(reason or "").strip() in TRUNK_TROUBLE
