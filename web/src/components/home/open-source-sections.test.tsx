// The open-source sections appended after the landing on the open-source edition (ruling C75).
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import {
  setAnalyticsTransport,
  type AnalyticsEvent,
} from "@/controllers/use-analytics";

const push = vi.fn();
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push }),
}));

const stars = vi.fn<() => Promise<number | null>>(() => Promise.resolve(null));
vi.mock("@/models/repositories/github-repo", async (importOriginal) => {
  const original =
    await importOriginal<typeof import("@/models/repositories/github-repo")>();
  return {
    ...original,
    githubRepo: { stars: () => stars() },
  };
});

import { ArchitectureDiagram } from "./ArchitectureDiagram";
import { CommunitySection } from "./CommunitySection";
import { DevelopersSection } from "./DevelopersSection";
import { FaqSection } from "./FaqSection";
import { FinalCtaBand } from "./FinalCtaBand";
import { OpenSourceSections } from "./OpenSourceSections";
import { SelfHostSection } from "./SelfHostSection";

let events: AnalyticsEvent[] = [];

beforeEach(() => {
  events = [];
  setAnalyticsTransport({ send: (e) => events.push(e) });
  push.mockClear();
  window.location.hash = "";
});

afterEach(() => setAnalyticsTransport(null));

const names = () => events.map((e) => e.name);

describe("OpenSourceSections", () => {
  it("renders the five sections in the earlier home's order, each on its anchor", () => {
    const { container } = render(<OpenSourceSections />);
    const wrapper = container.firstElementChild!;
    expect(wrapper).toHaveAttribute("data-testid", "open-source-sections");
    const sections = [...wrapper.children].map((s) => s.getAttribute("id"));
    expect(sections).toEqual([
      "developers",
      "self-host",
      "faq",
      "community",
      null,
    ]);
    expect(
      screen.getByRole("heading", {
        name: "Get measured once. Dress like it was always made for you.",
      }),
    ).toBeInTheDocument();
  });

  it("restores the app ground, text and font that the landing scope replaces", () => {
    const { container } = render(<OpenSourceSections />);
    expect(container.firstElementChild).toHaveClass(
      "bg-bg",
      "text-text",
      "font-sans",
    );
  });
});

describe("SelfHostSection (A7c)", () => {
  it("renders pitch, tabbed snippet, what-ships and the docs link", () => {
    render(<SelfHostSection />);
    expect(screen.getByText("Self-host — own your data")).toBeInTheDocument();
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
  });

  it("fires self_host_click on the docs handoff", () => {
    render(<SelfHostSection />);
    const link = screen.getByRole("link", {
      name: /read the self-host guide/i,
    });
    link.addEventListener("click", (e) => e.preventDefault());
    link.click();
    expect(names()).toContain("self_host_click");
  });
});

describe("ArchitectureDiagram (A7)", () => {
  it("names every service tier of the mini-diagram", () => {
    render(<ArchitectureDiagram />);
    for (const label of [
      "Flutter app",
      "Next.js web",
      "Go API · api/common",
      "Python CV · MediaPipe + SMPL",
      "Postgres",
      "S3 media",
    ]) {
      expect(screen.getByText(label)).toBeInTheDocument();
    }
  });
});

describe("CommunitySection (A8)", () => {
  it("renders the Discord card with the neutral member line (no invented count)", () => {
    render(<CommunitySection />);
    expect(screen.getByText("Join the apparule Discord")).toBeInTheDocument();
    expect(screen.getByTestId("member-badge")).not.toHaveTextContent("members");
    expect(screen.getByRole("link", { name: "Roadmap →" })).toBeInTheDocument();
    expect(
      screen.getByText("An open-source product by CueLABS™"),
    ).toBeInTheDocument();
  });
});

describe("FaqSection (A9b)", () => {
  it("keeps the first row expanded by default, one open at a time", async () => {
    render(<FaqSection />);
    const first = screen.getByRole("button", {
      name: "How accurate are camera measurements?",
    });
    expect(first).toHaveAttribute("aria-expanded", "true");

    const second = screen.getByRole("button", {
      name: "What happens to my photos?",
    });
    await userEvent.click(second);
    expect(second).toHaveAttribute("aria-expanded", "true");
    expect(first).toHaveAttribute("aria-expanded", "false");
    expect(names()).toContain("faq_open");
  });

  it("renders all five product questions with honest answers", () => {
    render(<FaqSection />);
    expect(
      screen.getByText(/±0.8 in of a professional tape measure/),
    ).toBeInTheDocument();
    for (const q of [
      "How accurate are camera measurements?",
      "What happens to my photos?",
      "How do payments and escrow work?",
      "What do I need to self-host?",
      "What license is Apparule under?",
    ]) {
      expect(screen.getByText(q)).toBeInTheDocument();
    }
  });

  it("deep-links open the matching row (#faq-n)", async () => {
    window.location.hash = "#faq-4";
    render(<FaqSection />);
    const linked = await screen.findByRole("button", {
      name: "What do I need to self-host?",
    });
    expect(linked).toHaveAttribute("aria-expanded", "true");
  });
});

describe("FinalCtaBand (A9c)", () => {
  it("repeats the CTA pair with the MIT microcopy and fires the events", async () => {
    render(<FinalCtaBand />);
    expect(
      screen.getByText(
        "Get measured once. Dress like it was always made for you.",
      ),
    ).toBeInTheDocument();
    expect(
      screen.getByText("Open-source · MIT licensed · Self-host in one line"),
    ).toBeInTheDocument();

    await userEvent.click(
      screen.getAllByRole("button", { name: "Try Cloud" })[0],
    );
    expect(names()).toContain("try_cloud_click");
    expect(push).toHaveBeenCalledWith("/signin");

    await userEvent.click(screen.getByRole("button", { name: "Self Host" }));
    expect(names()).toContain("self_host_click");
  });
});

describe("DevelopersSection (A7b)", () => {
  it("renders the three interesting-problem cards and the contribute links", () => {
    render(<DevelopersSection />);
    expect(screen.getAllByTestId("dev-topic-card")).toHaveLength(3);
    expect(screen.getByText("MediaPipe pose QC")).toBeInTheDocument();
    expect(screen.getByText("SMPL body modeling")).toBeInTheDocument();
    expect(screen.getByText("Escrow order lifecycle")).toBeInTheDocument();
    expect(screen.getByTestId("dev-star-badge")).toHaveTextContent(
      "Star on GitHub",
    );
  });

  it("holds the star count's room before the count arrives, so the row wraps the same way after", () => {
    render(<DevelopersSection />);
    const slot = screen.getByTestId("dev-star-count");
    expect(slot).toBeEmptyDOMElement();
    expect(slot).toHaveClass("min-w-[6ch]");
  });

  it("fires github_click / contribute_click on the links", async () => {
    render(<DevelopersSection />);
    const link = screen.getByRole("link", { name: /good first issues/i });
    link.addEventListener("click", (e) => e.preventDefault());
    await userEvent.click(link);
    expect(names()).toContain("github_click");
    expect(names()).toContain("contribute_click");
  });
});
