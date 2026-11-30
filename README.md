# CallAssist India

**A phone call you can read and type.** For people who are deaf, hard of
hearing or non-speaking, and for anyone who lands in India without the
language.

Built for **India Runs on Voice** (Scaler × Wispr Flow) — Track 05, Everyday
access.

Demo film: **https://youtu.be/Sza5Tbn4EFw** · App Store:
**https://apps.apple.com/in/app/id6808497997** · **callassistindia.com**

---

## What it does

Voice is the interface on both ends of the call, but neither person has to
change how they talk.

- **You read what they say.** Live captions, in your language, while the other
  person speaks theirs.
- **You type, and they hear a voice.** What you type is spoken down the line in
  a voice you choose.
- **Either direction, any pair of languages.** Hindi, Bengali, Marathi, Telugu,
  Tamil, Gujarati, Kannada, Malayalam, Punjabi, Urdu, Odia, Assamese, Nepali,
  Sindhi, Sanskrit, English.
- **An assistant that makes the call for you.** Say what the call is about and
  it rings the number, has the conversation out loud in the local language, and
  tells you what was said.
- **It answers your incoming calls too**, finds out who is calling, and reports
  back afterwards.

## Why it is a real phone call

India does not permit dialling real phones over the internet. Rather than
route around that, CallAssist runs on a **licensed telecom line with real
Indian numbers**.

That is the whole difference. The person on the other end gets an ordinary
phone call — no app to install, no link to click, no account. A delivery rider
or a doctor's receptionist never learns they are talking to software.

## Why voice, for India

There are roughly **300 certified Indian Sign Language interpreters** for a
deaf and hard of hearing population the WHO and others put between **18 and 63
million**. India has **22 official languages**; the handful of phones that
caption calls at all do it for the world's biggest ones.

Accessible calling is free, with no paperwork and no proof asked. The paid
assistant is what keeps it that way.

## How it is built

| Piece | What it is |
|---|---|
| `lib/` | Flutter app — calling, captions, typed speech, assistant |
| `backend/` | Python worker on the PBX: speech, translation, assistant calls |
| `backend/account-api/` | Cloud Run service that allocates lines and numbers |
| `review-site/` | Public accessibility, privacy and deletion site |
| `tools/` | PBX provisioning and deployment |

Asterisk handles SIP; signalling is WSS through Cloudflare, so the sentences
people type never travel in the clear.

**No Firebase configuration, SIP credentials or PBX address are in this
repository.** See [SETUP.md](SETUP.md) for what to supply.

## Run

```sh
flutter pub get
flutter run \
  --dart-define=PBX_HOST=your.pbx.host \
  --dart-define=PBX_EXTENSION=your-extension \
  --dart-define=PBX_PASSWORD=your-password
```

Without those the app still runs and shows every screen; it simply cannot
register with a PBX, and says so.

To exercise purchases, run against RevenueCat's Test Store, which serves its
own products — no App Store Connect entry, sandbox Apple Account or StoreKit
configuration file is involved, and `flutter run` is enough:

```sh
flutter run --dart-define=REVENUECAT_IOS_API_KEY=test_YOUR_TEST_STORE_KEY
```

The key is in RevenueCat under Project settings → API keys → Test Store. Test
subscriptions renew on accelerated timers and cancel after five renewals.
Release builds refuse a `test_` key rather than configure with it, because a
Test Store key that ships keeps taking purchases against products that charge
nobody.

## Verify

```sh
dart format --output=none --set-exit-if-changed lib test && flutter analyze && flutter test
```

## Account types

An account is **Access** or **Assistant**, never both, and the choice is made
once during sign-up. This is not cosmetic — it changes navigation and what the
app sells:

| | Access | Assistant |
|---|---|---|
| Price | Free | Paid; dedicated number after verified payment |
| Public number | One shared outgoing-only number | Exclusive number from provisioned inventory |
| Tabs | Home / Calls / You | Home / Assistant / Calls / You |
| Onboarding | Communication profile, languages, voice, self-declaration | Languages only |
| Home leads with | Call someone | Ask your assistant |
| Sees assistant upsells | **Never** | Until subscribed |

Access users never see the assistant tab, the paywall, or any upgrade prompt.
That is deliberate: the free tier is a different account, not a trial, and
`test/layout_test.dart` asserts an Access home advertises nothing.

