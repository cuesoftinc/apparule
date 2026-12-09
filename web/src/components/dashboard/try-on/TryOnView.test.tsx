import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ApiError } from "@/lib/api";
import { fixturePost } from "@/components/ui/fixtures";
import type { FitAnswer } from "@/models";

vi.mock("next/navigation", () => ({
  useRouter: () => ({ push: vi.fn(), back: vi.fn(), replace: vi.fn() }),
}));

const repo = vi.hoisted(() => ({
  look: vi.fn(),
  fit: vi.fn(),
  saveChoice: vi.fn(),
  render: vi.fn(),
  deleteRender: vi.fn(),
  setConsent: vi.fn(),
}));
vi.mock("@/models/repositories/try-on-repo", async (orig) => ({
  ...(await orig<typeof import("@/models/repositories/try-on-repo")>()),
  tryOnRepo: repo,
}));
vi.mock("@/models/repositories/posts-repo", () => ({
  postsRepo: { get: vi.fn(async () => fixturePost) },
}));
const stage = vi.hoisted(() => vi.fn());
vi.mock("./TryOnBodyStage", () => ({
  TryOnBodyStage: (props: Record<string, unknown>) => {
    stage(props);
    return <div data-testid="stage-stub" />;
  },
}));
const sheet = vi.hoisted(() => vi.fn());
vi.mock("@/components/dashboard/feed/RequestStepperSheet", () => ({
  RequestStepperSheet: (props: Record<string, unknown>) => {
    sheet(props);
    return props.post ? <div data-testid="stepper-open" /> : null;
  },
}));

import { parseLook } from "@/models/repositories/try-on-repo";
import { TryOnView } from "./TryOnView";
import { TryOnSkeleton } from "./TryOnSkeleton";

const GARMENT = {
  status: "ready" as "ready" | "processing" | "failed" | "queued",
  kind: "post" as const,
  glb_url: "/g.glb",
  preview_url: null,
  wearer: null,
  base_colour: "#C9A14A",
};
const look = (garment: Partial<typeof GARMENT> | null, extra = {}) =>
  parseLook({
    post_id: "p1",
    title: "Ankara Gown",
    designer: { username: "amara", display_name: "Amara Designs" },
    city: "Lagos",
    price: { amount_minor: 4_500_000, currency: "NGN" },
    garment_3d: garment ? { ...GARMENT, ...garment } : null,
    ...extra,
  });
const FIT_READY: FitAnswer = {
  status: "ready",
  glb_url: "/fit.glb",
  body_included: true,
};

const slots = (root: HTMLElement) =>
  [...root.querySelectorAll("[data-slot]")].map((n) =>
    n.getAttribute("data-slot"),
  );

beforeEach(() => {
  vi.clearAllMocks();
  repo.saveChoice.mockResolvedValue({});
  // This file is the 3D screen: no pictures made here (the Photo tab has its own file).
  repo.render.mockRejectedValue(
    new ApiError("capability_unavailable", "off", 503),
  );
});

