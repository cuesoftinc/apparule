// The home page's edition split (ruling C75): one landing, the open-source sections only on the open-source edition.
import { afterEach, describe, expect, it, vi } from "vitest";
import { render, screen, within } from "@testing-library/react";
import { FOOTER, NAV_LINKS } from "@/components/landing/landing-content";
import {
  OPEN_SOURCE_FOOTER_COLUMN,
  OPEN_SOURCE_NAV_LINKS,
} from "@/components/landing/open-source-links";
import HomePage from "./page";

vi.mock("next/navigation", () => ({ useRouter: () => ({ push: vi.fn() }) }));
vi.mock("@/models/repositories/github-repo", async (importOriginal) => {
  const original =
    await importOriginal<typeof import("@/models/repositories/github-repo")>();
  return { ...original, githubRepo: { stars: () => Promise.resolve(null) } };
});
vi.mock("@/components/home/FashionCalendar", () => ({
  FashionCalendar: () => (
    <section id="fashion-weeks" aria-label="Fashion weeks" />
  ),
}));

afterEach(() => vi.unstubAllEnvs());

const LANDING_IDS = [
  "top",
  "marketplace",
  "how-it-works",
  "scenes",
  "designers",
  "fashion-weeks",
  "trust",
  "get-the-app",
];
const OPEN_SOURCE_IDS = ["developers", "self-host", "faq", "community"];

const mainSectionIds = (container: HTMLElement) =>
  [...container.querySelectorAll("main > section")].map((s) => s.id);

describe("HomePage editions", () => {
  it("open-source: the landing, then the open-source sections, inside main", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    const { container } = render(<HomePage />);
    expect(screen.getAllByRole("heading", { level: 1 })).toHaveLength(1);
    const wrapper = container.querySelector(
      "main > [data-testid='open-source-sections']",
    )!;
    expect(wrapper).not.toBeNull();
    expect(mainSectionIds(container)).toEqual(LANDING_IDS);
    const last = container.querySelector("main")!.lastElementChild;
    expect(last).toBe(wrapper);
    const ids = [...wrapper.querySelectorAll("section[id]")].map((s) => s.id);
    expect(ids).toEqual(OPEN_SOURCE_IDS);
  });

  it("commercial: the landing alone, no open-source section", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "commercial");
    const { container } = render(<HomePage />);
    expect(mainSectionIds(container)).toEqual(LANDING_IDS);
    expect(screen.queryByTestId("open-source-sections")).toBeNull();
    for (const id of OPEN_SOURCE_IDS)
      expect(container.querySelector(`#${id}`), id).toBeNull();
  });

  it("unset means commercial", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", undefined);
    const { container } = render(<HomePage />);
    expect(screen.queryByTestId("open-source-sections")).toBeNull();
    expect(container.querySelector("#self-host")).toBeNull();
    expect(mainSectionIds(container)).toEqual(LANDING_IDS);
  });

  it("open-source: nav and footer link to the open-source anchors, and each lands on a section", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    const { container } = render(<HomePage />);
    const nav = screen.getByRole("navigation", { name: "Home" });
    for (const link of OPEN_SOURCE_NAV_LINKS) {
      expect(
        within(nav).getByRole("link", { name: link.label }),
      ).toHaveAttribute("href", link.href);
    }
    const footer = screen.getByRole("contentinfo");
    const column = within(footer).getByRole("navigation", {
      name: OPEN_SOURCE_FOOTER_COLUMN.heading,
    });
    expect(
      within(column)
        .getAllByRole("link")
        .map((a) => a.getAttribute("href")),
    ).toEqual(OPEN_SOURCE_FOOTER_COLUMN.links.map((l) => l.href));
    for (const link of OPEN_SOURCE_FOOTER_COLUMN.links)
      expect(container.querySelector(link.href), link.href).not.toBeNull();
    for (const link of NAV_LINKS)
      expect(
        within(nav).getByRole("link", { name: link.label }),
      ).toBeInTheDocument();
  });

  it("commercial: nav and footer carry no open-source link", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", undefined);
    const { container } = render(<HomePage />);
    const nav = screen.getByRole("navigation", { name: "Home" });
    expect(within(nav).getAllByRole("link")).toHaveLength(NAV_LINKS.length + 2);
    const footer = screen.getByRole("contentinfo");
    expect(
      within(footer).queryByRole("navigation", {
        name: OPEN_SOURCE_FOOTER_COLUMN.heading,
      }),
    ).toBeNull();
    for (const column of FOOTER.columns)
      expect(
        within(footer).getByRole("navigation", { name: column.heading }),
      ).toBeInTheDocument();
    for (const link of OPEN_SOURCE_NAV_LINKS)
      expect(
        container.querySelector(`a[href="${link.href}"]`),
        link.href,
      ).toBeNull();
  });
});
