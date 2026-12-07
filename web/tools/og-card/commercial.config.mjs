// The landing hero's eyebrow, headline and lead (src/components/landing/landing-content.ts HERO) and the Get the App action, for the commercial edition, on the Apparule product set: violet field, white wordmark, ink button, a look photo off the right edge.
const CARD = {
  output: "../../public/og-image.png",
  manifest: "commercial.manifest.json",
  set: "product",
  ground: "rings",
  tokens: {
    deep: "--apparule-brand",
    lift: "--brand-white",
    brand: "--apparule-ink",
  },
  lockup: "apparule-horizontal-white-trim.png",
  photo: {
    src: "../../public/landing/gele-portrait.w960.webp",
    position: "50% 18%",
  },
  eyebrow: "The Fashion Social App",
  headline: "Where Fashion Walks",
  sub: "Follow designers, like their looks and watch their runway walks, then try any look on your own 3D body before you order.",
  cta: "Get the App",
  destination: "apparule.com",
};

export default CARD;
