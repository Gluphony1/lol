import { ArrowLeft } from "lucide-react";
import Link from "next/link";

type LegalSection = {
  id: string;
  title: string;
  paragraphs: string[];
};

type LegalDocumentProps = {
  title: string;
  updated: string;
  updatedDate: string;
  summary?: string;
  related: { href: string; label: string };
  sections: LegalSection[];
  contactLabel: string;
};

const supportEmail = "cristhianortiz102@gmail.com";

export function LegalDocument({ title, updated, updatedDate, summary, related, sections, contactLabel }: LegalDocumentProps) {
  return (
    <main className="luma-legal-page">
      <div className="legal-document">
        <nav className="legal-document-links" aria-label="Legal pages">
          <Link href="/?view=browse"><ArrowLeft size={16} aria-hidden="true" /> Back to LUMA</Link>
          <Link href={related.href}>{related.label}</Link>
        </nav>
        <header className="legal-document-heading">
          <h1>{title}</h1>
          <p>Last updated: <time dateTime={updatedDate}>{updated}</time></p>
          {summary && <p className="legal-document-summary">{summary}</p>}
        </header>

        <div className="legal-document-content">
          <nav className="legal-document-index" aria-label="On this page">
            <p>On this page</p>
            <ul>
              {sections.map(({ id, title }) => <li key={id}><a href={`#${id}`}>{title}</a></li>)}
            </ul>
          </nav>
          <article className="legal-document-text" aria-label={title}>
            {sections.map(({ id, title, paragraphs }) => (
              <section key={id} aria-labelledby={id}>
                <h2 id={id}>{title}</h2>
                {paragraphs.map((paragraph) => <p key={paragraph}>{paragraph}</p>)}
              </section>
            ))}
            <footer>{contactLabel} <a href={`mailto:${supportEmail}`}>{supportEmail}</a>.</footer>
          </article>
        </div>
      </div>
    </main>
  );
}
