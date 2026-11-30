import Link from 'next/link';
import {
  ArrowDown,
  ArrowUpRight,
  Check,
  MessageCircle,
  Phone,
  ShieldCheck,
} from 'lucide-react';
import Cove from './cove';

export default function Page() {
  return (
    <>
      <section className="hero" aria-labelledby="hero-title">
        <div className="hero-copy">
          <p className="eyebrow">
            <span className="status-dot" /> ACCESS TO A CALL. ACCESS TO EVERYDAY
            LIFE.
          </p>
          <h1 id="hero-title">
            You belong
            <br />
            in the
            <br />
            <em>conversation.</em>
          </h1>
          <p className="lead">
            Making a phone call should be within everyone’s reach. We’re
            building free accessible calling for people who are deaf, hard of
            hearing, or non-speaking.
          </p>
          <div className="hero-actions">
            <Link className="button primary" href="#ways">
              See how accessible calling works{' '}
              <ArrowDown size={18} aria-hidden="true" />
            </Link>
            <span className="launch-note">
              Free accessible calling · Coming soon to iOS & Android
            </span>
          </div>
        </div>
        <div
          className="hero-scene"
          aria-label="Example of reading a caller’s words and typing a reply"
        >
          <span className="scene-label">READ THEIR WORDS. REPLY IN YOURS.</span>
          <div className="speech speech-request">
            <span className="bubble-label">THEIR WORDS, CAPTIONED</span>“Your
            table is booked
            <br />
            for seven.”
          </div>
          <Cove className="hero-cove" state="listening" decorative={false} />
          <div className="speech speech-reply">
            <span className="bubble-label">
              <span className="status-dot" /> YOUR TYPED REPLY, SPOKEN ALOUD
            </span>
            “Thank you. Could we
            <br />
            have a quiet table?”
          </div>
          <span className="example-label">Illustrative accessible call</span>
        </div>
      </section>

      <div className="principles" aria-label="Our approach">
        <span>
          <MessageCircle size={18} aria-hidden="true" /> Read the conversation.
          Type your reply.
        </span>
        <span>
          <Phone size={18} aria-hidden="true" /> Free accessible outgoing calls
        </span>
        <span>
          <ShieldCheck size={18} aria-hidden="true" /> Your words. Your
          decisions.
        </span>
      </div>

      <section id="ways" className="section ways">
        <div className="section-heading">
          <p className="eyebrow">BUILT AROUND HOW YOU COMMUNICATE</p>
          <h2>
            A phone call.
            <br />
            <em>On your terms.</em>
          </h2>
          <p>
            You shouldn’t have to rely on someone else to make a call.
            <br />
            Cove helps you take part in the conversation yourself.
          </p>
        </div>
        <div className="access-steps">
          <article>
            <span className="step-number">01</span>
            <h3>Make the call.</h3>
            <p>
              Call a shop, a service, or someone you know. Start an outgoing
              call from the app.
            </p>
          </article>
          <article>
            <span className="step-number">02</span>
            <h3>Read what they say.</h3>
            <p>
              Live captions bring the other person’s words onto your screen, so
              you can follow along.
            </p>
          </article>
          <article>
            <span className="step-number">03</span>
            <h3>Reply your way.</h3>
            <p>
              Type what you want to say and have it spoken aloud. The words and
              decisions are yours.
            </p>
          </article>
        </div>
        <p className="access-note">
          Accessible calling is free and outgoing only. Calls use a shared
          public number, with a separate private calling session for each
          person.
        </p>
      </section>

      <section className="section everyday">
        <div>
          <p className="eyebrow">THE EVERYDAY THINGS MATTER</p>
          <h2>
            A booking.
            <br />A quick question.
            <br />
            <em>A little independence.</em>
          </h2>
          <p className="section-copy">
            Checking an order. Moving an appointment. Making plans with someone
            you care about. These conversations should be yours to have, however
            you hear or speak.
          </p>
        </div>
        <div className="request-list">
          <div>
            <span>01</span>
            <p>“Is my order ready to collect?”</p>
            <small>Get the answer yourself</small>
          </div>
          <div>
            <span>02</span>
            <p>“Could I move my appointment to Friday?”</p>
            <small>Make a change to your day</small>
          </div>
          <div>
            <span>03</span>
            <p>“I’ll be there at six. See you soon.”</p>
            <small>Stay part of the plan</small>
          </div>
        </div>
      </section>

      <section className="funding-section" aria-labelledby="funding-title">
        <div className="funding-story">
          <p className="eyebrow">USEFUL FOR YOU. MORE ACCESS FOR EVERYONE.</p>
          <h2 id="funding-title">
            Your assistant.
            <br />
            <em>A shared purpose.</em>
          </h2>
          <p>
            Our paid calling assistant helps keep accessible calling free for
            everyone who needs it.
          </p>
          <p>
            When you subscribe to have everyday calls handled for you, you also
            support a service built to make calling more accessible.
          </p>
          <p className="funding-note">
            <Check size={19} aria-hidden="true" /> Accessibility users don’t
            need an assistant subscription.
          </p>
        </div>
        <article className="path-card assistant">
          <div className="card-heading">
            <span className="tag">THE PAID CALLING ASSISTANT</span>
          </div>
          <Cove state="done" className="path-cove" />
          <h3>
            A little less
            <br />
            on your to-do list.
          </h3>
          <p>
            Ask Cove to pass on a message, check a detail, or help with a
            booking. Your AI assistant adapts the conversation to what you need.
          </p>
          <ul className="check-list">
            <li>
              <Check aria-hidden="true" /> Explain the task in your own words
            </li>
            <li>
              <Check aria-hidden="true" /> Review the outcome and next steps in
              the app
            </li>
            <li>
              <Check aria-hidden="true" /> Get a dedicated number after verified
              payment
            </li>
          </ul>
          <p className="card-note">
            A paid service that helps fund free accessible calling. Dedicated
            numbers depend on availability.
          </p>
          <Link href="#availability" className="text-link">
            Ask about the assistant{' '}
            <ArrowUpRight size={18} aria-hidden="true" />
          </Link>
        </article>
      </section>

      <section className="privacy-band">
        <Cove className="privacy-cove" />
        <div>
          <p className="eyebrow">ACCESS ALSO MEANS HAVING A CHOICE</p>
          <h2>
            Your conversation.
            <br />
            Your control.
          </h2>
          <p>
            Choose how long to keep saved assistant transcripts, export your
            information, or request account deletion. Clear choices are part of
            making a service accessible.
          </p>
          <Link className="text-link" href="/privacy">
            Read our privacy policy{' '}
            <ArrowUpRight size={18} aria-hidden="true" />
          </Link>
        </div>
      </section>

      <section id="availability" className="section availability">
        <p className="eyebrow">LET’S OPEN UP THE CONVERSATION</p>
        <Cove state="done" />
        <h2>
          A world where more people
          <br />
          can make the call.
        </h2>
        <p>
          We’re preparing CallAssist India for launch. If you’re deaf, hard of
          hearing, non-speaking, or supporting someone who is, we’d love to hear
          what would make calling work better for you.
        </p>
        <a
          className="button primary"
          href="mailto:rehaancubes@gmail.com?subject=Accessible%20calling%20with%20CallAssist%20India"
        >
          Get in touch <ArrowUpRight size={18} aria-hidden="true" />
        </a>
        <p className="fine-print">
          Coming soon. Not available in app stores yet. No emergency calling.
        </p>
      </section>
    </>
  );
}
