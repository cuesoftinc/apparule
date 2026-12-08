import { readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";
import type { ReactElement } from "react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen } from "@testing-library/react";
import { classConflicts, colourUtility } from "@/lib/class-conflicts";
import { ForDesigners } from "./ForDesigners";
import { GetTheApp } from "./GetTheApp";
import { Hero } from "./Hero";
import { HowItWorks } from "./HowItWorks";
import { LandingFooter } from "./LandingFooter";
import { LandingImage } from "./LandingImage";
import { LandingNav } from "./LandingNav";
import { LandingPage } from "./LandingPage";
import { Marketplace } from "./Marketplace";
import { PhoneScreen } from "./PhoneScreen";
import { RunwayVideo } from "./RunwayVideo";
import { ScrollScenes } from "./ScrollScenes";
import { StoreBadge, StoreBadges } from "./StoreBadge";
import { Trust } from "./Trust";
import { ChildSafetyPage } from "./ChildSafetyPage";
import { DeleteAccountPage } from "./DeleteAccountPage";
import { PublicPage } from "./PublicPage";
import {
  FactList,
  InfoCard,
  LinkList,
  Options,
  Steps,
  TextLink,
} from "./PublicParts";
import { SupportPage } from "./SupportPage";
import {
  DESIGNER_FEATURES,
  HERO_DESIGNER,
  HERO_POST,
  LOOKS,
  MARKET_DESIGNER,
  MARKET_POST,
  SPONSORED,
} from "./landing-content";
import { CheckMark, Glyph, PlayMark } from "./landing-glyphs";
import { PHONE_SCREENS } from "./landing-pictures";
import { INK, TYPE, ty, type TypeRole } from "./landing-type";
import { LandingMotion } from "./motion/LandingMotion";
import { Counter } from "./motion/Counter";
import { LivePhone } from "./motion/LivePhone";
import { LiveContext } from "./motion/live-parts";
import { LiveScreen } from "./motion/live-screens";
import { Parallax } from "./motion/Parallax";
import { Reveal } from "./motion/Reveal";
import { SplitWords } from "./motion/SplitWords";
import { ArchitectureDiagram } from "./open-source/ArchitectureDiagram";
import { CodeSnippet } from "./open-source/CodeSnippet";
import { CommunitySection } from "./open-source/CommunitySection";
import { DevelopersSection } from "./open-source/DevelopersSection";
import { FaqSection } from "./open-source/FaqSection";
import { FinalCallSection } from "./open-source/FinalCallSection";
import { OpenSourceSections } from "./open-source/OpenSourceSections";
import { SelfHostSection } from "./open-source/SelfHostSection";
import { SELF_HOST } from "./open-source-content";
import {
  Container,
  DesignerCard,
  FeatureCard,
  FeedPost,
  FitsYou,
  IconWrap,
  LandingButton,
  LandingIcon,
  LookCard,
  Pill,
  Section,
  SectionHeader,
} from "./parts";

vi.mock("@/components/home/FashionCalendar", () => ({
  FashionCalendar: () => (
    <section id="fashion-weeks" aria-label="Fashion weeks" />
  ),
}));
vi.mock("@/models/repositories/github-repo", async (importOriginal) => {
  const original =
    await importOriginal<typeof import("@/models/repositories/github-repo")>();
  return { ...original, githubRepo: { stars: () => Promise.resolve(null) } };
});

// One text colour and one background colour per element. Two of the same kind
// leave the winner to the stylesheet order: a type role's dark text once beat
// the white label of the selected Self-Host chip.

const SIZES = "100px";

/** Every element of [root] that carries two text colours or two backgrounds. */
function doubled(root: ParentNode): string[] {
  const found: string[] = [];
  for (const el of root.querySelectorAll("*")) {
    const classes = el.getAttribute("class");
    if (!classes) continue;
    for (const line of classConflicts(classes)) {
      found.push(`<${el.tagName.toLowerCase()}> ${line}`);
    }
  }
  return found;
}

const count = (root: ParentNode) => root.querySelectorAll("*").length;

afterEach(() => {
  vi.unstubAllEnvs();
});

describe("landing type roles", () => {
  it("no role carries a text colour; ty adds exactly one", () => {
    for (const [role, classes] of Object.entries(TYPE)) {
      expect(
        classes.split(/\s+/).filter((t) => colourUtility(t)?.kind === "text"),
        role,
      ).toEqual([]);
      const drawn = ty(role as TypeRole).split(/\s+/);
      const inks = drawn.filter((t) => colourUtility(t)?.kind === "text");
      expect(inks.length, role).toBe(role === "button" ? 0 : 1);
    }
  });

  it("a named ink replaces the role's own, never joins it", () => {
    const classes = ty("label", INK.onAccent).split(/\s+/);
    expect(classes).toContain("text-ln-on-accent");
    expect(classes).not.toContain("text-ln-text");
    expect(classConflicts(ty("label", INK.fits))).toEqual([]);
  });
});

describe("Code Snippet chips", () => {
  it("the selected tab is the accent fill with the on-accent label, the others the primary text", () => {
    render(<CodeSnippet tabs={SELF_HOST.tabs} />);
    const [first, second] = screen.getAllByRole("tab");
    for (const [tab, on] of [
      [first, true],
      [second, false],
    ] as const) {
      const classes = tab.className.split(/\s+/);
      expect(classes.includes("text-ln-on-accent"), tab.textContent).toBe(on);
      expect(classes.includes("bg-ln-accent"), tab.textContent).toBe(on);
      expect(classes.includes("text-ln-text"), tab.textContent).toBe(!on);
      expect(classConflicts(tab.className)).toEqual([]);
    }
  });

  it("every tab, selected and unselected, and the Copied state hold one colour each", async () => {
    const { container } = render(<CodeSnippet tabs={SELF_HOST.tabs} />);
    for (const tab of screen.getAllByRole("tab")) {
      fireEvent.click(tab);
      expect(doubled(container), tab.textContent ?? "").toEqual([]);
    }
    const copy = screen.getByRole("button", { name: "Copy commands" });
    fireEvent.click(copy);
    const copied = await screen.findByRole("button", { name: "Copied" });
    expect(copied.className.split(/\s+/)).toContain("text-ln-on-accent");
    expect(copied.className.split(/\s+/)).not.toContain("text-ln-text");
    expect(doubled(container)).toEqual([]);
  });
});

const LOOK = Object.values(LOOKS)[0];
const SPONSORED_LOOK = Object.values(SPONSORED)[0];

function LiveStories() {
  return (
    <>
      {PHONE_SCREENS.map((name) => (
        <LiveContext.Provider key={name} value={{ screen: name, sizes: SIZES }}>
          <LiveScreen screen={name} />
        </LiveContext.Provider>
      ))}
    </>
  );
}

// Every exported landing part, drawn in each of its variants. The Live story
// parts (Patch, Count, Tick, Tap, Ripple, Ring, Burst, Crop, Cover, Shine)
// are drawn by the stories.
const PARTS: Record<string, ReactElement> = {
  LandingIcon: <LandingIcon name="bag" />,
  IconWrap: (
    <>
      <IconWrap name="bag" />
      <IconWrap name="user" size={36} />
    </>
  ),
  Pill: (
    <>
      <Pill>Neutral</Pill>
      <Pill tone="fits">Fits</Pill>
    </>
  ),
  FitsYou: <FitsYou />,
  LandingButton: (
    <>
      <LandingButton href="#x">Primary</LandingButton>
      <LandingButton href="#x" variant="secondary">
        Secondary
      </LandingButton>
      <LandingButton href="#x" variant="ghost">
        Ghost
      </LandingButton>
    </>
  ),
  SectionHeader: (
    <>
      <SectionHeader eyebrow="Eyebrow" title="A Title" subtitle="A subtitle" />
      <SectionHeader eyebrow="Eyebrow" title="Centred" center />
    </>
  ),
  FeedPost: (
    <>
      <FeedPost post={HERO_POST} sizes={SIZES} peek />
      <FeedPost post={MARKET_POST} sizes={SIZES} />
    </>
  ),
  LookCard: (
    <>
      <LookCard look={LOOK} sizes={SIZES} />
      <LookCard look={SPONSORED_LOOK} sponsored sizes={SIZES} />
    </>
  ),
  DesignerCard: (
    <>
      <DesignerCard designer={HERO_DESIGNER} sizes={SIZES} />
      <DesignerCard designer={MARKET_DESIGNER} sizes={SIZES} />
    </>
  ),
  FeatureCard: (
    <>
      {DESIGNER_FEATURES.map((f) => (
        <FeatureCard key={f.title} {...f} />
      ))}
      <FeatureCard icon="bag" eyebrow="Eyebrow" title="With extras" body="Body">
        <span>Child</span>
      </FeatureCard>
    </>
  ),
  Container: <Container>content</Container>,
  Section: (
    <>
      <Section tone="ground">a</Section>
      <Section tone="surface">b</Section>
      <Section tone="tint">c</Section>
    </>
  ),
  CheckMark: (
    <>
      <CheckMark />
    </>
  ),
  Glyph: <Glyph name="chevron-down" />,
  PlayMark: <PlayMark />,
  LandingImage: <LandingImage picture={LOOK.picture} sizes={SIZES} />,
  PhoneScreen: <PhoneScreen screen="feed" alt="Feed" sizes={SIZES} />,
  LivePhone: <LivePhone screen="feed" alt="Feed" sizes={SIZES} />,
  StoreBadge: (
    <>
      <StoreBadge store="appStore" />
      <StoreBadge store="googlePlay" />
    </>
  ),
  StoreBadges: <StoreBadges />,
  RunwayVideo: (
    <div style={{ width: 361 }}>
      <RunwayVideo poster="/landing/look-red-carpet.w960.webp" />
    </div>
  ),
  Counter: <Counter text="12.4k" />,
  Parallax: <Parallax amplitude={10}>x</Parallax>,
  Reveal: <Reveal tilt>x</Reveal>,
  SplitWords: <SplitWords text="Two words" />,
  LiveScreen: <LiveStories />,
  LandingMotion: <LandingMotion />,
  LandingNav: (
    <>
      <LandingNav />
      <LandingNav solid homeHref="/" />
    </>
  ),
  LandingFooter: <LandingFooter />,
  Hero: <Hero />,
  Marketplace: <Marketplace />,
  HowItWorks: <HowItWorks />,
  ScrollScenes: <ScrollScenes />,
  ForDesigners: <ForDesigners />,
  Trust: <Trust />,
  GetTheApp: <GetTheApp />,
  ArchitectureDiagram: <ArchitectureDiagram />,
  CodeSnippet: <CodeSnippet tabs={SELF_HOST.tabs} />,
  DevelopersSection: <DevelopersSection />,
  SelfHostSection: <SelfHostSection />,
  FaqSection: <FaqSection />,
  CommunitySection: <CommunitySection />,
  FinalCallSection: <FinalCallSection />,
  OpenSourceSections: <OpenSourceSections />,
  LandingPage: <LandingPage today="2026-12-06" />,
  PublicPage: <PublicPage>content</PublicPage>,
  InfoCard: (
    <InfoCard icon="user" title="Title" body="Body">
      <Steps steps={["One", "Two"]} />
    </InfoCard>
  ),
  Steps: <Steps steps={["One", "Two"]} />,
  Options: <Options options={["One", "Two"]} />,
  FactList: <FactList facts={[{ title: "Title", body: "Body" }]} />,
  TextLink: (
    <TextLink href="mailto:hello@cuesoft.io">hello@cuesoft.io</TextLink>
  ),
  LinkList: (
    <LinkList
      links={[
        { title: "Linked", body: "Body", href: "/support" },
        { title: "Plain", body: "Body" },
      ]}
    />
  ),
  ChildSafetyPage: <ChildSafetyPage />,
  DeleteAccountPage: <DeleteAccountPage />,
  SupportPage: <SupportPage />,
};

// Drawn inside the stories, never on their own.
const DRAWN_BY_STORIES = [
  "Patch",
  "Count",
  "Tick",
  "Tap",
  "Ripple",
  "Ring",
  "Burst",
  "Crop",
  "Cover",
  "Shine",
];

function landingSources(dir: string): string[] {
  return readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
    const path = join(dir, entry.name);
    if (entry.isDirectory()) return landingSources(path);
    return /\.tsx$/.test(entry.name) && !/\.test\.tsx$/.test(entry.name)
      ? [path]
      : [];
  });
}

