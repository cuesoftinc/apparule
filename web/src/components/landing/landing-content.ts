// Copy and sample content of apparule.com, from Figma file A, page Landing ·
// apparule.com (frames Landing · Desktop and Phone, Light and Dark; Reduced
// Motion). Sample designers, looks and prices are rulings D1 and D15; prices
// show the currency symbol (C60). Fixed content: the landing makes no network
// call.
import {
  CHILD_SAFETY_PATH,
  DELETE_ACCOUNT_PATH,
  PRIVACY_PATH,
  PRIVACY_NOTICE_URL,
  SIGN_IN_PATH,
  SUPPORT_PATH,
  TERMS_URL,
} from "@/lib/support";
import { N_ } from "@/i18n/marker";
import type { LandingPicture } from "./landing-pictures";
import type { SceneId } from "./scenes/scene-math";

export const NAV_LINKS = [
  { label: N_("How It Works"), href: "#how-it-works" },
  { label: N_("Scenes"), href: "#scenes" },
  { label: N_("For Designers"), href: "#designers" },
  { label: N_("Trust"), href: "#trust" },
] as const;

export const HERO = {
  eyebrow: N_("The Fashion Social App"),
  headline: N_("Where Fashion Walks"),
  lead: N_(
    "Follow designers, like their looks and watch their runway walks, then try any look on your own 3D body before you order.",
  ),
  secondary: { label: N_("See How It Works"), href: "#how-it-works" },
} as const;

export const SECTION_COPY = {
  marketplace: {
    eyebrow: N_("Shop the Feed"),
    title: N_("Looks from Designers You Follow"),
    subtitle: N_(
      "Scroll looks from designers, see how each one fits you and order it made to measure.",
    ),
  },
  how: {
    eyebrow: N_("How It Works"),
    title: N_("From Two Photos to Made to Measure"),
    subtitle: N_(
      "No guessing a size. Your phone estimates your measurements, you confirm them with a tape, and each designer cuts to your numbers.",
    ),
  },
  scenes: {
    eyebrow: N_("See It First"),
    title: N_("From Sketch to Runway Walk"),
    subtitle: N_(
      "A sketch becomes a dress, two photos become your body and a look walks the runway.",
    ),
  },
  designers: {
    eyebrow: N_("For Designers"),
    title: N_("Sell Made to Measure without the Back and Forth"),
    subtitle: N_(
      "Upload your designs, sketch new ones and take orders cut to each customer’s measurements.",
    ),
    cta: N_("Join as a Designer"),
  },
  trust: {
    eyebrow: N_("Trust"),
    title: N_("Your Body, Your Call"),
    subtitle: N_(
      "Your photos and measurements are private by default, and nothing is shared without your say.",
    ),
  },
  getTheApp: {
    eyebrow: N_("Get the App"),
    title: N_("Join Fashion’s Social Runway"),
    subtitle: N_(
      "Download Apparule for iPhone or Android, follow designers and try every look on your own body.",
    ),
  },
} as const;

export interface FeedPostContent {
  designer: string;
  place: string;
  handle: string;
  picture: LandingPicture;
  position?: string;
  alt: string;
  likes: string;
  comments: string;
  reposts: string;
  shares: string;
  price: string;
  aboutPrice: string;
  caption: string;
  commentsLink?: string;
  age?: string;
}

export const HERO_POST: FeedPostContent = {
  designer: "Atelier Zainab",
  place: N_("Abuja · Made to Measure"),
  handle: "@atelierzainab",
  picture: "feed-ankara-dress",
  position: "50% 30%",
  alt: N_("A woman with braided hair in a strapless Ankara dress"),
  likes: "2.4k",
  comments: "86",
  reposts: "318",
  shares: "142",
  price: "£720",
  aboutPrice: N_("about ₦1.2m"),
  caption: N_(
    "Atelier Zainab Strapless Ankara dress, cut to your measure and ready in three weeks… more",
  ),
  commentsLink: N_("View all 86 comments"),
  age: N_("19 hours ago"),
};

