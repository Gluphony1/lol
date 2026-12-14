import type { Metadata } from "next";
import { LegalDocument } from "@/components/luma/legal-document";

export const metadata: Metadata = {
  title: "Privacy Policy | LUMA Music",
  description:
    "How LUMA Music handles Google account sign-in, YouTube likes import, listener libraries, and optional purchases.",
};

const sections = [
  {
    id: "google-and-youtube",
    title: "1. Google Account & YouTube Data",
    paragraphs: [
      "When you connect a Google account, LUMA sends the access token to its server to verify your identity. We receive your Google identifier, name, email address, and profile photo if provided. LUMA never receives your Google password.",
      "If you choose to import your liked songs from YouTube Music, LUMA requests read-only permission and queries your liked videos directly from YouTube using video IDs and public metadata (title, channel, duration, artwork). It does not download or copy audio, and the YouTube token is not stored in your saved library.",
    ],
  },
  {
    id: "library-and-device",
    title: "2. Your Library & Device Data",
    paragraphs: [
      "LUMA stores your selected listener profile, playback preferences, and library data in this browser. When you enable cloud sync, LUMA syncs favorites, playlists, listening history, profile name, and avatar to its server so you can restore your library across devices. Local audio files stay strictly inside your browser and are never uploaded.",
      "We also store a first-party device identifier cookie (for up to one year). When available, the registration IP helps associate device profiles and prevent abuse. Google session sync expires after at most 30 days and can be reconnected anytime from Settings.",
      "While a LUMA browser tab is open, it sends an activity signal approximately once per minute, including in the background when the browser permits it. Maintainers can see verified listener profile names or connected Google account names and the number of unidentified browser sessions active in the last 5 minutes. This temporary presence information is kept in server memory and expires after inactivity or a server restart; it does not record listening history or IP addresses.",
    ],
  },
  {
    id: "shared-content",
    title: "3. Shared Content",
    paragraphs: [
      "Connecting Google does not make your favorites or private playlists public. Public statistics are shown only if you enable them in your profile settings. Playlists you explicitly publish to Community playlists become visible to anyone who can access LUMA.",
    ],
  },
  {
    id: "payments",
    title: "4. Payments & LUMA Studio Licenses",
    paragraphs: [
      "If a paid LUMA feature is available, the checkout identifies the external payment provider before you continue. Payment details entered in that checkout are handled under the provider's privacy terms. LUMA does not ask you to enter a full payment card number on the LUMA website.",
      "To associate a purchase with your listener account or manage access to a paid feature, LUMA may receive limited transaction and account information, such as a purchase confirmation and the email linked to the account. The checkout will identify the provider and explain any additional information it requests.",
    ],
  },
  {
    id: "data-deletion",
    title: "5. Retention & Data Deletion",
    paragraphs: [
      "Synced library data remains on the LUMA server while your profile exists. You can delete a listener profile from the profile manager to remove its synced library. To request deletion of Google account linkage records, email cristhianortiz102@gmail.com. You can also revoke LUMA's read-only YouTube permission anytime from your Google Account permissions.",
    ],
  },
];

export default function PrivacyPage() {
  return (
    <LegalDocument
      title="Privacy Policy"
      updated="December 4, 2026"
      updatedDate="2026-12-04"
      summary="This policy explains what information LUMA uses when you connect a Google account, import favorites, sync your listening profile, or unlock Studio features."
      related={{ href: "/terms", label: "Terms & Refunds" }}
      sections={sections}
      contactLabel="Questions or data deletion requests:"
    />
  );
}
