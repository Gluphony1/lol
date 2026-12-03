import type { Metadata } from "next";

export const metadata: Metadata = {
  title: "Privacy Policy | LUMA Music",
  description:
    "How LUMA Music handles Google account sign-in, YouTube likes import, listener libraries, and Studio payments.",
};

const sections = [
  {
    title: "1. Google Account & YouTube Data",
    paragraphs: [
      "When you connect a Google account, LUMA sends the access token to its server to verify your identity. We receive your Google identifier, name, email address, and profile photo if provided. LUMA never receives your Google password.",
      "If you choose to import your liked songs from YouTube Music, LUMA requests read-only permission and queries your liked videos directly from YouTube using video IDs and public metadata (title, channel, duration, artwork). It does not download or copy audio, and the YouTube token is not stored in your saved library.",
    ],
  },
  {
    title: "2. Your Library & Device Data",
    paragraphs: [
      "LUMA stores your selected listener profile, playback preferences, and library data in this browser. When you enable cloud sync, LUMA syncs favorites, playlists, listening history, profile name, and avatar to its server so you can restore your library across devices. Local audio files stay strictly inside your browser and are never uploaded.",
      "We also store a first-party device identifier cookie (for up to one year) and record the registration IP to associate device profiles and prevent abuse. Google session sync expires after at most 30 days and can be reconnected anytime from Settings.",
    ],
  },
  {
    title: "3. Shared Content",
    paragraphs: [
      "Connecting Google does not make your favorites or private playlists public. Public statistics are shown only if you enable them in your profile settings. Playlists you explicitly publish to Community playlists become visible to anyone who can access LUMA.",
    ],
  },
  {
    title: "4. Payments & LUMA Studio Licenses",
    paragraphs: [
      "If you purchase optional software features such as the LUMA Founder Pass or Studio console designs, the transaction is processed by an authorized third-party Merchant of Record (such as Lemon Squeezy or Polar). LUMA never receives or stores your card details; it only receives purchase confirmation and the associated email to activate your account benefits.",
    ],
  },
  {
    title: "5. Retention & Data Deletion",
    paragraphs: [
      "Synced library data remains on the LUMA server while your profile exists. You can delete a listener profile from the profile manager to remove its synced library. To request deletion of Google account linkage records, email cristhianortiz102@gmail.com. You can also revoke LUMA's read-only YouTube permission anytime from your Google Account permissions.",
    ],
  },
];

export default function PrivacyPage() {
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
              href="/terms"
            >
              Terms &amp; Refunds
            </a>
          </div>
          <p className="mt-8 text-xs font-medium uppercase tracking-[0.16em] text-zinc-500">
            LUMA Music
          </p>
          <h1 className="mt-2 text-3xl font-semibold tracking-tight sm:text-4xl">
            Privacy Policy
          </h1>
          <p className="mt-3 text-sm text-zinc-600 dark:text-zinc-400">
            Last updated: December 3, 2026
          </p>
        </header>

        <p className="mb-8 max-w-2xl text-sm leading-7 text-zinc-700 dark:text-zinc-300">
          This policy explains what information LUMA uses when you connect a
          Google account, import favorites, sync your listening profile, or
          unlock Studio features.
        </p>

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
            Questions or data deletion requests:{" "}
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
