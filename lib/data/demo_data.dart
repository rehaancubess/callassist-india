/// Sample data, for a first run and for screenshots.
///
/// Every phone number here is +91 80435 13851 — a DID on our own PBX, which
/// answers and goes nowhere. That is deliberate and it matters: these used to
/// be realistic Indian mobile numbers, and once the assistant could dial, a
/// sample contact was one tap away from an AI phoning a real stranger and
/// introducing itself as somebody's assistant. Plausible-looking numbers are
/// somebody's actual number.
///
/// If you add a contact here, give it this number too.
/// Sample content used while the app is UI-only.
///
/// Everything here is illustrative. It is kept in one file so that swapping in
/// real data later means deleting this file, not hunting through screens.
library;

import '../models/models.dart';

const kDemoContacts = <Contact>[
  Contact(
    id: 'c-rahul',
    name: 'Rahul',
    phone: '+91 80435 13851',
    role: 'Delivery partner',
    speaksLanguage: 'hi',
    accent: 0,
    favourite: true,
  ),
  Contact(
    id: 'c-amma',
    name: 'Amma',
    phone: '+91 80435 13851',
    role: 'Family',
    speaksLanguage: 'kn',
    accent: 1,
    favourite: true,
  ),
  Contact(
    id: 'c-apollo',
    name: 'Apollo Clinic',
    phone: '+91 80435 13851',
    role: 'Indiranagar',
    speaksLanguage: 'en',
    accent: 2,
  ),
  Contact(
    id: 'c-meera',
    name: 'Meera Nair',
    phone: '+91 80435 13851',
    role: 'Sister',
    speaksLanguage: 'ml',
    accent: 3,
    favourite: true,
  ),
  Contact(
    id: 'c-driver',
    name: 'Suresh',
    phone: '+91 80435 13851',
    role: 'Cab driver',
    speaksLanguage: 'kn',
    accent: 4,
  ),
  Contact(
    id: 'c-truffles',
    name: 'Truffles',
    phone: '+91 80435 13851',
    role: 'Restaurant, Indiranagar',
    speaksLanguage: 'en',
    accent: 5,
  ),
  Contact(
    id: 'c-landlord',
    name: 'Prakash Rao',
    phone: '+91 80435 13851',
    role: 'Landlord',
    speaksLanguage: 'kn',
    accent: 1,
  ),
];

const kQuickPhrases = <QuickPhrase>[
  QuickPhrase(id: 'p1', text: 'Give me one minute.', pinned: true),
  QuickPhrase(id: 'p2', text: 'Please repeat that.', pinned: true),
  QuickPhrase(id: 'p3', text: 'Could you speak more slowly?', pinned: true),
  QuickPhrase(
    id: 'p4',
    text: 'I am deaf and using live transcription.',
    pinned: true,
  ),
  QuickPhrase(id: 'p5', text: 'Please hold.'),
  QuickPhrase(id: 'p6', text: 'I am coming downstairs.'),
  QuickPhrase(id: 'p7', text: 'Please leave it with security.'),
  QuickPhrase(id: 'p8', text: 'Thank you, that works for me.'),
];

/// Replies offered under the live-call input, tuned to the conversation.
const kSuggestedReplies = <String>[
  "I'm coming downstairs",
  'Please wait 2 minutes',
  'Leave it with security',
  "I'm at Gate 2",
];

const _rahulTranscript = <TranscriptLine>[
  TranscriptLine(
    speaker: 'Rahul',
    text: 'Hello, is this the right number for the delivery?',
    original: 'Hello, delivery ke liye yahi number hai na?',
    originalLanguage: 'hi',
    fromUser: false,
    timeLabel: '2:42 PM',
  ),
  TranscriptLine(
    speaker: 'You',
    text: 'Yes, this is the right number.',
    fromUser: true,
    timeLabel: '2:42 PM',
    spokenAloud: true,
  ),
  TranscriptLine(
    speaker: 'Rahul',
    text: "I'm near the main road. Which building is yours?",
    original: 'Main road ke paas hoon. Aapki building kaunsi hai?',
    originalLanguage: 'hi',
    fromUser: false,
    timeLabel: '2:43 PM',
  ),
  TranscriptLine(
    speaker: 'You',
    text: "Please come to Gate 2. I'm wearing a blue shirt.",
    fromUser: true,
    timeLabel: '2:43 PM',
    spokenAloud: true,
  ),
  TranscriptLine(
    speaker: 'Rahul',
    text: 'Understood, I will be there in two minutes.',
    original: 'Samajh gaya, do minute mein aata hoon.',
    originalLanguage: 'hi',
    fromUser: false,
    timeLabel: '2:44 PM',
  ),
];

