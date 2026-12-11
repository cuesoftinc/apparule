// R60: the Measure tab's body panel shows a photo-realistic portrait first and
// the 3D body one tap away; without a front photo, or where pictures are off,
// it stays the 3D body alone.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ApiError } from "@/lib/api";

vi.mock("@/components/body-viewer/Body3D", () => ({
  Body3D: () => <div data-testid="body3d-stub" />,
}));
const portrait = vi.hoisted(() => ({
  latest: vi.fn(),
  render: vi.fn(),
  remove: vi.fn(),
}));
vi.mock("@/models/repositories/portrait-repo", () => ({
  portraitRepo: portrait,
}));
const consent = vi.hoisted(() => ({ setConsent: vi.fn() }));
vi.mock("@/models/repositories/try-on-repo", async (orig) => ({
  ...(await orig<typeof import("@/models/repositories/try-on-repo")>()),
  tryOnRepo: consent,
}));

import { BodyPanel, PORTRAIT_COPY, type BodyPanelProps } from "./BodyPanel";

const READY = {
  status: "ready" as const,
  image_url: "https://signed.example/portrait.jpg",
  person_kind: "photo" as const,
};

function setup(over: Partial<BodyPanelProps> = {}) {
  const props: BodyPanelProps = {
    accountName: "Kiki Adeyemi",
    avatarSrc: null,
    freshness: "fresh",
    measuredLabel: "Measured 12 days ago",
    built: { valuesCm: { waist: 73.7 }, heightCm: 172.7, photoCount: 2 },
    system: "imperial",
    onRetake: vi.fn(),
    onEditHeight: vi.fn(),
    portrait: true,
    previewSlot: <div data-testid="slot-3d" />,
    ...over,
  };
  return { props, ...render(<BodyPanel {...props} />) };
}

beforeEach(() => {
  vi.clearAllMocks();
  portrait.latest.mockResolvedValue(null);
  portrait.render.mockResolvedValue(READY);
  portrait.remove.mockResolvedValue(undefined);
  consent.setConsent.mockResolvedValue({ try_on_photo_consent: true });
});

