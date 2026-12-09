// The architecture map with WebGL: the scene is replaced by a recorder, so these tests cover the HTML on top of it:
// every block is a labelled, described, keyboard-reachable control, and hover, tap and Enter show its role.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import {
  act,
  fireEvent,
  render,
  screen,
  waitFor,
} from "@testing-library/react";
import userEvent from "@testing-library/user-event";

const scene = vi.hoisted(() => ({
  pickResult: null as string | null,
  create: vi.fn(),
  instance: {
    resize: vi.fn(),
    setLayout: vi.fn(),
    setTheme: vi.fn(),
    setHover: vi.fn(),
    setMotion: vi.fn(),
    setProgress: vi.fn(),
    frame: vi.fn(() => false),
    pick: vi.fn((): string | null => null),
    project: vi.fn(),
    iconTexturePx: vi.fn(() => 96),
    dispose: vi.fn(),
  },
}));

vi.mock("@/components/body-viewer/webgl", () => ({
  webglAvailable: () => true,
}));
vi.mock("./architecture/scene", () => ({
  readMapTheme: () => ({}),
  createMapScene: (...args: unknown[]) => scene.create(...args),
}));

import { ArchitectureDiagram } from "./ArchitectureDiagram";
import { GROUPS, NODES, ZONES, zoneOf } from "./architecture/services";

function stubBrowser(reduced: boolean) {
  vi.stubGlobal(
    "IntersectionObserver",
    class {
      constructor(private cb: (e: { isIntersecting: boolean }[]) => void) {}
      observe() {
        this.cb([{ isIntersecting: true }]);
      }
      unobserve() {}
      disconnect() {}
    },
  );
  vi.stubGlobal(
    "ResizeObserver",
    class {
      constructor(private cb: () => void) {}
      observe() {
        this.cb();
      }
      unobserve() {}
      disconnect() {}
    },
  );
  vi.stubGlobal("matchMedia", (query: string) => ({
    matches: reduced && query.includes("prefers-reduced-motion"),
    media: query,
    addEventListener: () => {},
    removeEventListener: () => {},
  }));
}

beforeEach(() => {
  Object.defineProperty(HTMLElement.prototype, "clientWidth", {
    configurable: true,
    get: () => 1198,
  });
  Object.defineProperty(HTMLElement.prototype, "clientHeight", {
    configurable: true,
    get: () => 560,
  });
  Object.values(scene.instance).forEach((fn) => fn.mockClear());
  scene.instance.project.mockImplementation(() => ({
    nodes: NODES.map((n, i) => ({
      id: n.id,
      x: 100 + i * 50,
      y: 200,
      top: 120,
      w: 120,
    })),
    groups: GROUPS.map((g, i) => ({ id: g.id, x: 100 + i * 200, y: 60 })),
    zones: ZONES.map((z, i) => ({ id: z.id, x: 20 + i * 300, y: 30 })),
    icon: 80,
  }));
  scene.create.mockReset();
  scene.create.mockImplementation(() => scene.instance);
  stubBrowser(false);
});

afterEach(() => {
  vi.unstubAllGlobals();
  delete (HTMLElement.prototype as { clientWidth?: number }).clientWidth;
  delete (HTMLElement.prototype as { clientHeight?: number }).clientHeight;
});

async function ready() {
  render(<ArchitectureDiagram />);
  await waitFor(() =>
    expect(screen.getByTestId("architecture-diagram")).toHaveAttribute(
      "data-status",
      "ready",
    ),
  );
}

