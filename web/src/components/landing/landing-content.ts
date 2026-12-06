// Copy and sample content of apparule.com, from Figma file A, page Landing ·
// apparule.com (frames Landing · Desktop and Phone, Light and Dark; Reduced
// Motion). Sample designers, looks and prices are rulings D1 and D15; prices
// show the currency symbol (C60). Fixed content: the landing makes no network
// call.
import type { LandingPicture } from "./landing-pictures";
import type { SceneId } from "./scenes/scene-math";

export const NAV_LINKS = [
  { label: "How It Works", href: "#how-it-works" },
  { label: "Scenes", href: "#scenes" },
  { label: "For Designers", href: "#designers" },
  { label: "Trust", href: "#trust" },
] as const;

export const HERO = {
  eyebrow: "The Fashion Social App",
  headline: "Where Nigerian Fashion Walks",
  lead: "Follow designers, like their looks and watch their runway walks, then try any look on your own 3D body before you order.",
  secondary: { label: "See How It Works", href: "#how-it-works" },
} as const;

export const SECTION_COPY = {
  marketplace: {
    eyebrow: "Shop the Feed",
    title: "Looks from Designers You Follow",
    subtitle:
      "Scroll looks from Nigerian designers, see how each one fits you and order it made to measure.",
  },
  how: {
    eyebrow: "How It Works",
    title: "From Two Photos to Made to Measure",
    subtitle:
      "No tape measure and no guessing a size. Your phone reads your measurements and each designer cuts to your numbers.",
  },
  scenes: {
    eyebrow: "Scroll Scenes",
    title: "Three Scenes That Move as You Scroll",
    subtitle:
      "Each scene is drawn live in 3D from a real body model and plays as you scroll: your body from two photos, a sketch becoming a garment and a runway walk.",
  },
  designers: {
    eyebrow: "For Designers",
    title: "Sell Made to Measure without the Back and Forth",
    subtitle:
      "Upload your designs, sketch new ones and take orders cut to each customer’s measurements.",
    cta: "Join as a Designer",
  },
  trust: {
    eyebrow: "Trust",
    title: "Your Body, Your Call",
    subtitle:
      "Your photos and measurements are private by default, and nothing is shared without your say.",
  },
  getTheApp: {
    eyebrow: "Get the App",
    title: "Join Fashion’s Social Runway",
    subtitle:
      "Download Apparule for iPhone or Android, follow designers and try every look on your own body.",
  },
} as const;

export interface FeedPostContent {
  designer: string;
  place: string;
  handle: string;
  picture: LandingPicture;
  position?: string;
  likes: string;
  comments: string;
  price: string;
  aboutPrice: string;
  caption: string;
  commentsLink?: string;
  age?: string;
}

export const HERO_POST: FeedPostContent = {
  designer: "Atelier Zainab",
  place: "Abuja · Made to Measure",
  handle: "@atelierzainab",
  picture: "feed-ankara-dress",
  position: "50% 30%",
  likes: "2.4k",
  comments: "86",
  price: "£720",
  aboutPrice: "about ₦1.2m",
  caption:
    "Atelier Zainab Strapless Ankara dress, cut to your measure and ready in three weeks… more",
  commentsLink: "View all 86 comments",
  age: "19 hours ago",
};

export const MARKET_POST: FeedPostContent = {
  designer: "Atelier Zainab",
  place: "Abuja",
  handle: "@atelierzainab",
  picture: "couple-agbada",
  position: "50% 30%",
  likes: "1.9k",
  comments: "52",
  price: "£720",
  aboutPrice: "about ₦1.2m",
  caption: "Agbada and gele set for two, made to your measurements.",
};

export interface LookContent {
  name: string;
  designer: string;
  city: string;
  price: string;
  picture: LandingPicture;
  position?: string;
}

export const LOOKS: Record<string, LookContent> = {
  ankara: {
    name: "Ankara Suit",
    designer: "Kola Studio",
    city: "Lagos",
    price: "₦142,000",
    picture: "look-ankara-suit",
  },
  iro: {
    name: "Iro and Buba Set",
    designer: "House of Adé",
    city: "Ibadan",
    price: "₦98,000",
    picture: "look-iro-buba",
  },
  kaftan: {
    name: "Embroidered Kaftan",
    designer: "Atelier Zainab",
    city: "Abuja",
    price: "₦76,000",
    picture: "look-kaftan",
    position: "50% 28%",
  },
  agbada: {
    name: "Aso Oke Agbada",
    designer: "Atelier Zainab",
    city: "Abuja",
    price: "₦186,000",
    picture: "couple-agbada",
    position: "50% 30%",
  },
};

export interface DesignerContent {
  name: string;
  city: string;
  followers: string;
  picture: LandingPicture;
  position?: string;
}

export const HERO_DESIGNER: DesignerContent = {
  name: "Kola Studio",
  city: "Lagos",
  followers: "12.4k followers",
  picture: "look-ankara-suit",
};

export const MARKET_DESIGNER: DesignerContent = {
  name: "Atelier Zainab",
  city: "Abuja",
  followers: "8.1k followers",
  picture: "designer-red-gele",
};

export const STEPS = [
  {
    icon: "user",
    title: "Take Two Photos",
    body: "A front and a side photo against a plain wall.",
  },
  {
    icon: "check",
    title: "Get Your Measurements",
    body: "We read your size from the photos and you check every figure.",
  },
  {
    icon: "search",
    title: "See Your 3D Body",
    body: "Your body is built in 3D from the two photos and kept in your private vault.",
  },
  {
    icon: "shirt",
    title: "Try Looks On",
    body: "See how each look fits you, with every area read out.",
  },
  {
    icon: "bag",
    title: "Order Made to Measure",
    body: "The designer cuts to your numbers and you pay in naira.",
  },
] as const;

