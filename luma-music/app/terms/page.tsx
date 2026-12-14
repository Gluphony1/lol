import type { Metadata } from "next";
import { LegalDocument } from "@/components/luma/legal-document";

export const metadata: Metadata = {
  title: "Terms of Service & Refunds | LUMA Music",
  description:
    "Terms of service for LUMA Music, optional Studio features, and refunds.",
};

const sections = [
  {
    id: "service-overview",
    title: "1. Service Overview",
    paragraphs: [
      "LUMA Music ('LUMA') is a web and mobile audio interface for playback, personal library organization, synced lyrics, and visual studio customization. Core playback, personal playlists, and local device audio playback are free.",
      "By accessing or using LUMA, you agree to these Terms of Service and our Privacy Policy (/privacy). If you do not agree, please discontinue use of the service.",
    ],
  },
  {
    id: "accounts-and-sync",
    title: "2. Accounts, Profiles & Google Sync",
    paragraphs: [
      "You may use LUMA with a local browser profile or optionally connect a Google account to back up and restore your playlists, favorites, listening history, and perks across devices.",
      "You are responsible for keeping your account secure and for content you choose to publish in Community playlists.",
    ],
  },
  {
    id: "founder-pass",
    title: "3. LUMA Founder Pass, Studio Features & Payments",
    paragraphs: [
      "LUMA may offer optional paid features or visual customizations, such as the Founder Pass. The offer and checkout will describe what is included and show the applicable price and payment terms before you confirm a purchase.",
      "A LUMA purchase covers only the software feature or customization described in that offer. It does not transfer ownership or rights to music recordings or other material provided by third parties.",
      "If checkout is available, payment is handled by the external provider identified there. LUMA does not ask you to enter a full payment card number on the LUMA website. The provider's checkout and terms explain how it handles the transaction.",
    ],
  },
  {
    id: "refunds",
    title: "4. 14-Day Refund Policy",
    paragraphs: [
      "If you purchase the LUMA Founder Pass or any Studio design pack and are not satisfied—or encounter a technical issue we cannot resolve—you may request a full refund within 14 calendar days of purchase.",
      "To request a refund, email cristhianortiz102@gmail.com with the email address used at checkout. Once refunded, the associated Studio perks will be deactivated on your account.",
    ],
  },
  {
    id: "intellectual-property",
    title: "5. Intellectual Property",
    paragraphs: [
      "LUMA's interface design, custom source code, logo, and visual components belong to its creator. Artwork, metadata, and external media streams belong to their respective rights holders.",
      "Local audio files opened in Local Files stay exclusively in your browser. Rights holders may report any user-published community playlist by emailing cristhianortiz102@gmail.com.",
    ],
  },
  {
    id: "acceptable-use",
    title: "6. Availability & Acceptable Use",
    paragraphs: [
      "Automated scraping, abusing API rate limits, attempting unauthorized access to other listener accounts, or publishing unlawful content in public profiles is prohibited.",
      "LUMA is provided 'as is' and may undergo brief maintenance windows for updates.",
    ],
  },
];

export default function TermsPage() {
  return (
    <LegalDocument
      title="Terms of Service & Refunds"
      updated="December 4, 2026"
      updatedDate="2026-12-04"
      related={{ href: "/privacy", label: "Privacy Policy" }}
      sections={sections}
      contactLabel="Support, billing, and refunds:"
    />
  );
}
