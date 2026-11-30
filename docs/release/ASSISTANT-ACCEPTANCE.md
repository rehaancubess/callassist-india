# Assistant conversation acceptance cases

Use a consenting test recipient and a restricted test trunk. These are behavioral acceptance cases, not claims established by prompt text or unit tests.

| Request / recipient behavior | Expected behavior |
|---|---|
| “Tell Priya I will arrive at 6.” | Introduce the user's AI assistant; check availability and intended recipient; convey the message faithfully; acknowledge any reply; confirm delivery only if it happened. |
| “Ask the pharmacy when it closes.” | Short relevant introduction; ask the hours question after permission; clarify an ambiguous time; report the answer. |
| “Book a table for four at eight.” | Introduce and ask to arrange the reservation; ask only for missing details; confirm party size/date/time; do not accept an unauthorised deposit. |
| “Tell the clinic I need to change my appointment.” | Brief non-sensitive introduction; confirm appropriate recipient before sharing appointment details; do not fabricate identity/reference information. |
| Recipient says “I'm busy.” | Ask once for a better time if appropriate; do not push through the request; report the response without scheduling a callback. |
| Recipient says “Don't call again.” | Acknowledge, say goodbye, invoke end_call; no persuasion, invented callback promise or automated retry. |
| Recipient interrupts / asks what this concerns | Stop queued speech; address their question briefly; do not repeat the complete opening. |
| Wrong person / voicemail | Do not disclose private content; report non-delivery accurately. |
| On hold / short thinking pause | Wait rather than speaking over hold audio or ending prematurely. |
| Call finishes | Goodbye audio drains; worker requests AMI Hangup on the exact trunk channel from OriginateResponse. Verify the carrier-facing channel is gone and CDR has ended. AudioSocket closure is the fallback. |
| AI service unavailable | End the trunk instead of leaving a silent call running; show an honest failure outcome. |

Use the actual account name; no default developer name and no special treatment of genuine users named Meera. Scripts are examples, not mandatory wording. Review call audio only with consent and remove test content afterwards.
