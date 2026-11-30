import Link from 'next/link';
export default function Page() {
  return (
    <article className="document">
      <p className="eyebrow">YOU ARE IN CONTROL</p>
      <h1>Delete some data and keep your account</h1>
      <p>
        Call transcripts can be deleted without deleting your CallAssist India
        account. Open <strong>You → Privacy → Transcripts and data</strong>,
        then:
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
      <h2>What is deleted and what is kept</h2>
      <p>
        This removes full transcripts only. Your account, contacts, call
        history, requests and summaries remain until you delete your account.
        Expired transcripts are normally cleared by the server within a minute.
      </p>
      <p>
        To ask for other data to be deleted, email{' '}
        <a
          className="email"
          href="mailto:rehaancubes@gmail.com?subject=CallAssist%20India%20data%20deletion"
        >
          rehaancubes@gmail.com
        </a>{' '}
        with the phone number on your account. To remove everything, follow the{' '}
        <Link href="/delete-account">account deletion steps</Link>.
      </p>
    </article>
  );
}
