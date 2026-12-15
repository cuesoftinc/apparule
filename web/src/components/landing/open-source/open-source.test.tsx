// The open-source edition's sections (ruling C75): copy, anchors, analytics events and the landing's own parts.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import {
  setAnalyticsTransport,
  type AnalyticsEvent,
} from "@/controllers/use-analytics";
import { resetGithubStarsCache } from "@/controllers/use-github-stars";
import { TRY_CLOUD_HREF } from "@/lib/cloud";

const github = vi.hoisted(() => ({ stars: null as number | null }));
vi.mock("@/models/repositories/github-repo", async (importOriginal) => {
  const original =
    await importOriginal<typeof import("@/models/repositories/github-repo")>();
  return {
    ...original,
    githubRepo: { stars: () => Promise.resolve(github.stars) },
  };
});

import { CodeSnippet } from "./CodeSnippet";
import { CommunitySection } from "./CommunitySection";
import { DevelopersSection } from "./DevelopersSection";
import { FaqSection } from "./FaqSection";
import { FinalCallSection } from "./FinalCallSection";
import { OpenSourceSections } from "./OpenSourceSections";
import { SelfHostSection } from "./SelfHostSection";
import { keepDash } from "./dash";
import {
  COMMUNITY,
  FAQ,
  OPEN_SOURCE_FOOTER_COLUMN,
  OPEN_SOURCE_NAV_LINKS,
  SELF_HOST,
} from "../open-source-content";

let events: AnalyticsEvent[] = [];

beforeEach(() => {
  github.stars = null;
  resetGithubStarsCache();
  events = [];
  setAnalyticsTransport({ send: (e) => events.push(e) });
  window.location.hash = "";
});

afterEach(() => {
  setAnalyticsTransport(null);
  vi.useRealTimers();
});

const names = () => events.map((e) => e.name);

describe("OpenSourceSections", () => {
  it("renders the five sections in the earlier home's order, on the landing's own parts", () => {
    const { container } = render(<OpenSourceSections />);
    const sections = [...container.querySelectorAll("section")];
    expect(sections.map((s) => s.id)).toEqual([
      "developers",
      "self-host",
      "faq",
      "community",
      "",
    ]);
    // every section has its own ground, and the Final call closes on purple
    for (const section of sections)
      expect(section.className).toMatch(/\bbg-ln-ground\b/);
    expect(sections[4]).toHaveAttribute("data-ground", "purple");
    for (const section of sections)
      expect(section).toHaveAttribute("data-section");
    expect(container.querySelectorAll("h2")).toHaveLength(5);
  });

  it("lists the nav and footer links in the page's section order", () => {
    const { container } = render(<OpenSourceSections />);
    const page = [...container.querySelectorAll("section[id]")].map(
      (s) => `#${s.id}`,
    );
    expect(OPEN_SOURCE_NAV_LINKS.map((link) => link.href)).toEqual(page);
    expect(OPEN_SOURCE_FOOTER_COLUMN.links.map((link) => link.href)).toEqual(
      page,
    );
  });

  it("every clickable thing is a link or a button with a visible focus ring", () => {
    const { container } = render(<OpenSourceSections />);
    const clickable = [...container.querySelectorAll("a, button")];
    expect(clickable.length).toBeGreaterThan(14);
    for (const el of clickable)
      expect(el.className, el.textContent ?? "").toMatch(
        /focus-visible:outline/,
      );
  });
});