export const MARKET_POST: FeedPostContent = {
  designer: "Atelier Zainab",
  place: N_("Abuja · Made to Measure"),
  handle: "@atelierzainab",
  picture: "couple-agbada",
  position: "50% 30%",
  alt: N_("A couple in matching olive agbada and gele"),
  likes: "1.9k",
  comments: "52",
  reposts: "37",
  shares: "141",
  price: "£720",
  aboutPrice: N_("about ₦1.2m"),
  caption: N_(
    "Atelier Zainab Agbada and gele set for two, made to your measurements.",
  ),
  commentsLink: N_("View all 52 comments"),
  age: N_("2 days ago"),
};

export interface LookContent {
  name: string;
  designer: string;
  city: string;
  price: string;
  picture: LandingPicture;
  position?: string;
  alt: string;
}

export const LOOKS: Record<string, LookContent> = {
  ankara: {
    name: N_("Ankara Suit"),
    designer: "Kola Studio",
    city: "Lagos",
    price: "₦142,000",
    picture: "market-ankara-suit",
    position: "50% 3%",
    alt: N_("A woman in a yellow and blue Ankara co-ord set on a beach"),
  },
  iro: {
    name: N_("Iro and Buba Set"),
    designer: "House of Adé",
    city: "Ibadan",
    price: "₦98,000",
    picture: "market-iro-buba",
    position: "50% 8%",
    alt: N_("A woman in a navy iro and buba with a matching head wrap"),
  },
  kaftan: {
    name: N_("Embroidered Kaftan"),
    designer: "Atelier Zainab",
    city: "Abuja",
    price: "₦76,000",
    picture: "market-kaftan",
    position: "50% 7%",
    alt: N_("A woman in a linen kaftan with red embroidery on the shoulders"),
  },
};

// The promoted posts of For Designers: their own photographs, so no picture
// of the page is shown twice.
export const SPONSORED: Record<string, LookContent> = {
  agbada: {
    name: N_("Aso Oke Agbada"),
    designer: "Atelier Zainab",
    city: "Abuja",
    price: "₦186,000",
    picture: "sponsored-agbada",
    position: "50% 18%",
    alt: N_("A man in a blue agbada with gold embroidery and a cap"),
  },
  ankara: {
    name: N_("Ankara Suit"),
    designer: "Kola Studio",
    city: "Lagos",
    price: "₦142,000",
    picture: "sponsored-ankara",
    position: "50% 14%",
    alt: N_("A man in an orange and teal Ankara bomber jacket"),
  },
  iro: {
    name: N_("Iro and Buba Set"),
    designer: "House of Adé",
    city: "Ibadan",
    price: "₦98,000",
    picture: "sponsored-iro-buba",
    position: "50% 12%",
    alt: N_("A woman in a printed wax-cloth blouse and long skirt"),
  },
};

export interface DesignerContent {
  name: string;
  city: string;
  speciality: string;
  followers: string;
  picture: LandingPicture;
  position?: string;
  alt: string;
}

export const HERO_DESIGNER: DesignerContent = {
  name: "Kola Studio",
  city: "Lagos",
  speciality: N_("Occasion wear"),
  followers: N_("12.4k followers"),
  picture: "look-ankara-suit",
  alt: N_("A man in a bright Ankara two-piece suit"),
};

export const MARKET_DESIGNER: DesignerContent = {
  name: "Atelier Zainab",
  city: "Abuja",
  speciality: N_("Ankara and aso oke"),
  followers: N_("8.1k followers"),
  picture: "designer-atelier",
  position: "50% 40%",
  alt: N_("A tailor pinning a bodice on a dress form"),
};

export const STEPS = [
  {
    icon: "user",
    title: N_("Take Two Photos"),
    body: N_("A front and a side photo against a plain wall."),
  },
  {
    icon: "check",
    title: N_("Get Your Measurements"),
    body: N_("We read your size from the photos and you check every figure."),
  },
  {
    icon: "search",
    title: N_("See Your 3D Body"),
    body: N_(
      "Your body is built in 3D from the two photos and kept in your private vault.",
    ),
  },
  {
    icon: "shirt",
    title: N_("Try Looks On"),
    body: N_("See how each look fits you, with every area read out."),
  },
  {
    icon: "bag",
    title: N_("Order Made to Measure"),
    body: N_(
      "The designer cuts to your numbers and you pay securely in the app.",
    ),
  },
] as const;

