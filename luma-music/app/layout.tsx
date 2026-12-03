import type { Metadata, Viewport } from "next";
import { Bricolage_Grotesque, IBM_Plex_Mono, Plus_Jakarta_Sans } from "next/font/google";
import { profileColors } from "@/features/music/data/seed-tracks";
import { LISTENER_ID_KEY, LISTENER_PROFILES_KEY, LISTENER_SESSION_KEY } from "@/features/music/lib/listener-identity";
import "./globals.css";
import "./luma-export.css";
import "./luma-interactions.css";

const displayFont = Bricolage_Grotesque({ variable: "--font-bricolage", subsets: ["latin"], weight: ["500", "600", "700", "800"] });
const uiFont = Plus_Jakarta_Sans({ variable: "--font-plus-jakarta", subsets: ["latin"], weight: ["400", "500", "600", "700"] });
const monoFont = IBM_Plex_Mono({ variable: "--font-ibm-plex", subsets: ["latin"], weight: ["400", "500"] });

const restoreAppearance = `(function () {
  try {
    var root = document.documentElement;
    var theme = localStorage.getItem("luma-theme-mode");
    var applyTheme = function (value) {
      root.classList.toggle("dark", value === "dark");
      root.classList.toggle("dark-mode", value === "dark");
      root.classList.toggle("light-mode", value === "light");
      root.style.colorScheme = value;
    };
    if (theme === "light" || theme === "dark") applyTheme(theme);
    var id = localStorage.getItem(${JSON.stringify(LISTENER_ID_KEY)});
    if (!id || sessionStorage.getItem(${JSON.stringify(LISTENER_SESSION_KEY)}) !== id) return;
    var saved = null;
    try { saved = JSON.parse(localStorage.getItem("luma-profile:" + id) || "null"); } catch (_) {}
    if (theme !== "light" && theme !== "dark" && saved && typeof saved.darkMode === "boolean") {
      theme = saved.darkMode ? "dark" : "light";
      applyTheme(theme);
    }
    var profiles = JSON.parse(localStorage.getItem(${JSON.stringify(LISTENER_PROFILES_KEY)}) || "[]");
    var listener = Array.isArray(profiles) && profiles.find(function (profile) { return profile && profile.id === id; });
    var palette = ${JSON.stringify(profileColors)};
    var accent = saved && palette.indexOf(saved.profileAccent) >= 0 ? saved.profileAccent : listener && listener.profileAccent;
    if (palette.indexOf(accent) >= 0) root.style.setProperty("--luma-startup-accent", accent);
    if (localStorage.getItem("luma:sync-brand-accent") === "1" && palette.indexOf(accent) >= 0 && /^#[0-9a-f]{6}$/i.test(accent)) {
      var hex = accent.slice(1);
      var channels = [0, 2, 4].map(function (start) { return parseInt(hex.slice(start, start + 2), 16) / 255; });
      var linear = channels.map(function (channel) { return channel <= 0.04045 ? channel / 12.92 : Math.pow((channel + 0.055) / 1.055, 2.4); });
      var luminance = linear[0] * 0.2126 + linear[1] * 0.7152 + linear[2] * 0.0722;
      root.style.setProperty("--luma-lime", accent);
      root.style.setProperty("--luma-lime-ink", luminance >= 0.36 ? "#08090a" : "#ffffff");
      root.style.setProperty("--luma-lime-glow", "color-mix(in srgb, " + accent + " 34%, transparent)");
    }
  } catch (_) {}
}());`;

const siteOrigin = (
  process.env.NEXT_PUBLIC_SITE_URL || "https://luma.tail7625a9.ts.net"
).replace(/\/+$/, "");

const webAppJsonLd = {
  "@context": "https://schema.org",
  "@type": "WebApplication",
  name: "LUMA — Music at Your Pace",
  alternateName: "Luma Music",
  url: `${siteOrigin}/`,
  applicationCategory: "MultimediaApplication",
  operatingSystem: "Web, iOS, Android",
  inLanguage: ["en", "es"],
  description:
    "Discover music, build curated playlists, follow synced lyrics, and customize your studio audio console on LUMA.",
  offers: {
    "@type": "Offer",
    price: "0",
    priceCurrency: "USD",
  },
};

export const metadata: Metadata = {
  metadataBase: new URL(siteOrigin),
  applicationName: "LUMA",
  title: "LUMA — Music at Your Pace",
  description:
    "Discover music, save favorites, follow synced lyrics, and build playlists around what you love on LUMA.",
  manifest: "/manifest.webmanifest",
  alternates: {
    canonical: "/",
  },
  robots: {
    index: true,
    follow: true,
    googleBot: {
      index: true,
      follow: true,
      "max-image-preview": "large",
      "max-snippet": -1,
    },
  },
  appleWebApp: {
    capable: true,
    statusBarStyle: "black-translucent",
    title: "LUMA",
  },
  icons: {
    icon: [
      { url: "/favicon.svg", type: "image/svg+xml" },
      { url: "/icon-192.png", sizes: "192x192", type: "image/png" },
    ],
    shortcut: "/favicon.svg",
    apple: [
      { url: "/icon-192.png", sizes: "192x192", type: "image/png" },
    ],
  },
  openGraph: {
    title: "LUMA — Music at Your Pace",
    description:
      "Discover music, save favorites, follow synced lyrics, and build playlists around what you love on LUMA.",
    url: `${siteOrigin}/`,
    type: "website",
    siteName: "LUMA Music",
    images: [{ url: "/icon-512.png", width: 512, height: 512, alt: "LUMA Music" }],
  },
  twitter: {
    card: "summary_large_image",
    title: "LUMA — Music at Your Pace",
    description:
      "Discover music, save favorites, follow synced lyrics, and build playlists around what you love on LUMA.",
    images: ["/icon-512.png"],
  },
};

export const viewport: Viewport = {
  width: "device-width",
  initialScale: 1,
  viewportFit: "cover",
  interactiveWidget: "resizes-content",
  themeColor: "#09090b",
};

export default function RootLayout({
  children,
}: Readonly<{
  children: React.ReactNode;
}>) {
  return (
    <html lang="en" suppressHydrationWarning className={`dark ${displayFont.variable} ${uiFont.variable} ${monoFont.variable}`}>
      <head>
        <script dangerouslySetInnerHTML={{ __html: restoreAppearance }} />
        <script
          type="application/ld+json"
          dangerouslySetInnerHTML={{ __html: JSON.stringify(webAppJsonLd) }}
        />
        <script
          dangerouslySetInnerHTML={{
            __html: `(function () {
              function isExtensionSource(value) {
                var stack = value && typeof value.stack === "string" ? value.stack : "";
                return stack.indexOf("chrome-extension://") !== -1;
              }
              window.addEventListener("unhandledrejection", function (event) {
                if (!isExtensionSource(event.reason)) return;
                event.preventDefault();
                event.stopImmediatePropagation();
              }, true);
              window.addEventListener("error", function (event) {
                if (typeof event.filename !== "string" || event.filename.indexOf("chrome-extension://") === -1) return;
                event.preventDefault();
                event.stopImmediatePropagation();
              }, true);
            }());`,
          }}
        />
      </head>
      <body className="antialiased">{children}</body>
    </html>
  );
}