Gate on `app.path.hasAccess` / `app.path.hasAssistant` for **account type**, and
on `app.isSubscribed` for **whether they have paid**. The two are different
questions and were deliberately given different names.

## Layout

```
lib/
  theme/app_theme.dart      Palette, type scale, component themes
  widgets/app_widgets.dart  Shared components — cards, rows, choices, headers
  models/models.dart        Domain types, free of Flutter imports
  data/languages.dart       Language catalog — add a language in one entry
  data/demo_data.dart       Sample content; delete this when the API lands
  state/app_state.dart      In-memory app state (ChangeNotifier + InheritedNotifier)
  screens/                  onboarding, home, call, calls, contacts,
                            assistant, emergency, you
```

State is a plain `ChangeNotifier` reached
through `AppScope`, so the state layer can be swapped for a real client without
touching the screens.

## Calling: what is proven

The app is a WebRTC endpoint that speaks SIP over WebSocket straight to
Asterisk. Verified working on a real iPhone, 23 Aug 2026:

- registers as extension `8043513852` (`ws://PBX_LAN_HOST:8088/ws`)
- places a call, negotiates DTLS-SRTP, two-way audio confirmed against the
  echo test on extension `600`

**On the LAN only.** Over the public IP, signalling works but audio does not:
Asterisk advertises media on `PBX_HOST:21xxx`, and UDP `21000-21999` is
not forwarded to `PBX_LAN_HOST`, so nothing inbound arrives. A packet capture
showed RTP leaving the PBX toward the handset and nothing coming back. With
`strictrtp=yes` the channel then tears itself down after a few seconds — the
"call connects then drops silently" symptom.

Two ways to fix it, in order of effort: forward `21000-21999/udp` to the PBX,
or run a TURN server. TURN is what production needs anyway — carrier CGNAT will
break direct media for plenty of users regardless of forwarding.

The `Same WiFi` / `Mobile data` toggle on the PBX screen (You -> Developer)
switches between the two paths at runtime.

### Reaching the PBX

Host and port must move together. The public IP forwards different ports to
different machines, and mixing them lands on someone else's PBX that answers
401 to our credentials:

| Path | URL | Notes |
|---|---|---|
| LAN | `ws://PBX_LAN_HOST:8088/ws` | our Asterisk, audio works |
| Public | `ws://PBX_HOST:8090/ws` | our Asterisk, signalling only |
| — | `PBX_HOST:8088` | a **different** PBX; do not use |
| — | `PBX_HOST:5070/udp` | our Asterisk, plain SIP (MicroSIP uses this) |

## Routing

The root screen is a function of state — `app.dart` picks `AppShell` or
`OnboardingFlow` from `state.onboarded`. **Do not `pushReplacement` over the
root route.** Doing so tears out the route that signing out needs to swap back,
and sign-out silently does nothing (this was a real bug). Anything that needs to
appear right after onboarding goes through a state flag instead — see
`consumePaywallPending()`.

Inside a dialog builder, read the theme from the builder's own context, not the
enclosing one. The outer context can be deactivated before the dialog rebuilds,
which throws. `test/session_test.dart` covers this.

## Adding a language

Append one `AppLanguage` to `kLanguages` in `lib/data/languages.dart`. Nothing
else in the app hardcodes a language list. Mark it
`support: LanguageSupport.preview` if quality is not yet good enough to present
without a caveat — the UI labels those as beta rather than hiding the difference.

## Accessibility

Caption size is a first-class control and scales the whole app up to 160%. Every
screen is covered by `test/layout_test.dart`, which renders it at 100% and 160%
and fails on any overflow. Use `ScreenHeader`, `CardHeading` and `SpaciousBody`
from `app_widgets.dart` rather than hand-rolling those layouts — they exist
because the hand-rolled versions broke at large text.

## Release limitations

Emergency calling has been removed. Secure production SIP provisioning, WSS,
TURN, final store signing and billing configuration remain outstanding.
Background calls require the prepared PBX route, push credentials and device
permission setup; they are not established by a successful local build alone.
Sign input is excluded from this release; legacy sign preferences use typed replies.
Account controls require the HTTPS account API and updated Firestore rules.
The release review is the source of truth; older implementation notes above may
describe development milestones rather than current deployment state.
