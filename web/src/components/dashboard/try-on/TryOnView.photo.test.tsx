import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ApiError } from "@/lib/api";
import { fixturePost } from "@/components/ui/fixtures";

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
vi.mock("./TryOnBodyStage", () => ({
  TryOnBodyStage: () => <div data-testid="stage-stub" />,
}));
vi.mock("@/components/dashboard/feed/RequestStepperSheet", () => ({
  RequestStepperSheet: () => null,
}));

import { parseLook } from "@/models/repositories/try-on-repo";
import { TryOnView } from "./TryOnView";
import { TryOnSkeleton } from "./TryOnSkeleton";

const look = (extra = {}) =>
  parseLook({
    post_id: "p1",
    title: "Ankara Gown",
    designer: { username: "amara", display_name: "Amara Designs" },
    city: "Lagos",
    price: { amount_minor: 4_500_000, currency: "NGN" },
    garment_3d: {
      status: "ready",
      kind: "post",
      glb_url: "/g.glb",
      preview_url: null,
      wearer: null,
      base_colour: "#C9A14A",
    },
    ...extra,
  });
const READY = {
  status: "ready",
  image_url: "https://signed.example/a.jpg",
  person_kind: "photo",
};
const FIT = { status: "ready", glb_url: "/fit.glb", body_included: true };

const slots = (root: HTMLElement) =>
  [...root.querySelectorAll("[data-slot]")].map((n) =>
    n.getAttribute("data-slot"),
  );

beforeEach(() => {
  vi.clearAllMocks();
  repo.look.mockResolvedValue(look());
  repo.fit.mockResolvedValue(FIT);
  repo.render.mockResolvedValue(READY);
  repo.saveChoice.mockResolvedValue({});
});