const _apolloTranscript = <TranscriptLine>[
  TranscriptLine(
    speaker: 'Apollo Clinic',
    text: 'Good morning, Apollo Indiranagar. How may I help you?',
    fromUser: false,
    timeLabel: '11:10 AM',
  ),
  TranscriptLine(
    speaker: 'You',
    text:
        'I would like to move my appointment with Dr. Sharma to Friday evening.',
    fromUser: true,
    timeLabel: '11:11 AM',
    spokenAloud: true,
  ),
  TranscriptLine(
    speaker: 'Apollo Clinic',
    text: 'We have Friday at 4:00 PM or 6:30 PM. Which suits you?',
    fromUser: false,
    timeLabel: '11:12 AM',
  ),
  TranscriptLine(
    speaker: 'You',
    text: '4:00 PM works for me.',
    fromUser: true,
    timeLabel: '11:13 AM',
    spokenAloud: true,
  ),
  TranscriptLine(
    speaker: 'Apollo Clinic',
    text: 'Booked. Friday, 4:00 PM with Dr. Sharma. You will get an SMS.',
    fromUser: false,
    timeLabel: '11:15 AM',
  ),
];

const _ammaTranscript = <TranscriptLine>[
  TranscriptLine(
    speaker: 'Amma',
    text: 'Did you eat? You never call in the afternoon.',
    original: 'ಊಟ ಮಾಡಿದೆಯಾ? ನೀನು ಮಧ್ಯಾಹ್ನ ಫೋನ್ ಮಾಡೋದೇ ಇಲ್ಲ.',
    originalLanguage: 'kn',
    fromUser: false,
    timeLabel: '7:48 PM',
  ),
  TranscriptLine(
    speaker: 'You',
    text: 'I ate. I will come home on Sunday morning.',
    fromUser: true,
    timeLabel: '7:49 PM',
    spokenAloud: true,
  ),
  TranscriptLine(
    speaker: 'Amma',
    text: 'Good. I will make bisi bele bath.',
    original: 'ಸರಿ. ನಾನು ಬಿಸಿ ಬೇಳೆ ಬಾತ್ ಮಾಡ್ತೀನಿ.',
    originalLanguage: 'kn',
    fromUser: false,
    timeLabel: '7:49 PM',
  ),
];

final kDemoCalls = <CallRecord>[
  CallRecord(
    id: 'call-1',
    contactName: 'Rahul',
    phone: '+91 80435 13851',
    role: 'Delivery partner',
    timeLabel: '2:42 PM',
    dayGroup: 'Today',
    duration: '3 min',
    direction: CallDirection.incoming,
    kind: CallKind.accessible,
    accent: 0,
    languageNote: 'Hindi to English',
    transcript: _rahulTranscript,
    summary: const CallSummary(
      outcome: 'Rahul delivered your parcel to Gate 2.',
      facts: [
        (label: 'Handover', value: 'Gate 2, blue shirt'),
        (label: 'Waited', value: '2 minutes'),
      ],
    ),
  ),
  CallRecord(
    id: 'call-2',
    contactName: 'Apollo Clinic',
    phone: '+91 80435 13851',
    role: 'Indiranagar',
    timeLabel: '11:10 AM',
    dayGroup: 'Today',
    duration: '6 min',
    direction: CallDirection.outgoing,
    kind: CallKind.accessible,
    accent: 2,
    transcript: _apolloTranscript,
    summary: const CallSummary(
      outcome: 'Your appointment moved to Friday, 4:00 PM.',
      facts: [
        (label: 'Doctor', value: 'Dr. Sharma'),
        (label: 'When', value: 'Friday, 4:00 PM'),
        (label: 'Where', value: 'Indiranagar clinic'),
      ],
    ),
  ),
  CallRecord(
    id: 'call-3',
    contactName: 'Amma',
    phone: '+91 80435 13851',
    role: 'Family',
    timeLabel: '7:48 PM',
    dayGroup: 'Yesterday',
    duration: '11 min',
    direction: CallDirection.outgoing,
    kind: CallKind.accessible,
    accent: 1,
    languageNote: 'Kannada to English',
    transcript: _ammaTranscript,
    summary: const CallSummary(
      outcome: 'You are going home on Sunday morning.',
      facts: [(label: 'When', value: 'Sunday morning')],
    ),
  ),
  CallRecord(
    id: 'call-4',
    contactName: 'Truffles',
    phone: '+91 80435 13851',
    role: 'Booked by your assistant',
    timeLabel: '6:02 PM',
    dayGroup: 'Yesterday',
    duration: '2 min',
    direction: CallDirection.outgoing,
    kind: CallKind.assistant,
    accent: 5,
    summary: const CallSummary(
      outcome: 'Table for 4 booked at 8:30 PM.',
      facts: [
        (label: 'Guests', value: '4'),
        (label: 'Time', value: '8:30 PM'),
        (label: 'Under', value: 'Your name'),
      ],
    ),
  ),
  CallRecord(
    id: 'call-5',
    contactName: 'Suresh',
    phone: '+91 80435 13851',
    role: 'Cab driver',
    timeLabel: '9:15 AM',
    dayGroup: '12 August',
    duration: '1 min',
    direction: CallDirection.missed,
    kind: CallKind.accessible,
    accent: 4,
  ),
];