describe("every landing part holds one text colour and one background", () => {
  it("covers every exported component of the landing", () => {
    const exported = landingSources(__dirname).flatMap((file) =>
      [
        ...readFileSync(file, "utf8").matchAll(/export function ([A-Z]\w*)/g),
      ].map((m) => m[1]),
    );
    expect(exported.length).toBeGreaterThan(40);
    const missing = exported.filter(
      (name) => !(name in PARTS) && !DRAWN_BY_STORIES.includes(name),
    );
    expect(missing).toEqual([]);
  });

  for (const [name, element] of Object.entries(PARTS)) {
    it(`${name}`, () => {
      const { container } = render(element);
      expect(count(container)).toBeGreaterThan(0);
      expect(doubled(container)).toEqual([]);
    });
  }
});

describe("both editions of the landing page", () => {
  it("the commercial edition", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "");
    const { container } = render(<LandingPage today="2026-12-06" />);
    expect(count(container)).toBeGreaterThan(500);
    expect(doubled(container)).toEqual([]);
  });

  it("the open-source edition, with its five extra sections", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    const { container } = render(
      <LandingPage today="2026-12-06">
        <OpenSourceSections />
      </LandingPage>,
    );
    expect(container.querySelector("#self-host")).not.toBeNull();
    expect(count(container)).toBeGreaterThan(500);
    expect(doubled(container)).toEqual([]);
  });
});