describe("TryOnView, Photo and 3D (R59)", () => {
  it("opens on the Photo tab with the picture, and Order This beside it", async () => {
    render(<TryOnView postId="p1" />);
    expect(
      await screen.findByTestId("try-on-photo-picture"),
    ).toBeInTheDocument();
    expect(screen.getByRole("tab", { name: "Photo" })).toHaveAttribute(
      "aria-selected",
      "true",
    );
    expect(screen.getByRole("tab", { name: "3D" })).toHaveAttribute(
      "aria-selected",
      "false",
    );
    expect(screen.getByTestId("order-this")).toBeInTheDocument();
    expect(screen.queryByTestId("stage-stub")).toBeNull();
  });

  it("the 3D tab is the existing stage, one tap away", async () => {
    render(<TryOnView postId="p1" />);
    await screen.findByTestId("try-on-photo-picture");
    await userEvent.click(screen.getByRole("tab", { name: "3D" }));
    expect(await screen.findByTestId("stage-stub")).toBeInTheDocument();
    expect(screen.queryByTestId("try-on-photo-picture")).toBeNull();
  });

  it("the loading skeleton has the loaded screen's parts in the same order", async () => {
    const utils = render(<TryOnSkeleton />);
    const expected = slots(utils.container);
    utils.unmount();
    const { container } = render(<TryOnView postId="p1" />);
    await screen.findByTestId("try-on-photo-picture");
    expect(slots(container)).toEqual(expected);
    expect(expected).toEqual([
      "stage",
      "tabs",
      "panel",
      "controls",
      "title",
      "fabric",
      "colour",
      "order",
    ]);
  });

  it("shows the previous picture at once from the look, without asking again", async () => {
    repo.look.mockResolvedValue(
      look({
        render: { status: "ready", image_url: "/old.jpg", person_kind: "body" },
      }),
    );
    render(<TryOnView postId="p1" />);
    expect(await screen.findByTestId("try-on-photo-picture")).toHaveAttribute(
      "src",
      "/old.jpg",
    );
    expect(repo.render).not.toHaveBeenCalled();
  });

  it("a colour pick asks again with its id after 600 ms; the old picture stays dimmed meanwhile", async () => {
    repo.look.mockResolvedValue(
      look({
        fabrics: [{ id: "ank", name: "Ankara" }],
        colours: [{ id: "rose", name: "Rose", tone: "rose" }],
      }),
    );
    render(<TryOnView postId="p1" />);
    await screen.findByTestId("try-on-photo-picture");
    expect(repo.render).toHaveBeenCalledTimes(1);
    expect(repo.render.mock.calls[0]![1]).toEqual({
      fabric_id: "ank",
      colour_id: null,
    });
    repo.render.mockImplementation(() => new Promise(() => undefined));
    await userEvent.click(screen.getByRole("radio", { name: "Rose" }));
    expect(repo.render).toHaveBeenCalledTimes(1);
    await waitFor(() => expect(repo.render).toHaveBeenCalledTimes(2), {
      timeout: 2_000,
    });
    expect(repo.render.mock.calls[1]![1]).toEqual({
      fabric_id: "ank",
      colour_id: "rose",
    });
    expect(await screen.findByText("Rendering…")).toBeInTheDocument();
    expect(screen.getByTestId("try-on-photo-previous")).toHaveAttribute(
      "src",
      READY.image_url,
    );
  });

  it("picks in the 3D tab retint live and ask for no picture until Photo is back", async () => {
    repo.look.mockResolvedValue(
      look({ colours: [{ id: "rose", name: "Rose", tone: "rose" }] }),
    );
    render(<TryOnView postId="p1" />);
    await screen.findByTestId("try-on-photo-picture");
    await userEvent.click(screen.getByRole("tab", { name: "3D" }));
    await userEvent.click(await screen.findByRole("radio", { name: "Rose" }));
    await new Promise((r) => setTimeout(r, 800));
    expect(repo.render).toHaveBeenCalledTimes(1);
    await userEvent.click(screen.getByRole("tab", { name: "Photo" }));
    await waitFor(() => expect(repo.render).toHaveBeenCalledTimes(2));
    expect(repo.render.mock.calls[1]![1]).toMatchObject({ colour_id: "rose" });
  });

  it("falls back to the 3D screen alone where pictures are off", async () => {
    repo.render.mockRejectedValue(
      new ApiError("capability_unavailable", "off", 503),
    );
    render(<TryOnView postId="p1" />);
    expect(await screen.findByTestId("stage-stub")).toBeInTheDocument();
    expect(screen.queryByRole("tab")).toBeNull();
  });

  it("hands off to the vault when there is no photo and no body, and still lets 3D be opened", async () => {
    repo.render.mockRejectedValue(new ApiError("no_person", "x", 409));
    render(<TryOnView postId="p1" />);
    expect(
      await screen.findByRole("link", { name: "Take Measurements" }),
    ).toHaveAttribute("href", "/dashboard/vault?capture=1");
    await userEvent.click(screen.getByRole("tab", { name: "3D" }));
    expect(await screen.findByTestId("stage-stub")).toBeInTheDocument();
  });

  it("asks consent, Allow then makes the picture", async () => {
    repo.render
      .mockRejectedValueOnce(new ApiError("consent_required", "x", 409))
      .mockResolvedValue(READY);
    repo.setConsent.mockResolvedValue({ try_on_photo_consent: true });
    render(<TryOnView postId="p1" />);
    await userEvent.click(await screen.findByRole("button", { name: "Allow" }));
    expect(repo.setConsent).toHaveBeenCalledWith(true);
    expect(
      await screen.findByTestId("try-on-photo-picture"),
    ).toBeInTheDocument();
  });

  it("a 429 says to try again in a few minutes and Try Again recovers", async () => {
    repo.render
      .mockRejectedValueOnce(new ApiError("rate_limited", "x", 429))
      .mockResolvedValue(READY);
    render(<TryOnView postId="p1" />);
    expect(
      await screen.findByText("Try again in a few minutes."),
    ).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(
      await screen.findByTestId("try-on-photo-picture"),
    ).toBeInTheDocument();
  });

  it("deletes the picture after a confirm", async () => {
    repo.deleteRender.mockResolvedValue(undefined);
    render(<TryOnView postId="p1" />);
    await userEvent.click(
      await screen.findByRole("button", { name: "Delete This Picture" }),
    );
    await userEvent.click(
      await screen.findByRole("button", { name: "Delete" }),
    );
    expect(await screen.findByText("Picture Deleted")).toBeInTheDocument();
    expect(repo.deleteRender).toHaveBeenCalledWith("p1");
  });
});
