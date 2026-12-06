// Copy and sample content of apparule.com, from Figma file A, page Landing ·
// apparule.com (frames Landing · Desktop and Phone, Light and Dark; Reduced
// Motion). Sample designers, looks and prices are rulings D1 and D15; prices
// show the currency symbol (C60). Fixed content: the landing makes no network
// call.
import type { LandingPicture } from "./landing-pictures";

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
      "Each scene plays as you scroll. Here each one is drawn as a storyboard of keyframes, with what you see on screen at that scroll point.",
  },
  reduced: {
    eyebrow: "Reduced Motion",
    title: "Still Frames Instead of Motion",
    subtitle:
      "When a person asks their device for less motion, each scene shows one still frame and nothing animates on scroll.",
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

// The four runway pictures under the steps, in the order the frame shows them.
export const RUNWAY_STRIP: readonly {
  picture: LandingPicture;
  position?: string;
}[] = [
  { picture: "runway-entrance" },
  { picture: "runway-walk", position: "50% 20%" },
  { picture: "runway-pose", position: "50% 20%" },
  { picture: "runway-turn", position: "50% 20%" },
];

export interface Keyframe {
  picture: LandingPicture;
  scroll: string;
  caption: string;
  position?: string;
}

export interface Scene {
  badge: string;
  title: string;
  description: string;
  keyframes: readonly Keyframe[];
}

export const SCENES: readonly Scene[] = [
  {
    badge: "Scene 1",
    title: "Sketch to 3D Garment",
    description:
      "A flat designer sketch lifts off the page and becomes a draped 3D garment in the colour and fabric you pick.",
    keyframes: [
      {
        picture: "sketch",
        scroll: "Scroll 0%",
        caption: "Designer sketches of dresses fill the view.",
      },
      {
        picture: "tailor-seams",
        scroll: "Scroll 30%",
        caption: "A tailor sews the pattern seams on the machine.",
      },
      {
        picture: "ankara-cloths",
        scroll: "Scroll 60%",
        caption: "Ankara print cloths are laid out to pick from.",
      },
      {
        picture: "garment-3d",
        scroll: "Scroll 100%",
        caption: "The finished dress turns slowly, ready to try on.",
      },
    ],
  },
  {
    badge: "Scene 2",
    title: "A Body Forming from 2 Photos",
    description:
      "Your front and side photos become a 3D body you can see from the front, side and back, with your measurements drawn on.",
    keyframes: [
      {
        picture: "body-two-photos",
        scroll: "Scroll 0%",
        caption: "Front and side photos slide into the frame.",
      },
      {
        picture: "body-outline",
        scroll: "Scroll 35%",
        caption: "A silhouette traces around the body in each photo.",
      },
      {
        picture: "body-mesh",
        scroll: "Scroll 70%",
        caption: "Points knit into a 3D body mesh that turns to face you.",
      },
      {
        picture: "body-your-body",
        scroll: "Scroll 100%",
        caption:
          "Your 3D body from the front, side and back, with your measurements drawn on.",
      },
    ],
  },
  {
    badge: "Scene 3",
    title: "A Runway Walk",
    description:
      "One model walks a look down the runway so you see how the cloth moves.",
    keyframes: [
      {
        picture: "runway-entrance",
        scroll: "Scroll 0%",
        caption: "She steps onto the runway, walking toward the camera.",
      },
      {
        picture: "runway-walk",
        scroll: "Scroll 35%",
        caption: "She walks on and the dress sways with each step.",
        position: "50% 20%",
      },
      {
        picture: "runway-turn",
        scroll: "Scroll 70%",
        caption: "She turns away and the train of the dress follows.",
        position: "50% 20%",
      },
      {
        picture: "runway-pose",
        scroll: "Scroll 100%",
        caption: "The final pose holds, hand on hip, eyes to the camera.",
        position: "50% 20%",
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
      body: "People who ask for less motion see still frames instead.",
    },
    {
      icon: "shirt",
      title: "Phone Fallback",
      body: "Phones load a lighter scene with fewer details.",
    },
  ],
} as const;

export const REDUCED_STILLS = [
  {
    heading: "Scene 1 · Sketch to 3D Garment",
    picture: "garment-3d",
    caption:
      "The finished dress in the chosen colour and fabric, standing still.",
  },
  {
    heading: "Scene 2 · A Body Forming from 2 Photos",
    picture: "body-still",
    caption: "The finished 3D body with measurements labelled, standing still.",
  },
  {
    heading: "Scene 3 · A Runway Walk",
    picture: "runway-pose",
    caption: "One runway pose, no walk cycle.",
  },
] as const satisfies readonly {
  heading: string;
  picture: LandingPicture;
  caption: string;
}[];

export const PHONE_FALLBACK = {
  title: "Phone Fallback",
  rules: [
    {
      icon: "check",
      title: "One Scene at a Time",
      body: "Phones load only the scene on screen and release the last one.",
    },
    {
      icon: "shirt",
      title: "Lower Detail",
      body: "Fewer polygons and softer cloth so the page stays smooth.",
    },
    {
      icon: "bookmark",
      title: "Still on Slow Connections",
      body: "A still frame stands in until the scene is ready.",
    },
  ],
  stills: [
    { badge: "Scene 1", picture: "sketch" },
    { badge: "Scene 2", picture: "body-mesh" },
    { badge: "Scene 3", picture: "runway-pose" },
  ],
  caption: "Still frame on phones.",
} as const satisfies {
  title: string;
  rules: readonly { icon: string; title: string; body: string }[];
  stills: readonly { badge: string; picture: LandingPicture }[];
  caption: string;
};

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
