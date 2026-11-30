import Link from 'next/link';
import type { Metadata } from 'next';
import Cove from './cove';
import './globals.css';
export const metadata: Metadata = {
  title: 'CallAssist India — Accessible calls. Everyday independence.',
  description:
    'Free accessible outgoing calling for people who are deaf, hard of hearing, or non-speaking. Live captions and typed replies, supported by our paid calling assistant.',
  icons: { icon: '/cove-idle.png', apple: '/cove-idle.png' },
  robots: { index: false, follow: false },
};
export default function RootLayout({
  children,
}: {
  children: React.ReactNode;
}) {
  return (
    <html lang="en">
      <body>
        <a className="skip-link" href="#main">
          Skip to content
        </a>
        <header className="site-header">
          <div className="wrap topbar">
            <Link className="brand" href="/" aria-label="CallAssist India home">
              <Cove />
              <span>
                CallAssist<small>INDIA</small>
              </span>
            </Link>
            <nav aria-label="Main navigation">
              <Link href="/#ways">How it helps</Link>
              <Link href="/support">Support</Link>
              <Link className="nav-contact" href="/#availability">
                Meet CallAssist <span aria-hidden="true">↗</span>
              </Link>
            </nav>
          </div>
        </header>
        <main id="main" className="wrap">
          {children}
        </main>
        <footer className="wrap footer">
          <div className="footer-top">
            <div>
              <Link className="brand" href="/">
                <Cove state="done" />
                <span>
                  CallAssist<small>INDIA</small>
                </span>
              </Link>
              <p>More people. More ways to make the call.</p>
            </div>
            <nav aria-label="Support and legal">
              <Link href="/support">Support</Link>
              <Link href="/privacy">Privacy</Link>
              <Link href="/terms">Terms</Link>
              <Link href="/delete-account">Delete account</Link>
            </nav>
          </div>
          <div className="footer-bottom">
            <span>In development · Preview for review</span>
            <a href="mailto:rehaancubes@gmail.com">rehaancubes@gmail.com</a>
          </div>
        </footer>
      </body>
    </html>
  );
}
