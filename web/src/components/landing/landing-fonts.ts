// Landing type (Figma styles): Space Grotesk 500 and 700 for headings, names
// and prices; Plus Jakarta Sans 400, 600 and 700 for body, labels and buttons.
// Bound to --font-ln-display-face and --font-ln-body-face on the .landing
// wrapper; globals.css maps them to the font-ln-display and font-ln-body
// utilities.
import {
  JetBrains_Mono,
  Plus_Jakarta_Sans,
  Space_Grotesk,
} from "next/font/google";

export const landingDisplay = Space_Grotesk({
  subsets: ["latin"],
  weight: ["500", "700"],
  display: "swap",
  variable: "--font-ln-display-face",
});

export const landingBody = Plus_Jakarta_Sans({
  subsets: ["latin"],
  weight: ["400", "600", "700"],
  display: "swap",
  variable: "--font-ln-body-face",
});

// Code (Figma text style): JetBrains Mono 400, 13/20, for the install commands.
export const landingMono = JetBrains_Mono({
  subsets: ["latin"],
  weight: ["400"],
  display: "swap",
  variable: "--font-ln-mono-face",
});
