import type { Metadata } from "next";
import { Plus_Jakarta_Sans, Space_Grotesk } from "next/font/google";
import "./globals.css";
import { ThemeProvider, themeInitScript } from "@/design/ThemeProvider";
import { AuthProvider } from "@/auth/AuthContext";
import SkipLink from "@/components/ui/SkipLink";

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

export const metadata: Metadata = {
  // Absolute base for og/twitter images, canonicals and other metadata
  // URLs (SEO plumbing).
  metadataBase: new URL("https://apparule.cuesoft.io"),
  title: "Apparule",
  description:
    "Precision measurement meets social fashion — capture your measurements, discover designers, commission outfits.",
  // Every route's canonical is its own path, resolved against metadataBase.
  alternates: { canonical: "./" },
};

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
      className={`${jakarta.variable} ${grotesk.variable} h-full antialiased`}
      suppressHydrationWarning
    >
      <head>
        {/* Apply the persisted manual theme override before first paint. */}
        <script dangerouslySetInnerHTML={{ __html: themeInitScript }} />
      </head>
      <body className="min-h-full flex flex-col bg-bg text-text">
        {/* first focusable on every route; targets the
            route's single <main id="main">. */}
        <SkipLink />
        <ThemeProvider>
          <AuthProvider>{children}</AuthProvider>
        </ThemeProvider>
      </body>
    </html>
  );
}
