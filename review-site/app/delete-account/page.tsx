import Link from 'next/link';
export default function Page() {
  return (
    <article className="document">
      <p className="eyebrow">YOU ARE IN CONTROL</p>
      <h1>Delete your account</h1>
      <p>
        You can delete your CallAssist India account in the app or request
        deletion by email if you no longer have the app.
      </p>
      <h2>In the app</h2>
      <ol className="steps">
        <li>End any active calls.</li>
        <li>
          Open{' '}
          <strong>You → Privacy → Transcripts and data → Delete my account</strong>
          .
        </li>
        <li>Read the confirmation and verify your phone number.</li>
      </ol>
      <h2>Without the app</h2>
      <p>
        Email{' '}
        <a
          className="email"
          href="mailto:rehaancubes@gmail.com?subject=CallAssist%20India%20account%20deletion"
        >
          rehaancubes@gmail.com
        </a>{' '}
        with the subject <strong>CallAssist India account deletion</strong>.
        Include the phone number associated with your account. We will verify
        ownership before removing data. Never email an SMS verification code,
        password or payment details.
      </p>
      <div className="notice">
        <strong>Subscriptions are separate.</strong> Deleting an account does
        not stop store billing. Cancel your subscription in{' '}
        <a href="https://apps.apple.com/account/subscriptions">
          Apple subscription settings
        </a>{' '}
        or{' '}
        <a href="https://play.google.com/store/account/subscriptions">
          Google Play
        </a>
        .
      </div>
      <h2>What is removed</h2>
      <p>
        Your account, imported contacts, stored requests, results, transcripts,
        call history, device tokens and RevenueCat customer record. Scheduled assistant calls
        are cancelled. A deletion marker is retained for seven days to prevent
        data from being recreated by interrupted operations. Store transaction
        records and provider records follow their own retention rules.
      </p>
      <p>
        Offline devices may retain local data until they reconnect. Clear app
        storage or uninstall the app on those devices to remove its local copy.
        See the <Link href="/privacy">privacy policy</Link> for details about
        backups and support correspondence.
      </p>
      <h2 id="delete-data">Delete some data and keep your account</h2>
      <p>
        Call transcripts can be deleted without deleting your account. Open{' '}
        <strong>You → Privacy → Transcripts and data</strong>, then:
      </p>
      <ol className="steps">
        <li>
          Tap <strong>Delete all transcripts</strong> to permanently remove
          every saved transcript now, or
        </li>
        <li>
          Under <strong>Delete transcripts automatically</strong>, choose{' '}
          <strong>Right after the call</strong>,{' '}
          <strong>After 24 hours</strong> or <strong>After 7 days</strong> so
          future transcripts are removed for you.
        </li>
      </ol>
      <p>
        This removes full transcripts only. Your account, contacts, call
        history, requests and summaries remain until you delete your account.
        Expired transcripts are normally cleared by the server within a minute.
        To ask for other data to be deleted, email{' '}
        <a
          className="email"
          href="mailto:rehaancubes@gmail.com?subject=CallAssist%20India%20data%20deletion"
        >
          rehaancubes@gmail.com
        </a>{' '}
        with the phone number on your account.
      </p>
    </article>
  );
}