describe("BodyPanel portrait (R60)", () => {
  it("opens on the Photo tab with the picture, and 3D is one tap away", async () => {
    setup();
    expect(await screen.findByTestId("try-on-photo-picture")).toHaveAttribute(
      "src",
      READY.image_url,
    );
    expect(screen.getByRole("tab", { name: "Photo" })).toHaveAttribute(
      "aria-selected",
      "true",
    );
    expect(screen.queryByTestId("slot-3d")).toBeNull();
    await userEvent.click(screen.getByRole("tab", { name: "3D" }));
    expect(screen.getByTestId("slot-3d")).toBeInTheDocument();
    expect(screen.queryByTestId("try-on-photo-picture")).toBeNull();
  });

  it("shows the latest picture at once and does not ask again", async () => {
    portrait.latest.mockResolvedValue({ ...READY });
    setup();
    expect(
      await screen.findByTestId("try-on-photo-picture"),
    ).toBeInTheDocument();
    expect(portrait.render).not.toHaveBeenCalled();
  });

  it("the Rendering skeleton box is the picture's box, with the plain line", async () => {
    portrait.render.mockImplementation(() => new Promise(() => undefined));
    const first = setup();
    expect(await screen.findByText("Rendering…")).toBeInTheDocument();
    expect(
      screen.getByText("Making your picture, about 20 seconds"),
    ).toBeInTheDocument();
    const skeletonBox = screen.getByTestId("try-on-photo-box").className;
    first.unmount();
    portrait.render.mockResolvedValue(READY);
    setup();
    await screen.findByTestId("try-on-photo-picture");
    expect(screen.getByTestId("try-on-photo-box").className).toBe(skeletonBox);
    expect(skeletonBox).toContain("h-[min(62svh,480px)]");
  });

  it("the card keeps the 3D preview's 200 by 327 box for the picture", async () => {
    setup({ previewSlot: undefined });
    await screen.findByTestId("try-on-photo-picture");
    expect(screen.getByTestId("try-on-photo-box").className).toContain(
      "aspect-[200/327]",
    );
    expect(screen.queryByText("3D Preview")).toBeNull();
    await userEvent.click(screen.getByRole("tab", { name: "3D" }));
    expect(screen.getByTestId("body3d-stub")).toBeInTheDocument();
    expect(screen.getByText("3D Preview")).toBeInTheDocument();
  });

  it("says Realistic preview, offers Delete This Picture with a confirm, and nothing to download or share", async () => {
    setup();
    await screen.findByTestId("try-on-photo-picture");
    expect(screen.getByText("Realistic preview")).toBeInTheDocument();
    expect(
      screen.queryByRole("button", { name: /download|share|save/i }),
    ).toBeNull();
    expect(screen.queryByRole("link")).toBeNull();
    await userEvent.click(
      screen.getByRole("button", { name: "Delete This Picture" }),
    );
    const dialog = await screen.findByRole("dialog");
    expect(portrait.remove).not.toHaveBeenCalled();
    await userEvent.click(
      within(dialog).getByRole("button", { name: "Delete" }),
    );
    await waitFor(() => expect(portrait.remove).toHaveBeenCalledTimes(1));
    expect(await screen.findByText("Picture Deleted")).toBeInTheDocument();
  });

  it("asks consent once, in words that say the photo makes this portrait", async () => {
    portrait.render
      .mockRejectedValueOnce(new ApiError("consent_required", "x", 409))
      .mockResolvedValue(READY);
    setup();
    const dialog = await screen.findByRole("dialog");
    expect(
      within(dialog).getByText(PORTRAIT_COPY.consentBody),
    ).toBeInTheDocument();
    expect(PORTRAIT_COPY.consentBody).toMatch(/make this portrait/);
    expect(PORTRAIT_COPY.consentBody).toMatch(/Only you can see it/);
    await userEvent.click(
      within(dialog).getByRole("button", { name: "Allow" }),
    );
    expect(consent.setConsent).toHaveBeenCalledWith(true);
    expect(
      await screen.findByTestId("try-on-photo-picture"),
    ).toBeInTheDocument();
  });

  it("Not Now falls back to the 3D body when the portrait still needs the photo", async () => {
    portrait.render.mockRejectedValue(
      new ApiError("consent_required", "x", 409),
    );
    setup();
    await userEvent.click(
      await screen.findByRole("button", { name: "Not Now" }),
    );
    expect(consent.setConsent).toHaveBeenCalledWith(false);
    expect(await screen.findByTestId("slot-3d")).toBeInTheDocument();
    expect(screen.queryByRole("tab")).toBeNull();
  });

  it("a 429 says to try again in a few minutes and Try Again recovers", async () => {
    portrait.render
      .mockRejectedValueOnce(new ApiError("rate_limited", "x", 429))
      .mockResolvedValue(READY);
    setup();
    expect(
      await screen.findByText("Try again in a few minutes."),
    ).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(
      await screen.findByTestId("try-on-photo-picture"),
    ).toBeInTheDocument();
  });

  it("a failure offers Try Again", async () => {
    portrait.render
      .mockRejectedValueOnce(new ApiError("internal", "x", 500))
      .mockResolvedValue(READY);
    setup();
    await userEvent.click(
      await screen.findByRole("button", { name: "Try Again" }),
    );
    expect(
      await screen.findByTestId("try-on-photo-picture"),
    ).toBeInTheDocument();
  });

  it.each([
    ["no_person", new ApiError("no_person", "x", 409)],
    [
      "capability_unavailable",
      new ApiError("capability_unavailable", "x", 503),
    ],
  ])(
    "%s keeps today's panel: the 3D body alone, no tabs",
    async (_n, error) => {
      portrait.render.mockRejectedValue(error);
      setup();
      expect(await screen.findByTestId("slot-3d")).toBeInTheDocument();
      expect(screen.queryByRole("tab")).toBeNull();
    },
  );

  it("asks for nothing and shows no tabs unless the panel is given portrait", async () => {
    setup({ portrait: false });
    expect(screen.getByTestId("slot-3d")).toBeInTheDocument();
    expect(screen.queryByRole("tab")).toBeNull();
    await new Promise((r) => setTimeout(r, 30));
    expect(portrait.latest).not.toHaveBeenCalled();
    expect(portrait.render).not.toHaveBeenCalled();
  });
});
