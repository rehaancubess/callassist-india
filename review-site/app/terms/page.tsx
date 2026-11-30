import content from '../legal-content.json';
export default function Page() {
  return (
    <article className="document">
      <p className="eyebrow">YOUR ACCOUNT</p>
      <h1>Terms of use</h1>
      <div className="document-text">{content.terms}</div>
    </article>
  );
}