describe("ArchitectureDiagram with WebGL", () => {
  it("draws the scene in the wide layout and gives every block a name and a description", async () => {
    await ready();
    expect(scene.instance.setLayout).toHaveBeenCalled();
    expect(screen.getByTestId("architecture-diagram")).toHaveAttribute(
      "data-layout",
      "wide",
    );
    const list = screen.getByRole("list", { name: "Architecture services" });
    const buttons = list.querySelectorAll("button");
    expect(buttons).toHaveLength(NODES.length);
    for (const node of NODES) {
      const button = screen.getByRole("button", { name: node.label });
      const describedBy = button.getAttribute("aria-describedby");
      expect(describedBy).toBeTruthy();
      const description = document.getElementById(describedBy!);
      expect(description).toHaveTextContent(node.role);
      expect(description).toHaveTextContent(zoneOf(node.group).label);
      expect(button).toHaveAttribute("data-icon", node.icon);
    }
  });

  it("names the three zones and the groups inside the Cloud on the map", async () => {
    await ready();
    const root = screen.getByTestId("architecture-diagram");
    for (const zone of ZONES)
      expect(root.querySelector(`[data-zone="${zone.id}"]`)).toHaveTextContent(
        zone.label,
      );
    for (const label of ["API and Gateway", "Data and Events", "Workers"])
      expect(screen.getByText(label)).toBeInTheDocument();
  });

  it("shows the tile's illustration in its card, in both themes", async () => {
    await ready();
    const user = userEvent.setup();
    await user.hover(screen.getByRole("button", { name: "Postgres" }));
    const card = screen.getByTestId("architecture-card");
    await waitFor(() => expect(card).toHaveTextContent("system of record"));
    const images = card.querySelectorAll("img");
    expect([...images].map((i) => i.getAttribute("src"))).toEqual([
      "/landing/architecture/icons/database.svg",
      "/landing/architecture/icons/database-dark.svg",
    ]);
  });

  it("keeps the connections as text for a screen reader", async () => {
    await ready();
    const links = screen.getByRole("list", { name: "Connections" });
    expect(links.className).toContain("sr-only");
    expect(links.querySelectorAll("li").length).toBeGreaterThan(10);
  });

  it("shows a block's role on hover and hides it when the pointer leaves", async () => {
    await ready();
    const user = userEvent.setup();
    const common = screen.getByRole("button", { name: "api/common" });
    await user.hover(common);
    const card = screen.getByTestId("architecture-card");
    await waitFor(() =>
      expect(card).toHaveTextContent(
        "The whole product API: auth, social, orders; authorizes every upload and stores every decision.",
      ),
    );
    expect(scene.instance.setHover).toHaveBeenCalledWith("common");
    await user.unhover(common);
    await waitFor(() => expect(card).toHaveAttribute("aria-hidden", "true"));
    expect(scene.instance.setHover).toHaveBeenLastCalledWith(null);
  });

  it("pins the card with Enter, keeps it while focus moves, and closes it with Escape", async () => {
    await ready();
    const user = userEvent.setup();
    await user.tab();
    const first = document.activeElement as HTMLElement;
    expect(first.tagName).toBe("BUTTON");
    expect(first).toHaveAttribute("aria-expanded", "false");
    await user.keyboard("{Enter}");
    expect(first).toHaveAttribute("aria-expanded", "true");
    const card = screen.getByTestId("architecture-card");
    expect(card).not.toHaveAttribute("aria-hidden");
    expect(card.getAttribute("aria-label")).toMatch(/details$/);
    await user.keyboard("{Escape}");
    expect(first).toHaveAttribute("aria-expanded", "false");
    expect(card).toHaveAttribute("aria-hidden", "true");
  });

  it("pins a block the scene reports under a tap, and clears it on a tap on empty stage", async () => {
    await ready();
    const canvas = screen.getByTestId("architecture-canvas");
    scene.instance.pick.mockReturnValue("kafka");
    fireEvent.click(canvas, { clientX: 300, clientY: 200 });
    await waitFor(() =>
      expect(screen.getByTestId("architecture-card")).toHaveTextContent(
        "The shared bus",
      ),
    );
    expect(screen.getByRole("button", { name: "Kafka" })).toHaveAttribute(
      "aria-expanded",
      "true",
    );
    scene.instance.pick.mockReturnValue(null);
    fireEvent.click(canvas, { clientX: 5, clientY: 5 });
    await waitFor(() =>
      expect(screen.getByRole("button", { name: "Kafka" })).toHaveAttribute(
        "aria-expanded",
        "false",
      ),
    );
  });

  it("pins a tile when the browser hands a tap on its name to the canvas", async () => {
    await ready();
    const canvas = screen.getByTestId("architecture-canvas");
    const name = screen.getByRole("button", { name: "Redis" });
    name.getBoundingClientRect = () =>
      ({ left: 400, right: 450, top: 300, bottom: 328 }) as DOMRect;
    scene.instance.pick.mockReturnValue(null);
    fireEvent.click(canvas, { clientX: 420, clientY: 310 });
    await waitFor(() => expect(name).toHaveAttribute("aria-expanded", "true"));
  });

  it("places names by the translate property, so the pressed scale shrinks them in place and a move is no layout shift", async () => {
    await ready();
    const name = screen.getByRole("button", { name: "Kafka" });
    await waitFor(() =>
      expect(name.style.translate).toMatch(
        /^calc\(-50% \+ [\d.]+px\) [\d.]+px$/,
      ),
    );
    expect(name.style.transform).toBe("");
    expect(name.style.left).toBe("");
  });

  it("makes every block a pointer-cursor control with the landing's focus ring and hover and pressed states", async () => {
    await ready();
    for (const node of NODES) {
      const cls = screen.getByRole("button", { name: node.label }).className;
      expect(cls).toContain("cursor-pointer");
      expect(cls).toContain("truncate");
      expect(cls).toContain("hover:bg-ln-accent-tint");
      expect(cls).toContain("active:bg-ln-pressed");
      expect(cls).toContain("focus-visible:outline-2");
    }
  });

  it("runs the flow with motion, and draws a still with Reduce Motion", async () => {
    await ready();
    expect(scene.create.mock.calls[0][1]).toMatchObject({ motion: true });
    document.body.innerHTML = "";
    scene.create.mockClear();
    stubBrowser(true);
    await ready();
    expect(scene.create.mock.calls[0][1]).toMatchObject({ motion: false });
  });

  it("releases the scene on unmount", async () => {
    const { unmount } = render(<ArchitectureDiagram />);
    await waitFor(() => expect(scene.instance.setLayout).toHaveBeenCalled());
    act(() => unmount());
    expect(scene.instance.dispose).toHaveBeenCalled();
  });

  it("falls back to the lists when the scene cannot start", async () => {
    scene.create.mockImplementation(() => {
      throw new Error("no context");
    });
    render(<ArchitectureDiagram />);
    await waitFor(() =>
      expect(screen.getByTestId("architecture-diagram")).toHaveAttribute(
        "data-status",
        "unavailable",
      ),
    );
    expect(
      screen.getByRole("heading", { name: "Workers" }),
    ).toBeInTheDocument();
  });
});
