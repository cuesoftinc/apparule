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

import { CARD_INSET, CodeSnippet } from "./CodeSnippet";
import { CommunitySection } from "./CommunitySection";
import { DevelopersSection } from "./DevelopersSection";
import { FaqSection } from "./FaqSection";
import { FinalCallSection } from "./FinalCallSection";
import { OpenSourceSections } from "./OpenSourceSections";
import { SelfHostSection } from "./SelfHostSection";
import { keepDash } from "./dash";
import { COMMUNITY, FAQ, SELF_HOST } from "../open-source-content";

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
    // one ground under every section, and the Final call is the closing
    // tint band (C85 §1.4, P11e): the surface stripes are gone
    for (const section of sections.slice(0, 4))
      expect(section.className).toMatch(/\bbg-ln-ground\b/);
    expect(sections[4].className).toMatch(/\bbg-ln-accent-tint\b/);
    expect(sections[4]).toHaveAttribute("data-band", "tint");
    for (const section of sections)
      expect(section).toHaveAttribute("data-section");
    expect(container.querySelectorAll("h2")).toHaveLength(5);
  });

  it("uses the landing's tokens only: no app-token class and no native control", () => {
    const { container } = render(<OpenSourceSections />);
    expect(container.innerHTML).not.toMatch(
      /\b(bg-bg|bg-bg-elev|text-text|text-text-2|border-border|text-link|rounded-card|rounded-pill)\b/,
    );
    expect(container.querySelectorAll("select, datalist, input")).toHaveLength(
      0,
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
  it("renders the three topic columns with no card, the links and the neutral star badge", () => {
    render(<DevelopersSection />);
    const topics = screen.getAllByTestId("dev-topic");
    expect(topics).toHaveLength(3);
    // P11a: columns on the grid, no card frame around a topic
    expect(topics[0].closest("[data-grid]")).toHaveClass("ln-grid");
    for (const topic of topics) {
      expect(topic.className).not.toMatch(/\b(border|bg-ln-surface|rounded)/);
      expect(topic.querySelector("article")).toBeNull();
    }
    expect(screen.getByText("MediaPipe Pose QC")).toBeInTheDocument();
    expect(screen.getByText("Anny Body Modeling")).toBeInTheDocument();
    expect(screen.getByText("Escrow Order Lifecycle")).toBeInTheDocument();
    expect(screen.getByTestId("dev-star-badge")).toHaveTextContent(
      "Star on GitHub",
    );
  });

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

  it("the first contribute link's text sits on the column edge, the rest where they start a line or a column", () => {
    render(<DevelopersSection />);
    const [first, contributing, discord] = screen
      .getAllByRole("link")
      .filter((a) => a.dataset.variant === "ghost");
    expect(first).toHaveTextContent("Good First Issues");
    expect(first.className).toMatch(/-ms-4/);
    expect(contributing.className).toMatch(/max-\[744px\]:-ms-4/);
    expect(discord.className).toMatch(/max-\[1180px\]:-ms-5/);
    // tablets: two rows of two on the column lines; desktop: the star
    // button's fill takes the ghost padding as its start margin
    const row = screen.getByTestId("dev-links");
    expect(row.className).toMatch(/min-\[744px\]:grid-cols-2/);
    expect(row.className).toMatch(/min-\[744px\]:gap-x-5/);
    expect(screen.getByTestId("dev-star-badge").className).toMatch(
      /min-\[1180px\]:ms-5/,
    );
  });

  it("keeps every em dash of the chapter off the start of a line", () => {
    const { container } = render(<OpenSourceSections />);
    const text = container.textContent ?? "";
    expect(text).toContain(
      "For Developers\u00a0— Hack on the Interesting Parts",
    );
    expect(text).not.toMatch(/ —/);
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
      screen.getByText(/cd apparule && docker compose up --build -d/),
    ).toBeInTheDocument();
    expect(screen.getByRole("tab", { name: "Helm" })).toBeInTheDocument();
    expect(screen.getByText("common")).toBeInTheDocument();
    expect(screen.getByText("segmentation")).toBeInTheDocument();
    expect(
      screen.getByRole("link", { name: /read the self-host guide/i }),
    ).toBeInTheDocument();
    expect(screen.getByTestId("architecture-diagram")).toBeInTheDocument();
  });

  it("holds the note, the ships chips and the guide link inside the code card, above the map", () => {
    render(<SelfHostSection />);
    const card = screen.getByTestId("selfhost-snippet");
    expect(within(card).getByText(SELF_HOST.note)).toBeInTheDocument();
    for (const name of SELF_HOST.ships)
      expect(
        within(card).getByText(name).closest("[data-display]"),
      ).not.toBeNull();
    expect(
      within(card).getByRole("link", { name: /read the self-host guide/i }),
    ).toBeInTheDocument();
    const grid = card.closest("[data-grid]")!;
    expect(grid).toHaveClass("ln-grid");
    // both across the content at every width: the map has the room for its wide layout on a desktop
    for (const cell of [card, screen.getByTestId("selfhost-map")]) {
      expect(cell).toHaveClass("col-span-full");
      expect(cell.className).not.toMatch(/col-\[/);
    }
  });

  it("the code card holds its contents at the card inset, the map is its own one card, the tab chips apart", () => {
    render(<SelfHostSection />);
    const code = screen.getByTestId("selfhost-snippet")
      .firstElementChild as HTMLElement;
    const map = screen.getByTestId("selfhost-map");
    expect(CARD_INSET).toBe("p-4 min-[360px]:p-6");
    expect(code).toHaveClass(CARD_INSET);
    // the architecture map draws its own card: its cell adds no second border or inset
    expect(map.className).not.toMatch(/\bborder\b|\bp-\d/);
    expect(within(map).getByTestId("architecture-frame").className).toMatch(
      /\bborder\b/,
    );
    expect(code.className).not.toMatch(/\b(px|pt|pb)-\d/);
    expect(screen.getByRole("tablist")).toHaveClass("gap-2");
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
      screen.getByText(/helm install apparule deploy\/helm/),
    ).toBeInTheDocument();
    await userEvent.keyboard("{Home}");
    expect(compose).toHaveAttribute("aria-selected", "true");
  });

  it("never wraps a command: each line keeps its spaces and the block scrolls sideways", () => {
    const { container } = render(<CodeSnippet tabs={SELF_HOST.tabs} />);
    const lines = container.querySelectorAll("[data-code-line]");
    expect(lines).toHaveLength(2);
    for (const line of lines) {
      expect(line).toHaveClass("whitespace-pre");
      expect(line.className).not.toMatch(/pre-wrap|overflow-wrap|break-/);
    }
    const region = screen.getByRole("region", {
      name: "Docker Compose commands",
    });
    expect(region).toHaveClass("overflow-x-auto");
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

  it("keeps every answer in the page, closed panels collapsed to 0fr and inert, in 200 ms or less", async () => {
    const { container } = render(<FaqSection />);
    const panels = [
      ...container.querySelectorAll<HTMLElement>("[data-faq-panel]"),
    ];
    expect(panels).toHaveLength(FAQ.items.length);
    expect(panels[0]).toHaveClass("grid-rows-[1fr]");
    expect(panels[0]).not.toHaveAttribute("inert");
    for (const panel of panels.slice(1)) {
      expect(panel).toHaveClass("grid-rows-[0fr]", "opacity-0");
      expect(panel).toHaveAttribute("inert");
    }
    for (const panel of panels) {
      expect(panel.className).toMatch(
        /transition-\[grid-template-rows,opacity\]/,
      );
      const ms = Number(/\bduration-(\d+)\b/.exec(panel.className)?.[1]);
      expect(ms).toBeGreaterThan(0);
      expect(ms).toBeLessThanOrEqual(200);
      expect(panel.className).toMatch(/motion-reduce:transition-none/);
    }
    await userEvent.click(
      screen.getByRole("button", { name: FAQ.items[2].question }),
    );
    expect(panels[2]).toHaveClass("grid-rows-[1fr]", "opacity-100");
    expect(panels[2]).not.toHaveAttribute("inert");
    expect(panels[0]).toHaveAttribute("inert");
  });

  it("caps every answer at the step measure, not 62ch of this face", () => {
    const { container } = render(<FaqSection />);
    const answers = container.querySelectorAll("[data-faq-panel] p");
    expect(answers).toHaveLength(FAQ.items.length);
    for (const answer of answers) {
      expect(answer).toHaveClass("max-w-[520px]");
      expect(answer.className).not.toMatch(/62ch/);
    }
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

  it("puts Join and Roadmap inside the one card, with the note under it", () => {
    render(<CommunitySection />);
    const card = screen.getByTestId("community-card");
    expect(
      within(card).getByRole("link", { name: "Join Discord" }),
    ).toHaveAttribute("data-variant", "primary");
    expect(
      within(card).getByRole("link", { name: "Roadmap →" }),
    ).toHaveAttribute("data-variant", "ghost");
    expect(card).toHaveClass("rounded-(--ln-radius-card)", "bg-ln-surface");
    // phones: both actions one box across the card, labels centred
    const roadmap = within(card).getByRole("link", { name: "Roadmap →" });
    expect(roadmap.className).not.toMatch(/max-\[744px\]/);
    expect(roadmap.className).not.toMatch(/justify-start/);
    expect(within(card).queryByText(COMMUNITY.note)).toBeNull();
    expect(card.nextElementSibling).toHaveTextContent(COMMUNITY.note);
  });
});

describe("FinalCallSection", () => {
  it("is a tint band with no box inside it", () => {
    render(<FinalCallSection />);
    const block = screen.getByTestId("final-call");
    expect(block.closest("section")).toHaveClass("bg-ln-accent-tint");
    expect(block.className).not.toMatch(/\b(bg-|rounded|border)/);
  });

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
