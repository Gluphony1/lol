import type { Metadata } from "next";

export const metadata: Metadata = {
  title: "Terms of Service & Refunds | LUMA Music",
  description:
    "Terms of service for LUMA Music, LUMA Studio / Founder Pass software license, and 14-day refund policy.",
};

const sections = [
  {
    title: "1. Service Overview",
    paragraphs: [
      "LUMA Music ('LUMA') is a web and mobile audio interface for playback, personal library organization, synced lyrics, and visual studio customization. Core playback, personal playlists, and local device audio playback are free.",
      "By accessing or using LUMA, you agree to these Terms of Service and our Privacy Policy (/privacy). If you do not agree, please discontinue use of the service.",
    ],
  },
  {
    title: "2. Accounts, Profiles & Google Sync",
    paragraphs: [
      "You may use LUMA with a local browser profile or optionally connect a Google account to back up and restore your playlists, favorites, listening history, and perks across devices.",
      "You are responsible for keeping your account secure and for content you choose to publish in Community playlists.",
    ],
  },
  {
    title: "3. LUMA Founder Pass, Studio Features & Payments",
    paragraphs: [
      "LUMA offers optional software upgrades and interface customization packages ('LUMA Founder Pass' and 'LUMA Studio Skins'), including additional console themes, advanced visualizer modes, priority cloud sync, and supporter badges.",
      "Important: No payment on LUMA is for the sale, commercial download, or licensing of third-party music recordings. Payments strictly cover LUMA software features, visual customization, and sync infrastructure.",
      "Payments are processed securely by an authorized third-party Merchant of Record (such as Lemon Squeezy or Polar). LUMA never collects or stores full payment card numbers.",
    ],
  },
  {
    title: "4. 14-Day Refund Policy",
    paragraphs: [
      "If you purchase the LUMA Founder Pass or any Studio design pack and are not satisfied—or encounter a technical issue we cannot resolve—you may request a full refund within 14 calendar days of purchase.",
      "To request a refund, email cristhianortiz102@gmail.com with the email address used at checkout. Once refunded, the associated Studio perks will be deactivated on your account.",
    ],
  },
  {
    title: "5. Intellectual Property",
    paragraphs: [
      "LUMA's interface design, custom source code, logo, and visual components belong to its creator. Artwork, metadata, and external media streams belong to their respective rights holders.",
      "Local audio files opened in Local Files stay exclusively in your browser. Rights holders may report any user-published community playlist by emailing cristhianortiz102@gmail.com.",
    ],
  },
  {
    title: "6. Availability & Acceptable Use",
    paragraphs: [
      "Automated scraping, abusing API rate limits, attempting unauthorized access to other listener accounts, or publishing unlawful content in public profiles is prohibited.",
      "LUMA is provided 'as is' and may undergo brief maintenance windows for updates.",
    ],
  },
];

export default function TermsPage() {
  return (
    <main className="min-h-screen bg-zinc-50 px-5 py-10 text-zinc-900 dark:bg-zinc-950 dark:text-zinc-100 sm:px-8 sm:py-14">
      <article className="mx-auto max-w-3xl">
        <header className="mb-8 border-b border-zinc-200 pb-6 dark:border-zinc-800">
          <div className="flex flex-wrap items-center gap-2.5">
            <a
              className="inline-flex items-center gap-2 rounded-md border border-zinc-300 bg-white px-3 py-1.5 text-sm font-medium text-zinc-900 transition-colors hover:bg-zinc-100 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 dark:border-zinc-800 dark:bg-zinc-900 dark:text-zinc-100 dark:hover:bg-zinc-800"
              href="/?view=browse"
            >
              ← Back to LUMA
            </a>
            <a
              className="inline-flex items-center gap-2 rounded-md border border-zinc-300 bg-white px-3 py-1.5 text-sm font-medium text-zinc-600 transition-colors hover:bg-zinc-100 hover:text-zinc-900 dark:border-zinc-800 dark:bg-zinc-900 dark:text-zinc-300 dark:hover:bg-zinc-800"
              href="/privacy"
            >
              Privacy Policy
            </a>
          </div>
          <p className="mt-8 text-xs font-medium uppercase tracking-[0.16em] text-zinc-500">
            LUMA Music
          </p>
          <h1 className="mt-2 text-3xl font-semibold tracking-tight sm:text-4xl">
            Terms of Service &amp; Refunds
          </h1>
          <p className="mt-3 text-sm text-zinc-600 dark:text-zinc-400">
            Last updated: December 3, 2026
          </p>
        </header>

        <div className="grid gap-7">
          {sections.map((section) => (
            <section
              className="border-b border-zinc-200 pb-6 last:border-b-0 dark:border-zinc-800"
              key={section.title}
            >
              <h2 className="text-lg font-semibold tracking-tight">
                {section.title}
              </h2>
              <div className="mt-3 grid gap-3 text-sm leading-7 text-zinc-700 dark:text-zinc-300">
                {section.paragraphs.map((paragraph) => (
                  <p key={paragraph}>{paragraph}</p>
                ))}
              </div>
            </section>
          ))}
        </div>

        <footer className="mt-4 border-t border-zinc-200 pt-5 text-sm text-zinc-600 dark:border-zinc-800 dark:text-zinc-400">
          <p>
            Support, billing, and refunds:{" "}
            <a
              className="underline underline-offset-4 focus-visible:outline focus-visible:outline-2"
              href="mailto:cristhianortiz102@gmail.com"
            >
              cristhianortiz102@gmail.com
            </a>
            .
          </p>
        </footer>
      </article>
    </main>
  );
}
