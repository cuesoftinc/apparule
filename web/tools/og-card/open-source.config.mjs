// The landing hero's headline and lead (src/components/landing/landing-content.ts HERO), the open-source note and the Self Host action (src/components/landing/open-source-content.ts), for the open-source edition, on the Apparule product set with the CueLABS attribution top right.
const CARD = {
  output: "../../public/og-image-open-source.png",
  manifest: "open-source.manifest.json",
  set: "product",
  ground: "rings",
  tokens: {
    deep: "--apparule-brand",
    lift: "--brand-white",
    brand: "--apparule-ink",
  },
  lockup: "apparule-horizontal-white-trim.png",
  publisher: "cuelabs-horizontal-white-trim.png",
  photo: {
    src: "../../public/landing/gele-portrait.w960.webp",
    position: "50% 18%",
  },
  eyebrow: "An open-source product by CueLABS™",
  headline: "Where Fashion Walks",
  sub: "Follow designers, like their looks and watch their runway walks, then try any look on your own 3D body before you order.",
  cta: "Self Host",
  destination: "apparule.cuesoft.io",
};

export default CARD;
