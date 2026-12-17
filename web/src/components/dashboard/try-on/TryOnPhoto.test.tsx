import { describe, expect, it, vi } from "vitest";
import { render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { PhotoState } from "@/controllers/try-on-photo-state";
import { CONSENT_COPY } from "./TryOnPhotoDialogs";
import { RATE_LIMITED_COPY, TryOnPhoto } from "./TryOnPhoto";

const PICTURE = {
  imageUrl: "https://signed.example/a.jpg",
  personKind: "photo" as const,
};

function setup(
  state: PhotoState,
  over: Partial<Parameters<typeof TryOnPhoto>[0]> = {},
) {
  const props = {
    state,
    onRetry: vi.fn(),
    onAllow: vi.fn().mockResolvedValue(undefined),
    onNotNow: vi.fn().mockResolvedValue(undefined),
    onDelete: vi.fn().mockResolvedValue(undefined),
    ...over,
  };
  return { props, ...render(<TryOnPhoto {...props} />) };
}

describe("TryOnPhoto", () => {
  it("asks Woman or Man for a portrait of a body never chosen, and saves the answer", async () => {
    const onChooseBody = vi.fn().mockResolvedValue(undefined);
    setup({ kind: "body_choice" }, { onChooseBody });
    const ask = screen.getByTestId("try-on-photo-body-choice");
    expect(within(ask).getByText("Which Body Should We Show?")).toBeTruthy();
    expect(within(ask).getByText("Woman")).toBeTruthy();
    expect(within(ask).getByText("Man")).toBeTruthy();
    expect(within(ask).queryByText("Unisex")).toBeNull();
    await userEvent.click(within(ask).getByText("Man"));
    expect(onChooseBody).toHaveBeenCalledWith("men");
  });

  it("a body the server does not take says so and can be picked again", async () => {
    const onChooseBody = vi
      .fn()
      .mockRejectedValueOnce(new Error("offline"))
      .mockResolvedValue(undefined);
    setup({ kind: "body_choice" }, { onChooseBody });
    await userEvent.click(screen.getByText("Woman"));
    expect(await screen.findByRole("alert")).toBeTruthy();
    await userEvent.click(screen.getByText("Woman"));
    expect(onChooseBody).toHaveBeenCalledTimes(2);
  });

  it("draws the picture in the 2:3 box with the generated-picture note and no download or share", () => {
    setup({ kind: "ready", picture: PICTURE });
    const img = screen.getByTestId("try-on-photo-picture");
    expect(img).toHaveAttribute("src", PICTURE.imageUrl);
    const box = screen.getByTestId("try-on-photo-box");
    expect(box.className).toContain("aspect-[2/3]");
    expect(box.className).toContain("max-w-[360px]");
    expect(screen.getByText("Realistic preview")).toBeInTheDocument();
    expect(screen.getByText(/Judge the fit in 3D/)).toBeInTheDocument();
    expect(screen.queryByRole("link")).toBeNull();
    expect(
      screen.queryByRole("button", { name: /download|share|save/i }),
    ).toBeNull();
    expect(img.closest("a")).toBeNull();
  });

  it("keeps the previous picture dimmed under the skeleton", () => {
    setup({ kind: "rendering", previous: PICTURE });
    const prev = screen.getByTestId("try-on-photo-previous");
    expect(prev).toHaveAttribute("src", PICTURE.imageUrl);
    expect(prev.className).toContain("opacity-40");
    expect(screen.getByText("Rendering…")).toBeInTheDocument();
  });

  it("opens the one-time consent in plain words; Allow and Not Now answer it", async () => {
    const { props } = setup({ kind: "consent" });
    const dialog = await screen.findByRole("dialog");
    expect(within(dialog).getByText(CONSENT_COPY)).toBeInTheDocument();
    expect(CONSENT_COPY).toBe(
      "Your photo is sent to our try-on provider to make this picture. Only you can see it, and you can delete it any time.",
    );
    await userEvent.click(
      within(dialog).getByRole("button", { name: "Not Now" }),
    );
    expect(props.onNotNow).toHaveBeenCalledTimes(1);
    await userEvent.click(
      within(dialog).getByRole("button", { name: "Allow" }),
    );
    expect(props.onAllow).toHaveBeenCalledTimes(1);
  });

  it("a closed consent question is asked again from the box", async () => {
    setup({ kind: "consent" });
    await userEvent.click(
      within(await screen.findByRole("dialog")).getByRole("button", {
        name: "Close",
      }),
    );
    await waitFor(() => expect(screen.queryByRole("dialog")).toBeNull());
    await userEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect(await screen.findByRole("dialog")).toBeInTheDocument();
  });

  it("says a rate limit plainly with Try Again, never a dead end", async () => {
    const { props } = setup({ kind: "rate_limited", previous: null });
    expect(screen.getByText(RATE_LIMITED_COPY)).toBeInTheDocument();
    expect(RATE_LIMITED_COPY).toBe("Try again in a few minutes.");
    await userEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(props.onRetry).toHaveBeenCalledTimes(1);
  });

  it("says the 24-hour limit is used up and when it lifts, with no Try Again to press", () => {
    setup({
      kind: "rate_limited",
      previous: null,
      limit: {
        reason: "render_day_limit",
        max: 20,
        resetAt: new Date(Date.now() + 5 * 3_600_000),
      },
    });
    expect(screen.getByText("Daily Limit Reached")).toBeInTheDocument();
    expect(
      screen.getByText(
        /You’ve used all 20 of today’s Try On pictures\. You can make more from /,
      ),
    ).toBeInTheDocument();
    expect(screen.queryByText("Try again in a few minutes.")).toBeNull();
    expect(screen.queryByRole("button", { name: "Try Again" })).toBeNull();
  });

  it("says Photo Try On is unavailable, calmly, with Try Again, when the provider is out of credits", async () => {
    const { props } = setup({ kind: "unavailable" });
    expect(
      screen.getByText("Photo Try On Is Unavailable Right Now"),
    ).toBeInTheDocument();
    expect(screen.getByText("Try again later.")).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(props.onRetry).toHaveBeenCalledTimes(1);
  });

  it("hands off to the vault with no photo and no body", () => {
    setup({ kind: "no_person", next: "capture_photo" });
    expect(
      screen.getByRole("link", { name: "Take Measurements" }),
    ).toHaveAttribute("href", "/dashboard/vault?capture=1");
  });

  it("sends a shopper with saved measurements to choose the body look", () => {
    setup({ kind: "no_person", next: "choose_look" });
    expect(screen.queryByText("Add Your Measurements")).toBeNull();
    expect(
      screen.getByRole("link", { name: "Pick Skin Tone" }),
    ).toHaveAttribute("href", "/dashboard/measure#skin-tone");
  });

  it("Delete This Picture asks to confirm before it deletes", async () => {
    const { props } = setup({ kind: "ready", picture: PICTURE });
    await userEvent.click(
      screen.getByRole("button", { name: "Delete This Picture" }),
    );
    const dialog = await screen.findByRole("dialog");
    expect(props.onDelete).not.toHaveBeenCalled();
    await userEvent.click(
      within(dialog).getByRole("button", { name: "Cancel" }),
    );
    expect(props.onDelete).not.toHaveBeenCalled();
    await userEvent.click(
      screen.getByRole("button", { name: "Delete This Picture" }),
    );
    await userEvent.click(
      within(await screen.findByRole("dialog")).getByRole("button", {
        name: "Delete",
      }),
    );
    await waitFor(() => expect(props.onDelete).toHaveBeenCalledTimes(1));
  });
});