describe("DevelopersSection", () => {
  it("leaves no empty slot while the star count is missing", async () => {
    render(<DevelopersSection />);
    await new Promise((resolve) => setTimeout(resolve, 0));
    expect(screen.queryByTestId("dev-star-count")).toBeNull();
    const badge = screen.getByTestId("dev-star-badge");
    for (const leaf of badge.querySelectorAll("span"))
      expect(leaf.textContent?.trim()).not.toBe("");
  });

  it("shows the live star count inside the star button", async () => {
    github.stars = 1284;
    render(<DevelopersSection />);
    const count = await screen.findByTestId("dev-star-count");
    await waitFor(() => expect(count).toHaveTextContent("1,284"), {
      timeout: 2000,
    });
    expect(screen.getByTestId("dev-star-badge")).toContainElement(count);
  });

  it("fires github_click and contribute_click on the links", async () => {
    render(<DevelopersSection />);
    const link = screen.getByRole("link", { name: /good first issues/i });
    link.addEventListener("click", (e) => e.preventDefault());
    await userEvent.click(link);
    expect(names()).toContain("github_click");
    expect(names()).toContain("contribute_click");
    const discord = screen.getByRole("link", {
      name: /apparule-lab on discord/i,
    });
    discord.addEventListener("click", (e) => e.preventDefault());
    await userEvent.click(discord);
    expect(events.at(-1)).toMatchObject({
      name: "contribute_click",
      props: { link: "discord" },
    });
  });

  it("fires the same events as before on CONTRIBUTING.md and Star on GitHub", async () => {
    render(<DevelopersSection />);
    const contributing = screen.getByRole("link", {
      name: /contributing\.md/i,
    });
    contributing.addEventListener("click", (e) => e.preventDefault());
    await userEvent.click(contributing);
    expect(events.slice(-2)).toMatchObject([
      { name: "github_click", props: { section: "developers" } },
      { name: "contribute_click", props: { link: "contributing" } },
    ]);
    const star = screen.getByTestId("dev-star-badge");
    star.addEventListener("click", (e) => e.preventDefault());
    await userEvent.click(star);
    expect(events.at(-1)).toMatchObject({
      name: "github_click",
      props: { section: "developers" },
    });
  });
});

describe("SelfHostSection", () => {
  it("renders the pitch, the tabbed snippet, what ships and the guide link", () => {
    render(<SelfHostSection />);
    expect(
      screen.getByRole("heading", { name: keepDash(SELF_HOST.title) }),
    ).toBeInTheDocument();
    expect(
      screen.getByRole("tablist", { name: "Install method" }),
    ).toBeInTheDocument();
    expect(
      screen.getByText(/cd apparule && APPARULE_TRIAL=1 make selfhost-up/),
    ).toBeInTheDocument();
    expect(screen.getByRole("tab", { name: "Helm" })).toBeInTheDocument();
    expect(screen.getByText("common")).toBeInTheDocument();
    expect(screen.getByText("segmentation")).toBeInTheDocument();
    expect(
      screen.getByRole("link", { name: /read the self-host guide/i }),
    ).toBeInTheDocument();
    expect(screen.getByTestId("architecture-diagram")).toBeInTheDocument();
  });

  it("fires self_host_click on the guide handoff", () => {
    render(<SelfHostSection />);
    const link = screen.getByRole("link", {
      name: /read the self-host guide/i,
    });
    link.addEventListener("click", (e) => e.preventDefault());
    link.click();
    expect(names()).toContain("self_host_click");
  });
});

describe("CodeSnippet", () => {
  it("switches tabs with the arrow keys and keeps one tab in the tab order", async () => {
    render(<CodeSnippet tabs={SELF_HOST.tabs} />);
    const [compose, helm] = screen.getAllByRole("tab");
    expect(compose).toHaveAttribute("aria-selected", "true");
    expect(compose).toHaveAttribute("tabindex", "0");
    expect(helm).toHaveAttribute("tabindex", "-1");
    compose.focus();
    await userEvent.keyboard("{ArrowRight}");
    expect(helm).toHaveAttribute("aria-selected", "true");
    expect(helm).toHaveFocus();
    expect(
      screen.getByText(/cd apparule && APPARULE_TRIAL=1 make helm-selfhost/),
    ).toBeInTheDocument();
    await userEvent.keyboard("{Home}");
    expect(compose).toHaveAttribute("aria-selected", "true");
  });

  it("copies the active tab's block without the prompts, then says Copied and resets", async () => {
    const write = vi.fn(() => Promise.resolve());
    Object.defineProperty(navigator, "clipboard", {
      value: { writeText: write },
      configurable: true,
    });
    render(<CodeSnippet tabs={SELF_HOST.tabs} />);
    await userEvent.click(
      screen.getByRole("button", { name: "Copy commands" }),
    );
    expect(write).toHaveBeenCalledWith(SELF_HOST.tabs[0].code);
    expect(write.mock.calls[0]).not.toContain("$ ");
    expect(screen.getByRole("button", { name: "Copied" })).toHaveTextContent(
      "Copied",
    );
  });
});