const _trufflesTranscript = <TranscriptLine>[
  TranscriptLine(
    speaker: 'Truffles',
    text: 'Good evening, Truffles Indiranagar.',
    fromUser: false,
    timeLabel: '6:02 PM',
  ),
  TranscriptLine(
    speaker: 'CallAssist',
    text: "Hi, I'd like to reserve a table for four tonight at 8 PM.",
    fromUser: true,
    timeLabel: '6:02 PM',
    spokenAloud: true,
  ),
  TranscriptLine(
    speaker: 'Truffles',
    text: 'We only have 8:30 available tonight.',
    fromUser: false,
    timeLabel: '6:03 PM',
  ),
];

final kDemoTasks = <AssistantTask>[
  AssistantTask(
    id: 't-truffles',
    title: 'Book a table at Truffles',
    target: 'Truffles, Indiranagar',
    phone: '+91 80435 13851',
    request: 'Call Truffles and book a table for 4 at 8 PM tonight.',
    status: AssistantTaskStatus.needsYou,
    accent: 5,
    whenLabel: 'Now',
    details: const [
      (label: 'Guests', value: '4 people'),
      (label: 'When', value: 'Today at 8:00 PM'),
      (label: 'Where', value: 'Truffles, Indiranagar'),
    ],
    transcript: _trufflesTranscript,
    choice: const AssistantChoice(
      question: "8:00 PM isn't available.",
      options: ['Accept 8:30 PM', 'Ask for 7:30 PM', 'Cancel the booking'],
    ),
  ),
  AssistantTask(
    id: 't-bank',
    title: 'Ask why the card was declined',
    target: 'HDFC customer care',
    phone: '1800 202 6161',
    request: 'Call my bank and wait on hold until a real person answers.',
    status: AssistantTaskStatus.onHold,
    accent: 3,
    whenLabel: 'Now',
    holdMinutes: 14,
    details: const [
      (label: 'Reason', value: 'Card declined on 19 Aug'),
      (label: 'If asked', value: 'Last four digits 4417'),
    ],
  ),
  AssistantTask(
    id: 't-dentist',
    title: 'Reschedule the dentist',
    target: 'Smile Dental, Koramangala',
    phone: '+91 80435 13851',
    request: 'Move my dentist appointment to Friday evening.',
    status: AssistantTaskStatus.scheduled,
    accent: 1,
    whenLabel: 'Tomorrow, 10:00 AM',
    details: const [
      (label: 'Prefer', value: 'Friday after 5 PM'),
      (label: 'Fallback', value: 'Any evening next week'),
    ],
  ),
  AssistantTask(
    id: 't-dad',
    title: 'Tell Dad you will be late',
    target: 'Dad',
    phone: '+91 80435 13851',
    request: "Call Dad and tell him I'll be home by 10.",
    status: AssistantTaskStatus.done,
    accent: 2,
    whenLabel: 'Today, 5:40 PM',
    result: const CallSummary(
      outcome:
          'Dad knows you will be home by 10. He said to eat before you leave.',
      facts: [(label: 'He asked', value: 'Have you eaten?')],
    ),
  ),
];
