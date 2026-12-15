import type { MetadataRoute } from "next";

// Web app manifest (SEO plumbing): installability identity served at
// /manifest.webmanifest, linked automatically from every route's <head>.
// Identity mirrors the home metadata (page.tsx); colors are the design.md §2
// Story brand ground and accent — Mist #EEF1F6 and Violet #6D5BE8
// (design.md §2; manifest colors can't bind CSS vars, so the hexes are
// quoted by value). Icons are the committed set: the multi-size
// favicon.ico plus the 180×180 apple-icon.png.
export default function manifest(): MetadataRoute.Manifest {
  return {
    name: "Apparule — Two photos. A perfect fit.",
    short_name: "Apparule",
    description:
      "Apparule turns two phone photos into a complete, private body-measurement profile. Follow designers, try a look on your own 3D body, and commission outfits sewn to your measurements.",
    start_url: "/",
    display: "standalone",
    background_color: "#EEF1F6",
    theme_color: "#6D5BE8",
    icons: [
      {
        src: "/favicon.ico",
        sizes: "16x16 32x32 48x48",
        type: "image/x-icon",
      },
      {
        src: "/apple-icon.png",
        sizes: "180x180",
        type: "image/png",
      },
    ],
  };
}