describe("FaqSection", () => {
  it("keeps the first row open, one open at a time, and fires faq_open", async () => {
    render(<FaqSection />);
    const first = screen.getByRole("button", { name: FAQ.items[0].question });
    expect(first).toHaveAttribute("aria-expanded", "true");
    const second = screen.getByRole("button", { name: FAQ.items[1].question });
    await userEvent.click(second);
    expect(second).toHaveAttribute("aria-expanded", "true");
    expect(first).toHaveAttribute("aria-expanded", "false");
    expect(names()).toContain("faq_open");
    await userEvent.click(second);
    expect(second).toHaveAttribute("aria-expanded", "false");
  });

  it("renders all five questions", () => {
    render(<FaqSection />);
    expect(
      screen.getByText(/±0.8 in of a professional tape measure/),
    ).toBeInTheDocument();
    for (const item of FAQ.items)
      expect(screen.getByText(item.question)).toBeInTheDocument();
  });

  it("a #faq-n deep link opens the matching row", async () => {
    window.location.hash = "#faq-4";
    render(<FaqSection />);
    const linked = await screen.findByRole("button", {
      name: "What do I need to self-host?",
    });
    expect(linked).toHaveAttribute("aria-expanded", "true");
  });
});

describe("CommunitySection", () => {
  it("renders the Discord card with the neutral member line, the roadmap and the note", () => {
    render(<CommunitySection />);
    expect(screen.getByText("Join the apparule Discord")).toBeInTheDocument();
    expect(screen.getByTestId("member-badge")).not.toHaveTextContent("members");
    expect(screen.getByRole("link", { name: "Join Discord" })).toHaveAttribute(
      "href",
      "https://discord.gg/CDfZxxrxbb",
    );
    expect(screen.getByRole("link", { name: "Roadmap →" })).toBeInTheDocument();
    expect(
      screen.getByText("An open-source product by CueLABS™"),
    ).toBeInTheDocument();
  });

  it("shows the live member count in front of the neutral line", () => {
    render(<CommunitySection memberCount={1642} />);
    expect(screen.getByTestId("member-badge")).toHaveTextContent(
      "1,642 members · Fit checks & dev chat, daily",
    );
  });

  it("OpenSourceSections hands the count to the card, and none keeps it neutral", () => {
    const { unmount } = render(<OpenSourceSections discordMembers={164} />);
    expect(screen.getByTestId("member-badge")).toHaveTextContent("164 members");
    unmount();
    render(<OpenSourceSections discordMembers={null} />);
    expect(screen.getByTestId("member-badge")).toHaveTextContent(
      COMMUNITY.card.line,
    );
    expect(screen.getByTestId("member-badge")).not.toHaveTextContent("members");
  });
});

describe("FinalCallSection", () => {
  it("repeats the pair with the MIT line, and the links fire their events", async () => {
    render(<FinalCallSection />);
    const section = screen
      .getByRole("heading", { level: 2 })
      .closest("section")!;
    expect(
      screen.getByText(
        "Get Measured Once. Dress Like It Was Always Made for You.",
      ),
    ).toBeInTheDocument();
    expect(
      within(section).getByText(
        "Open-source · MIT licensed · Self-host in one line",
      ),
    ).toBeInTheDocument();
    const cloud = screen.getByRole("link", { name: "Try Cloud" });
    expect(cloud).toHaveAttribute("href", TRY_CLOUD_HREF);
    cloud.addEventListener("click", (e) => e.preventDefault());
    await userEvent.click(cloud);
    expect(names()).toContain("try_cloud_click");
    const host = screen.getByRole("link", { name: "Self Host" });
    expect(host).toHaveAttribute("href", "#self-host");
    host.addEventListener("click", (e) => e.preventDefault());
    await userEvent.click(host);
    expect(names()).toContain("self_host_click");
  });
});
