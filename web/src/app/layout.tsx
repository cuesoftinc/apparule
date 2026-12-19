import { DatadogAppRouter } from "@datadog/browser-rum-nextjs";
import type { Metadata, Viewport } from "next";
import {
  IBM_Plex_Sans_Arabic,
  Plus_Jakarta_Sans,
  Space_Grotesk,
} from "next/font/google";
import localFont from "next/font/local";
import "./globals.css";
import { ThemeProvider, themeInitScript } from "@/design/ThemeProvider";
import { AuthProvider } from "@/auth/AuthContext";
import { I18nProvider } from "@/i18n/I18nProvider";
import { localeInitScript } from "@/i18n/config";
import SkipLink from "@/components/ui/SkipLink";
import { ToastProvider } from "@/components/dashboard/toast-context";
import {
  CUESOFT_URL,
  SITE_DESCRIPTION,
  SITE_NAME,
  SITE_TITLE,
  openGraph,
  twitter,
} from "@/data/seo";
import { structuredData } from "@/data/structured-data";
import { STORE_URLS } from "@/components/landing/StoreBadge";
import { isOpenSourceEdition } from "@/lib/edition";
import { siteUrl } from "@/lib/site";

// Design-system type (Figma file A): Plus Jakarta Sans for body and labels,
// Space Grotesk for names, titles, counts and prices; self-hosted via
// next/font and exposed as CSS variables for the token layer.
const jakarta = Plus_Jakarta_Sans({
  subsets: ["latin"],
  variable: "--font-jakarta",
});
const grotesk = Space_Grotesk({
  subsets: ["latin"],
  variable: "--font-grotesk",
});

// The naira sign (U+20A6) only: the brand face's own sign has two bars drawn
// by tool/naira_bars.py, and no other character is ever asked of this face.
const naira = localFont({
  src: [
    { path: "./fonts/PlusJakartaSans-Naira-400.woff2", weight: "400" },
    { path: "./fonts/PlusJakartaSans-Naira-500.woff2", weight: "500" },
    { path: "./fonts/PlusJakartaSans-Naira-600.woff2", weight: "600" },
    { path: "./fonts/PlusJakartaSans-Naira-700.woff2", weight: "700" },
  ],
  declarations: [{ prop: "unicode-range", value: "U+20A6" }],
  display: "swap",
  preload: false,
  // No generated Arial fallback: it has no unicode-range, so it would catch every
  // character and the faces after naira (Jakarta, Space Grotesk) would never load.
  adjustFontFallback: false,
  variable: "--font-naira",
});

// Arabic glyphs for the two faces above, which have none: IBM Plex Sans Arabic is a
// neutral grotesque that sits with Space Grotesk and Plus Jakarta Sans. Its
// @font-face carries only the arabic unicode-range and no preload link, so a page
// without Arabic text never downloads it.
const plexArabic = IBM_Plex_Sans_Arabic({
  subsets: ["arabic"],
  weight: ["400", "500", "600", "700"],
  display: "swap",
  preload: false,
  variable: "--font-plex-arabic",
});

const KEYWORDS = [
  SITE_NAME,
  "fashion social app",
  "made to measure",
  "body measurements",
  "3D body",
  "designers",
];

// The browser chrome takes the brand violet (the web manifest's theme_color, design.md §2 Violet #6D5BE8).
export const viewport: Viewport = { themeColor: "#6D5BE8" };

// A function, not a constant: the edition and origin are read when the page is built.
export function generateMetadata(): Metadata {
  return {
    // Absolute base for og/twitter images, canonicals and other metadata urls.
    metadataBase: new URL(siteUrl()),
    title: SITE_NAME,
    description: SITE_DESCRIPTION,
    applicationName: SITE_NAME,
    keywords: isOpenSourceEdition()
      ? [...KEYWORDS, "open source", "self-hosted"]
      : KEYWORDS,
    authors: [{ name: "Cuesoft", url: CUESOFT_URL }],
    creator: "Cuesoft",
    publisher: "Cuesoft",
    // Every route's canonical is its own path, resolved against metadataBase.
    alternates: { canonical: "./" },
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
    openGraph: openGraph("/", SITE_TITLE, SITE_DESCRIPTION),
    twitter: twitter(SITE_TITLE, SITE_DESCRIPTION),
    // Safari's Smart App Banner offers the iOS app on the commercial site once it is listed.
    ...(!isOpenSourceEdition() && STORE_URLS.appStore
      ? { itunes: { appId: STORE_URLS.appStore.split("/id").pop() as string } }
      : {}),
  };
}

export default function RootLayout({
  children,
}: Readonly<{
  children: React.ReactNode;
}>) {
  return (
    // suppressHydrationWarning: the pre-paint script may set data-theme
    // before React hydrates the <html> element.
    <html
      lang="en"
      className={`${naira.variable} ${jakarta.variable} ${grotesk.variable} ${plexArabic.variable} h-full antialiased`}
      suppressHydrationWarning
    >
      <head>
        {/* Apply the persisted manual theme override before first paint. */}
        <script dangerouslySetInnerHTML={{ __html: themeInitScript }} />
        {/* Apply the language and its direction before first paint. */}
        <script dangerouslySetInnerHTML={{ __html: localeInitScript }} />
      </head>
      <body className="min-h-full flex flex-col bg-bg text-text">
        <DatadogAppRouter />
        {structuredData().map((node) => (
          <script
            key={String(node["@type"])}
            type="application/ld+json"
            dangerouslySetInnerHTML={{ __html: JSON.stringify(node) }}
          />
        ))}
        {/* first focusable on every route; targets the
            route's single <main id="main">. */}
        <I18nProvider>
          <SkipLink />
          <ThemeProvider>
            <AuthProvider>
              {/* One toast host for every route: a toast survives a route change. */}
              <ToastProvider>{children}</ToastProvider>
            </AuthProvider>
          </ThemeProvider>
        </I18nProvider>
      </body>
    </html>
  );
}
