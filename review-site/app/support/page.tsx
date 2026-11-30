import Link from 'next/link';
export default function Page() {
  return (
    <article className="document">
      <p className="eyebrow">SUPPORT</p>
      <h1>How can we help?</h1>
      <p>
        For help with CallAssist India, email{' '}
        <a
          className="email"
          href="mailto:rehaancubes@gmail.com?subject=CallAssist%20India%20support"
        >
          rehaancubes@gmail.com
        </a>
        .
      </p>
      <p>
        Tell us your device model, app version, what you tried and what
        happened. Include the approximate time if a call failed. Please leave
        out private conversations, passwords and verification codes.
      </p>
      <h2>A call will not connect</h2>
      <p>
        Check your internet connection and microphone permission. Reopen the app
        and retry when connected. If the problem continues, contact support.
      </p>
      <h2>Incoming calls do not ring</h2>
      <p>
        Check notification permissions, Focus or Do Not Disturb settings, and
        whether your device allows incoming-call alerts. Reopen the app after
        changing permissions.
      </p>
      <h2>Subscriptions and purchases</h2>
      <p>
        Use Restore purchases in the app with the store account that made the
        purchase. Manage cancellation through{' '}
        <a href="https://apps.apple.com/account/subscriptions">Apple</a> or{' '}
        <a href="https://play.google.com/store/account/subscriptions">
          Google Play
        </a>
        .
      </p>
      <h2>Privacy and account deletion</h2>
      <p>
        Use You → Privacy in the app to export data and manage transcripts, or
        follow the{' '}
        <Link href="/delete-account">account deletion instructions</Link>.
      </p>
      <div className="notice">
        CallAssist India does not provide emergency calling. Use your phone’s
        native emergency calling facility for emergencies.
      </div>
    </article>
  );
}