export interface Scene {
  id: SceneId;
  title: string;
  description: string;
}

// The two scenes in the order a person meets the product: a garment from a
// sketch, a body from two photos. Each shows its title and one sentence.
export const SCENES: readonly Scene[] = [
  {
    id: "garment",
    title: N_("Sketch to 3D Garment"),
    description: N_(
      "A flat designer sketch lifts off the page and becomes a draped 3D garment in the colour and fabric you pick.",
    ),
  },
  {
    id: "body",
    title: N_("A Body Forming from 2 Photos"),
    description: N_(
      "Your front and side photos become a 3D body you can see from the front, side and back, with your measurements drawn on.",
    ),
  },
];

export const DESIGNER_FEATURES = [
  {
    icon: "send",
    title: N_("Upload Your Designs"),
    body: N_("Add each look with its fabrics and colours, and set your price."),
  },
  {
    icon: "pencil",
    title: N_("Draw in the Sketch Pad"),
    body: N_("Sketch a look and it becomes a 3D garment people can try on."),
  },
  {
    icon: "bag",
    title: N_("Sell with Built-In Commissions"),
    body: N_("Take made-to-measure orders with commissions built in."),
  },
  {
    icon: "home",
    title: N_("Or Connect a Cueprise Store"),
    body: N_(
      "Already sell with Cueprise? Connect your store and your products appear here.",
    ),
  },
] as const;

export const PROMOTED = {
  icon: "bookmark",
  title: N_("Promoted Posts, Labelled Sponsored"),
  body: N_(
    "Promote a post to reach more shoppers. Every promoted post carries a Sponsored label.",
  ),
  looks: ["agbada", "ankara", "iro"],
} as const;

export const TRUST_CHECKS = [
  { title: N_("Measurements stay in your vault"), trailing: N_("Private") },
  { title: N_("You choose what a designer sees"), trailing: N_("Consent") },
  { title: N_("Ages 13 and over, with a parent"), trailing: N_("13+") },
] as const;

// Footer links reuse the targets the site already links to (the legal
// pages, the docs, the support, deletion and child safety pages).
export const FOOTER = {
  tagline: N_("Fashion that fits you, made to measure by designers."),
  columns: [
    {
      heading: N_("Explore"),
      links: [
        { label: N_("How it works"), href: "#how-it-works" },
        { label: N_("Scroll scenes"), href: "#scenes" },
        { label: N_("For designers"), href: "#designers" },
        { label: N_("Trust and privacy"), href: "#trust" },
        { label: N_("Sign in"), href: SIGN_IN_PATH },
      ],
    },
    {
      heading: N_("Legal"),
      links: [
        { label: N_("Privacy policy"), href: PRIVACY_NOTICE_URL },
        { label: N_("Terms of use"), href: TERMS_URL },
        {
          label: N_("Age and parent consent"),
          href: `${CHILD_SAFETY_PATH}#who-can-use-apparule`,
        },
      ],
    },
    {
      heading: N_("Help"),
      links: [
        {
          label: N_("Help centre"),
          href: "https://cuesoft.gitbook.io/apparule",
        },
        { label: N_("Contact us"), href: SUPPORT_PATH },
        { label: N_("Photos and privacy"), href: PRIVACY_PATH },
        { label: N_("Delete my account"), href: DELETE_ACCOUNT_PATH },
        { label: N_("Child safety"), href: CHILD_SAFETY_PATH },
      ],
    },
  ],
  legal: {
    before: N_("© "),
    middle: N_(" 2026. Apparule™ is a Product of "),
    after: N_(" All Rights Reserved."),
    company: "Cuesoft Inc.",
    href: "https://cuesoft.io",
  },
} as const;