export interface SceneStep {
  /** Scroll progress of the scene (0 to 1) from which the caption shows. */
  at: number;
  caption: string;
}

export interface Scene {
  id: SceneId;
  badge: string;
  title: string;
  description: string;
  steps: readonly SceneStep[];
}

// The three scenes in the order a person meets the product: a body from two
// photos, a garment from a sketch, a runway walk. Each caption shows from its
// `at` and changes as the scene plays.
export const SCENES: readonly Scene[] = [
  {
    id: "garment",
    badge: "Scene 1",
    title: "Sketch to 3D Garment",
    description:
      "A flat designer sketch lifts off the page and becomes a draped 3D garment in the colour and fabric you pick.",
    steps: [
      { at: 0, caption: "Designer sketches of dresses fill the view." },
      { at: 0.24, caption: "A tailor sews the pattern seams on the machine." },
      { at: 0.56, caption: "Ankara print cloths are laid out to pick from." },
      {
        at: 0.78,
        caption: "The finished dress turns slowly, ready to try on.",
      },
    ],
  },
  {
    id: "body",
    badge: "Scene 2",
    title: "A Body Forming from 2 Photos",
    description:
      "Your front and side photos become a 3D body you can see from the front, side and back, with your measurements drawn on.",
    steps: [
      { at: 0, caption: "Front and side photos slide into the frame." },
      {
        at: 0.17,
        caption: "A silhouette traces around the body in each photo.",
      },
      {
        at: 0.34,
        caption: "Points knit into a 3D body mesh that turns to face you.",
      },
      {
        at: 0.84,
        caption:
          "Your 3D body from the front, side and back, with your measurements drawn on.",
      },
    ],
  },
  {
    id: "runway",
    badge: "Scene 3",
    title: "A Runway Walk",
    description:
      "One model walks a look down the runway so you see how the cloth moves.",
    steps: [
      {
        at: 0,
        caption: "She steps onto the runway, walking toward the camera.",
      },
      { at: 0.1, caption: "She walks on and the dress sways with each step." },
      {
        at: 0.22,
        caption: "She turns away and the train of the dress follows.",
      },
      {
        at: 0.86,
        caption: "The final pose holds, hand on hip, eyes to the camera.",
      },
    ],
  },
];

export const SCENE_RULES = {
  title: "Scene Rules",
  rules: [
    {
      icon: "check",
      title: "Performance Budget",
      body: "Scenes start after the page is readable and pause when off screen.",
    },
    {
      icon: "bookmark",
      title: "Reduced Motion",
      body: "People who ask for less motion see each scene frozen on its final frame.",
    },
    {
      icon: "shirt",
      title: "Phone Fallback",
      body: "Phones load a lighter scene with fewer details.",
    },
  ],
} as const;

export const DESIGNER_FEATURES = [
  {
    icon: "send",
    title: "Upload Your Designs",
    body: "Add each look with its fabrics and colours, priced in naira.",
  },
  {
    icon: "pencil",
    title: "Draw in the Sketch Pad",
    body: "Sketch a look and it becomes a 3D garment people can try on.",
  },
  {
    icon: "bag",
    title: "Sell with Built-In Commissions",
    body: "Take made-to-measure orders with commissions built in.",
  },
  {
    icon: "home",
    title: "Or Connect a Cueprise Store",
    body: "Already sell with Cueprise? Connect your store and your products appear here.",
  },
] as const;

export const PROMOTED = {
  icon: "bookmark",
  title: "Promoted Posts, Labelled Sponsored",
  body: "Promote a post to reach more shoppers. Every promoted post carries a Sponsored label.",
  looks: ["agbada", "ankara", "iro"],
} as const;

export const TRUST_CHECKS = [
  { title: "Measurements stay in your vault", trailing: "Private" },
  { title: "You choose what a designer sees", trailing: "Consent" },
  { title: "Ages 13 and over, with a parent", trailing: "13+" },
] as const;

export const GET_FACES: readonly LandingPicture[] = [
  "runway-entrance",
  "runway-pose",
  "runway-turn",
];

// Footer links reuse the targets the site already links to (the legal
// pages, the docs, support); the ones with no page yet are in
// ~/work/apparule-social-build/gaps-findings.md.
export const FOOTER = {
  tagline: "Fashion that fits you, made to measure by designers in Nigeria.",
  columns: [
    {
      heading: "Explore",
      links: [
        { label: "How it works", href: "#how-it-works" },
        { label: "Scroll scenes", href: "#scenes" },
        { label: "For designers", href: "#designers" },
        { label: "Trust and privacy", href: "#trust" },
      ],
    },
    {
      heading: "Legal",
      links: [
        { label: "Privacy policy", href: "https://privacy.cuesoft.io" },
        { label: "Terms of use", href: "https://terms.cuesoft.io" },
        { label: "Age and parent consent", href: "https://privacy.cuesoft.io" },
      ],
    },
    {
      heading: "Help",
      links: [
        { label: "Help centre", href: "https://cuesoft.gitbook.io/apparule" },
        { label: "Contact us", href: "https://clients.cuesoft.io" },
        { label: "Delete my account", href: "/dashboard/settings" },
      ],
    },
  ],
  legal: {
    before: "© ",
    middle: " 2026. Apparule™ is a Product of ",
    after: " All Rights Reserved.",
    company: "Cuesoft Inc.",
    href: "https://cuesoft.io",
  },
  prices: "Prices in naira (₦)",
} as const;