describe("TryOnView", () => {
  it("shows the loading skeleton, then the 3D stage with the body glb", async () => {
    repo.look.mockResolvedValue(look({}));
    repo.fit.mockResolvedValue(FIT_READY);
    render(<TryOnView postId="p1" />);
    expect(screen.getByTestId("try-on-loading")).toBeInTheDocument();
    expect(await screen.findByTestId("stage-stub")).toBeInTheDocument();
    expect(stage.mock.calls.at(-1)![0]).toMatchObject({
      glbUrl: "/fit.glb",
      garment: { colour: null },
    });
    expect(
      screen.getByRole("heading", { name: "Ankara Gown" }),
    ).toBeInTheDocument();
  });

  it("skeleton and loaded screen have the same parts in the same order (R35)", async () => {
    repo.look.mockResolvedValue(look({}));
    repo.fit.mockResolvedValue(FIT_READY);
    const utils = render(<TryOnSkeleton tabs={false} />);
    const expected = slots(utils.container);
    utils.unmount();
    const { container } = render(<TryOnView postId="p1" />);
    await screen.findByTestId("stage-stub");
    expect(slots(container)).toEqual(expected);
    expect(expected).toEqual([
      "stage",
      "controls",
      "title",
      "fabric",
      "colour",
      "order",
    ]);
  });

  it("says 'Fitting to your body' while the fit answers 202, then shows the stage", async () => {
    repo.look.mockResolvedValue(look({}));
    repo.fit
      .mockResolvedValueOnce({ status: "processing" })
      .mockResolvedValue(FIT_READY);
    render(<TryOnView postId="p1" />);
    expect(await screen.findByText("Fitting to your body")).toBeInTheDocument();
    expect(screen.getByTestId("try-on-loading")).toBeInTheDocument();
  });

  it("links to the vault when there are no measurements", async () => {
    repo.look.mockResolvedValue(look({}));
    repo.fit.mockRejectedValue(new ApiError("no_measurements", "x", 409));
    render(<TryOnView postId="p1" />);
    const link = await screen.findByRole("link", { name: "Take Measurements" });
    expect(link).toHaveAttribute("href", "/dashboard/vault?capture=1");
    expect(screen.getByRole("link", { name: "View Post" })).toBeInTheDocument();
  });

  it("tells a failed or missing garment plainly and never strands the shopper", async () => {
    repo.look.mockResolvedValue(look({ status: "failed" }));
    const { unmount } = render(<TryOnView postId="p1" />);
    expect(await screen.findByText("Try On Isn't Ready")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "View Post" })).toHaveAttribute(
      "href",
      "/p/p1",
    );
    expect(repo.fit).not.toHaveBeenCalled();
    unmount();
    repo.look.mockResolvedValue(look(null));
    render(<TryOnView postId="p1" />);
    expect(await screen.findByText("Try On Isn't Ready")).toBeInTheDocument();
  });

  it("waits with a message while the garment is being made", async () => {
    repo.look.mockResolvedValue(look({ status: "processing" }));
    render(<TryOnView postId="p1" />);
    expect(await screen.findByText("Making the 3D Dress")).toBeInTheDocument();
  });

  it("offers Try Again after a failed fit", async () => {
    repo.look.mockResolvedValue(look({}));
    repo.fit.mockRejectedValueOnce(new ApiError("internal", "x", 500));
    repo.fit.mockResolvedValue(FIT_READY);
    render(<TryOnView postId="p1" />);
    await userEvent.click(
      await screen.findByRole("button", { name: "Try Again" }),
    );
    expect(await screen.findByTestId("stage-stub")).toBeInTheDocument();
  });

  it("switches colour and fabric without reloading, and saves the designer's own", async () => {
    repo.look.mockResolvedValue(
      look(
        {},
        {
          fabrics: [
            { id: "ank", name: "Ankara" },
            { id: "sat", name: "Satin" },
          ],
          colours: [{ id: "rose", name: "Rose", tone: "rose" }],
        },
      ),
    );
    repo.fit.mockResolvedValue(FIT_READY);
    render(<TryOnView postId="p1" />);
    await screen.findByTestId("stage-stub");
    const picks = screen.getByRole("radiogroup", { name: "Colour" });
    expect(
      within(picks)
        .getAllByRole("radio")
        .map((r) => r.getAttribute("aria-label")),
    ).toEqual(["Original", "Rose"]);
    await userEvent.click(within(picks).getByRole("radio", { name: "Rose" }));
    expect(stage.mock.calls.at(-1)![0].garment.colour).toMatch(/^#/);
    await waitFor(() =>
      expect(repo.saveChoice).toHaveBeenCalledWith("p1", {
        fabric_id: "ank",
        colour_id: "rose",
      }),
    );
    expect(repo.look).toHaveBeenCalledTimes(1);
    expect(repo.fit).toHaveBeenCalledTimes(1);
  });

  it("Order This opens the request flow carrying the fabric and colour", async () => {
    repo.look.mockResolvedValue(look({}));
    repo.fit.mockResolvedValue(FIT_READY);
    render(<TryOnView postId="p1" />);
    await userEvent.click(await screen.findByTestId("order-this"));
    expect(await screen.findByTestId("stepper-open")).toBeInTheDocument();
    expect(sheet.mock.calls.at(-1)![0]).toMatchObject({
      post: expect.objectContaining({ id: fixturePost.id }),
      choice: {
        fabric: { id: null, name: "Plain Cotton" },
        colour: { id: null, name: "Original", hex: "#C9A14A" },
      },
    });
  });
});
