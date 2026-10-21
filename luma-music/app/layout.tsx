import type { Metadata, Viewport } from "next";
import "./globals.css";

export const metadata: Metadata = {
  applicationName: "Luma",
  title: "Luma — music at your pace",
  description: "Discover music, save favorites, and build playlists around what you love.",
  manifest: "/manifest.webmanifest",
  appleWebApp: {
    capable: true,
    statusBarStyle: "black-translucent",
    title: "Luma",
  },
  icons: {
    icon: "/favicon.svg",
    shortcut: "/favicon.svg",
  },
};

export const viewport: Viewport = {
  width: "device-width",
  initialScale: 1,
  viewportFit: "cover",
  interactiveWidget: "resizes-content",
  themeColor: "#000000",
};

export default function RootLayout({
  children,
}: Readonly<{
  children: React.ReactNode;
}>) {
  return (
    <html lang="en" className="dark">
      <head>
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
