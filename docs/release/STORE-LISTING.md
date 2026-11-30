# Store listing copy — review draft

Name: CallAssist India
Subtitle: Calls, with a little help
Support: rehaancubes@gmail.com

## Description

The live copy is in both consoles and is identical on each (1,899 characters, well inside Apple's and Play's 4,000 limit). It is reproduced here so the repo is not the stale copy:

    Make everyday phone calls with assistance that fits the way you communicate.

    Read live captions and reply by typing - your words are spoken aloud into the call in a natural voice. The person you are calling needs nothing special. To them it is an ordinary phone call.

    ACCESSIBLE CALLING - FREE
    For people who are deaf, hard of hearing, non-speaking, or who find speaking on calls difficult.
    - Read what the other person says as live captions
    - Type a reply and CallAssist speaks it aloud for you
    - Captions can be translated into the language you read
    - Suggested replies you can send with one tap, fitted to what was just said
    - Saved phrases for the things you say often
    - Caption text scales up to 160% across the whole app

    CALLING ASSISTANT - PAID
    For anyone who would rather not make the call themselves.
    - Tell it what to call about, by typing or speaking
    - It rings the number, says it is an AI assistant, and handles the conversation
    - It speaks the language of whoever answers
    - Read the result afterwards: what happened, the key facts, and what to do next
    - Book a call for later, retry if nobody answers, or wait on hold

    VISITING INDIA
    India speaks hundreds of languages, and a phone call is where that gets hard. Pick the language you read and the language the other person speaks: their words arrive as captions in yours, and what you type is spoken to them in theirs. CallAssist is available worldwide, so you can set it up before you travel.

    YOUR DATA
    Check the recipient and the request before any call begins. Choose how long transcripts are kept, export your account information, or delete your account from Privacy settings.

    Internet access and relevant device permissions are required. Some features require a paid subscription; prices, billing periods and eligible offers are shown at checkout. AI and speech recognition can make mistakes, so verify important information.

The VISITING INDIA section was added on 2026-09-20 at the owner's request, once the app was set available in all 175 App Store countries: a visitor who does not share a language with a driver, a landlord or a hospital desk is a real user of the same translation feature the accessible side uses. It claims live translation and nothing more — no per-language coverage list, no sign language. Apple keywords were extended to `…,accessibility,translate` (95 of 100 characters) at the same time.

Still do not advertise unlimited usage, guaranteed call completion, instant incoming calls, or unsupported pricing, and do not add sign-language or per-language coverage claims until those pass release acceptance testing.

## Screenshots

Capture real release UI with fictional test contacts and requests, never real phone numbers or private call content. Suggested order: home / request confirmation / live captions / request result / privacy controls. Prepare current required sizes from App Store Connect and Play Console. Screenshots of disabled or prototype features must not be used. See the review screenshot tooling; recapture final signed build once release configuration is connected.

## Reviewer notes

This app uses Firebase phone authentication. Provide an isolated reviewer phone number and test SMS code configured in Firebase, in the private review-information field, not the public listing or repository. Provision its own line and restricted test destinations. Explain incoming-call permission setup and how to exercise the assistant against a consenting test recipient.

The emergency-calling disclaimer was removed from both listings on 2026-09-20 at the owner's decision: the app dials ordinary numbers, and "emergency" for these users often means reaching a person rather than a public emergency service. Note that short codes (112, 100, 108) are rejected by `to_e164` and do not connect. Provide support, privacy, terms and deletion URLs after website approval/publication. Fill out age rating, export-compliance and content declarations accurately in the store consoles. Verify developer identity, agreements, banking/tax information and testing-track requirements in each console.
